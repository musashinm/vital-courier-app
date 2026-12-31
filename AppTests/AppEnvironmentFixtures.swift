import Foundation
import Testing
import VitalCourierCore
import VitalCourierHealthKit

@testable import VitalCourier

/// Returns at once and remembers the trigger of every run it was asked for.
actor RecordingRunner: ExportRunning {
  private let readOutcome: ReadOutcome
  private(set) var triggers: [Trigger] = []

  init(readOutcome: ReadOutcome = .read) {
    self.readOutcome = readOutcome
  }

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    triggers.append(trigger)
    onReadCommitted()
    return RunOutcome(readOutcome: readOutcome, daysWritten: 0, daysFailed: 0, daysPending: 0, errors: [])
  }
}

/// Holds every run after its read commit until `open()`, so a test can look at the state while a run is active.
actor GatedRunner: ExportRunning {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private(set) var triggers: [Trigger] = []

  func open() {
    isOpen = true
    for waiter in waiters { waiter.resume() }
    waiters = []
  }

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    triggers.append(trigger)
    onReadCommitted()
    if !isOpen { await withCheckedContinuation { waiters.append($0) } }
    return RunOutcome(readOutcome: .read, daysWritten: 0, daysFailed: 0, daysPending: 0, errors: [])
  }
}

/// Polls every 10 ms for at most 5 s; records an issue and throws on timeout. Stops at once when the test is cancelled.
@MainActor
func waitForCondition(
  sourceLocation: SourceLocation = #_sourceLocation, _ condition: @MainActor () async throws -> Bool
) async throws {
  let deadline = ContinuousClock.now + .seconds(5)
  while ContinuousClock.now < deadline {
    try Task.checkCancellation()
    if try await condition() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  // The last sleep can end past the deadline, after the condition became true.
  try Task.checkCancellation()
  if try await condition() { return }
  Issue.record("Timed out waiting for a condition", sourceLocation: sourceLocation)
  throw CancellationError()
}

struct UnstubbedFolderAccess: Error {}

/// Throws on every use, so a test that forgets to pass its own root access fails instead of touching a real folder.
let unstubbedRootAccess = FolderRootAccess(
  resolve: { _ in throw UnstubbedFolderAccess() }, makeBookmark: { _ in throw UnstubbedFolderAccess() },
  probe: { _ in throw UnstubbedFolderAccess() })

/// An environment whose own store, settings, runner and folder access are fakes. The host app still reacts to
/// `vitalCourierRunFinished`.
func makeTestEnvironment(
  storeState: StoreState, settings: AppSettings = AppSettings(storage: InMemoryStorage()),
  rootAccess: FolderRootAccess = unstubbedRootAccess
) -> AppEnvironment {
  AppEnvironment(
    settings: settings, folderAccess: FolderAccess(settings: settings, rootAccess: rootAccess),
    health: HealthKitSource(protectedDataAvailable: { true }), storeState: storeState)
}

func makeTestEnvironment(
  store: LocalStore, runner: any ExportRunning, rootAccess: FolderRootAccess = unstubbedRootAccess
) -> AppEnvironment {
  makeTestEnvironment(
    storeState: .ready(store: store, coordinator: TriggerCoordinator(runner: runner)), rootAccess: rootAccess)
}

func storeWorkout(source: String, in store: LocalStore) throws {
  let workout = HealthSample(
    uuid: UUID(), type: .workouts, start: Date(timeIntervalSince1970: 1_781_000_000),
    end: Date(timeIntervalSince1970: 1_781_003_600), value: .category("running"), source: source,
    device: nil, metadata: [:], timeZoneIdentifier: "America/Sao_Paulo", workout: WorkoutTotals(duration: 3600))
  try store.applyChanges(
    HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: TimeZone(identifier: "America/Sao_Paulo")!)
}
