import Foundation
import Testing
import VitalCourierCore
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

/// Polls every 10 ms for at most 5 s; records an issue and throws on timeout.
private func waitUntil(_ condition: @escaping @MainActor () async throws -> Bool) async throws {
  for _ in 0..<500 {
    if try await condition() { return }
    try await Task.sleep(for: .milliseconds(10))
  }
  Issue.record("Timed out waiting for a condition")
  throw CancellationError()
}

private func makeEnvironment(store: LocalStore, runner: RecordingRunner) -> AppEnvironment {
  let settings = AppSettings(storage: InMemoryStorage())
  return AppEnvironment(
    settings: settings, folderAccess: FolderAccess(settings: settings),
    health: HealthKitSource(protectedDataAvailable: { true }),
    storeState: .ready(store: store, coordinator: TriggerCoordinator(runner: runner)))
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
  @Test func choosingASourceSavesItThenCallsOnSaved() async throws {
    let store = try LocalStore.inMemory()
    let model = WorkoutSourceModel(environment: makeEnvironment(store: store, runner: RecordingRunner()))
    let snapshot = SavedSnapshot()
    model.onSaved = {
      snapshot.wasCalled = true
      snapshot.preferenceAtThatMoment = try? store.workoutSourcePreference()
    }
    model.choose("Strava")
    try await waitUntil { snapshot.wasCalled && !model.isSaving }
    #expect(snapshot.preferenceAtThatMoment == "Strava")
    #expect(model.selected == "Strava")
    #expect(model.saveError == nil)
  }

  @Test func aFailedSaveMovesTheCheckmarkBack() async throws {
    let settings = AppSettings(storage: InMemoryStorage())
    let environment = AppEnvironment(
      settings: settings, folderAccess: FolderAccess(settings: settings),
      health: HealthKitSource(protectedDataAvailable: { true }), storeState: .blocked(errorText: "test"))
    let model = WorkoutSourceModel(environment: environment)
    let snapshot = SavedSnapshot()
    model.onSaved = { snapshot.wasCalled = true }
    model.choose("Strava")
    try await waitUntil { model.saveError != nil && !model.isSaving }
    #expect(model.selected == nil)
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

  @Test func theAppModelRequestsARunWhenAWorkoutSourceIsSaved() async throws {
    let store = try LocalStore.inMemory()
    let runner = RecordingRunner()
    let model = AppModel(environment: makeEnvironment(store: store, runner: runner))
    model.phase = .ready
    model.workoutSources.choose("Strava")
    try await waitUntil { await runner.triggers.count >= 1 }
    // Give a wrongly doubled request time to show up before asserting exactly one.
    try await Task.sleep(for: .milliseconds(200))
    #expect(await runner.triggers == [.appOpen])
  }
}
