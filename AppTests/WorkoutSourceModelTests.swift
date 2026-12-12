import Foundation
import Testing
@_spi(Testing) import VitalCourierCore
import VitalCourierHealthKit

@testable import VitalCourier

/// Returns at once and remembers the trigger of every run it was asked for.
private actor RecordingRunner: ExportRunning {
  private(set) var triggers: [Trigger] = []

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    triggers.append(trigger)
    onReadCommitted()
    return RunOutcome(readOutcome: .read, daysWritten: 0, daysFailed: 0, daysPending: 0, errors: [])
  }
}

/// Holds every run after its read commit until `open()`, so a save made meanwhile has to wait for it.
private actor GatedRunner: ExportRunning {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private(set) var runCount = 0

  func open() {
    isOpen = true
    for waiter in waiters { waiter.resume() }
    waiters = []
  }

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    runCount += 1
    onReadCommitted()
    if !isOpen { await withCheckedContinuation { waiters.append($0) } }
    return RunOutcome(readOutcome: .read, daysWritten: 0, daysFailed: 0, daysPending: 0, errors: [])
  }
}

/// Polls every 10 ms for at most 5 s; records an issue and throws on timeout.
private func waitUntil(_ condition: @escaping @MainActor () async throws -> Bool) async throws {
  for _ in 0..<500 {
    if try await condition() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("Timed out waiting for a condition")
  throw CancellationError()
}

private func makeEnvironment(store: LocalStore, runner: any ExportRunning) -> AppEnvironment {
  makeEnvironment(store: store, coordinator: TriggerCoordinator(runner: runner))
}

private func makeEnvironment(store: LocalStore, coordinator: TriggerCoordinator) -> AppEnvironment {
  let settings = AppSettings(storage: InMemoryStorage())
  return AppEnvironment(
    settings: settings, folderAccess: FolderAccess(settings: settings),
    health: HealthKitSource(protectedDataAvailable: { true }),
    storeState: .ready(store: store, coordinator: coordinator))
}

private func storeWorkout(source: String, in store: LocalStore) throws {
  let workout = HealthSample(
    uuid: UUID(), type: .workouts, start: Date(timeIntervalSince1970: 1_781_000_000),
    end: Date(timeIntervalSince1970: 1_781_003_600), value: .category("running"), source: source,
    device: nil, metadata: [:], timeZoneIdentifier: "America/Sao_Paulo", workout: WorkoutTotals(duration: 3600))
  try store.applyChanges(
    HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: TimeZone(identifier: "America/Sao_Paulo")!)
}

/// A reference box so `onSaved` (a plain closure) can hand back what it saw.
private final class SavedSnapshot: @unchecked Sendable {
  var wasCalled = false
  var preferenceAtThatMoment: String?
}

@MainActor
@Suite struct WorkoutSourceModelTests {
  @Test func choosingASourceWaitsForTheActiveRunThenSavesAndCallsOnSaved() async throws {
    let store = try LocalStore.inMemory()
    let runner = GatedRunner()
    let coordinator = TriggerCoordinator(runner: runner)
    let environment = makeEnvironment(store: store, coordinator: coordinator)
    let model = WorkoutSourceModel(environment: environment)
    let snapshot = SavedSnapshot()
    model.onSaved = {
      snapshot.wasCalled = true
      snapshot.preferenceAtThatMoment = try? store.workoutSourcePreference()
    }
    let activeRun = Task { try await environment.request(.appOpen) }
    do {
      try await waitUntil { await runner.runCount == 1 }
      model.choose("Strava")
      try await waitUntil { await coordinator.idleWaiterCount == 1 }
      // The save is parked behind the run: nothing stored, nobody told.
      #expect(try store.workoutSourcePreference() == nil)
      #expect(!snapshot.wasCalled)
      #expect(model.isSaving)
      #expect(model.selected == "Strava")
      await runner.open()
      try await waitUntil { snapshot.wasCalled && !model.isSaving }
    } catch {
      await runner.open()
      activeRun.cancel()
      throw error
    }
    _ = try await activeRun.value
    #expect(snapshot.preferenceAtThatMoment == "Strava")
    #expect(try store.workoutSourcePreference() == "Strava")
    #expect(model.selected == "Strava")
    #expect(model.saveError == nil)
  }

  @Test func aFailedSaveMovesTheCheckmarkBackToTheEarlierChoice() async throws {
    let settings = AppSettings(storage: InMemoryStorage())
    let environment = AppEnvironment(
      settings: settings, folderAccess: FolderAccess(settings: settings),
      health: HealthKitSource(protectedDataAvailable: { true }), storeState: .blocked(errorText: "test"))
    let model = WorkoutSourceModel(environment: environment)
    model.selected = "Apple Watch"
    let snapshot = SavedSnapshot()
    model.onSaved = { snapshot.wasCalled = true }
    model.choose("Strava")
    #expect(model.selected == "Strava")
    #expect(model.isSaving)
    try await waitUntil { model.saveError != nil && !model.isSaving }
    #expect(model.selected == "Apple Watch")
    #expect(model.names.contains("Apple Watch"))
    #expect(!snapshot.wasCalled)
  }

  @Test func loadListsTheSourcesAndTheSavedChoice() async throws {
    let store = try LocalStore.inMemory()
    try storeWorkout(source: "Strava", in: store)
    try storeWorkout(source: "Apple Watch", in: store)
    let model = WorkoutSourceModel(environment: makeEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Apple Watch", "Strava"])
    #expect(model.selected == nil)
    #expect(model.selectedDisplayName == String(localized: "Automatic"))

    try store.setWorkoutSourcePreference("Strava")
    await model.load()
    #expect(model.selected == "Strava")
    #expect(model.selectedDisplayName == "Strava")
  }

  @Test func loadKeepsASavedSourceThatHasNoSamplesLeft() async throws {
    let store = try LocalStore.inMemory()
    try storeWorkout(source: "Strava", in: store)
    try store.setWorkoutSourcePreference("Garmin")
    let model = WorkoutSourceModel(environment: makeEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Garmin", "Strava"])
    #expect(model.selected == "Garmin")
    #expect(model.selectedDisplayName == "Garmin")
  }

  @Test func loadOrdersNamesThatDifferOnlyInCaseLikeTheStore() async throws {
    let store = try LocalStore.inMemory()
    try storeWorkout(source: "strava", in: store)
    try store.setWorkoutSourcePreference("Strava")
    let model = WorkoutSourceModel(environment: makeEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Strava", "strava"])
  }

  @Test func theAppModelRequestsExactlyOneRunWhenAWorkoutSourceIsSaved() async throws {
    let store = try LocalStore.inMemory()
    let runner = RecordingRunner()
    let model = AppModel(environment: makeEnvironment(store: store, runner: runner))
    model.phase = .ready
    model.workoutSources.choose("Strava")
    try await waitUntil { await runner.triggers.count >= 1 }
    // The run ending (flag down) is the signal that nothing more is coming from this request.
    try await waitUntil { !model.isAppOpenRunActive }
    #expect(model.appOpenRunRequestCount == 1)
    #expect(await runner.triggers == [.appOpen])
  }
}
