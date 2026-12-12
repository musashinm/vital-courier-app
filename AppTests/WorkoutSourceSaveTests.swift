import Foundation
import Testing
@_spi(Testing) import VitalCourierCore
import VitalCourierHealthKit

@testable import VitalCourier

/// Remembers an `open()` sent before anyone waits (a small copy of Core's test `Latch`, which this target can't see).
private actor Gate {
  private var isOpen = false
  private var waiter: CheckedContinuation<Void, Never>?

  func wait() async {
    if isOpen { return }
    await withCheckedContinuation { waiter = $0 }
  }

  func open() {
    isOpen = true
    waiter?.resume()
    waiter = nil
  }
}

private enum RecordedPreference: Equatable {
  case automatic
  case source(String)
  case readFailed(String)
}

/// Reads the workout source in each run, reports the read committed, then holds its first two runs until `openGate(run:)`.
private actor PreferenceRecordingRunner: ExportRunning {
  private let store: LocalStore
  private let gates = [1: Gate(), 2: Gate()]
  private var runCount = 0
  private(set) var firstRunHasRead = false
  private(set) var secondRunHasRead = false
  private(set) var recordedPreferences: [RecordedPreference] = []

  init(store: LocalStore) {
    self.store = store
  }

  func openGate(run: Int) async { await gates[run]?.open() }

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    runCount += 1
    let runNumber = runCount
    do {
      if let source = try store.workoutSourcePreference() {
        recordedPreferences.append(.source(source))
      } else {
        recordedPreferences.append(.automatic)
      }
    } catch {
      recordedPreferences.append(.readFailed("\(error)"))
    }
    onReadCommitted()
    // The gate sits after the read and its callback, so a held run has already read the old preference.
    if runNumber == 1 {
      firstRunHasRead = true
    } else if runNumber == 2 {
      secondRunHasRead = true
    }
    await gates[runNumber]?.wait()
    return RunOutcome(readOutcome: .read, daysWritten: runNumber, daysFailed: 0, daysPending: 0, errors: [])
  }
}

/// Polls every 10 ms for at most 5 s; records an issue and throws on timeout.
private func waitUntil(_ condition: @escaping @Sendable () async throws -> Bool) async throws {
  for _ in 0..<500 {
    if try await condition() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("Timed out waiting for a condition")
  throw CancellationError()
}

private actor CompletionTracker {
  private var finishedCount = 0
  func markFinished() { finishedCount += 1 }
  var count: Int { finishedCount }
}

/// Runs `work` in a task that counts itself as finished whether it returns or throws.
private func trackCompletion<Value: Sendable>(
  _ tracker: CompletionTracker, _ work: @escaping @Sendable () async throws -> Value
) -> Task<Value, any Error> {
  Task {
    do {
      let value = try await work()
      await tracker.markFinished()
      return value
    } catch {
      await tracker.markFinished()
      throw error
    }
  }
}

@Suite struct WorkoutSourceSaveTests {
  @Test func savingTheWorkoutSourceWaitsForTheActiveRunAndItsFollowUp() async throws {
    let store = try LocalStore.inMemory()
    let workout = HealthSample(
      uuid: UUID(), type: .workouts, start: Date(timeIntervalSince1970: 1_781_000_000),
      end: Date(timeIntervalSince1970: 1_781_003_600), value: .category("running"), source: "Apple Watch",
      device: "Apple Watch", metadata: [:], timeZoneIdentifier: "America/Sao_Paulo",
      workout: WorkoutTotals(duration: 3600))
    try store.applyChanges(
      HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: TimeZone(identifier: "America/Sao_Paulo")!)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    let stored = try store.workoutTotals(startingIn: DateInterval(start: .distantPast, end: .distantFuture))
    let workoutDay = try #require(stored.first?.value.day)

    let runner = PreferenceRecordingRunner(store: store)
    let coordinator = TriggerCoordinator(runner: runner)
    let settings = AppSettings(storage: InMemoryStorage())
    let environment = AppEnvironment(
      settings: settings, folderAccess: FolderAccess(settings: settings),
      health: HealthKitSource(protectedDataAvailable: { true }),
      storeState: .ready(store: store, coordinator: coordinator))
    let tracker = CompletionTracker()
    let firstRun = trackCompletion(tracker) { try await environment.request(.appOpen) }
    var followUp: Task<RunOutcome, any Error>?
    var save: Task<Void, any Error>?
    do {
      try await waitUntil { await runner.firstRunHasRead }
      followUp = trackCompletion(tracker) { try await environment.request(.observerWake) }
      try await waitUntil { await coordinator.pendingRequestCount == 1 }  // the follow-up is queued
      save = trackCompletion(tracker) { try await environment.setWorkoutSourcePreference("Strava") }
      // Either the save registered as an idle waiter (correct), or it bypassed the coordinator and already wrote.
      try await waitUntil {
        if await coordinator.idleWaiterCount == 1 { return true }
        return try store.workoutSourcePreference() != nil
      }
      #expect(await coordinator.idleWaiterCount == 1)
      #expect(try store.workoutSourcePreference() == nil)
      #expect(try store.dirtyEntries().isEmpty)
      // Release run 1 only. The follow-up then reads the old preference and stays gated after its read commit, so the save has no gap to slip through.
      await runner.openGate(run: 1)
      try await waitUntil { await runner.secondRunHasRead }
      #expect(await coordinator.idleWaiterCount == 1)
      #expect(try store.workoutSourcePreference() == nil)
      #expect(try store.dirtyEntries().isEmpty)
      await runner.openGate(run: 2)
      // All three tasks must finish within the bounded wait; a stuck one fails here, not in an unbounded `.value`.
      try await waitUntil { await tracker.count == 3 }
    } catch {
      // A failed wait or read must not leave run 1 suspended on the gate or a task awaited forever.
      await runner.openGate(run: 1)
      await runner.openGate(run: 2)
      firstRun.cancel()
      followUp?.cancel()
      save?.cancel()
      throw error
    }
    // Every task has finished, so these awaits return at once.
    _ = try await firstRun.value
    _ = try await followUp?.value
    try await save?.value
    #expect(await runner.recordedPreferences == [.automatic, .automatic])
    #expect(try store.workoutSourcePreference() == "Strava")
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .workouts, day: workoutDay, fresh: false)])
  }
}
