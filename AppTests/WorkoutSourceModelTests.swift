import Foundation
import Testing
@_spi(Testing) import VitalCourierCore

@testable import VitalCourier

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
    let environment = makeTestEnvironment(storeState: .ready(store: store, coordinator: coordinator))
    let model = WorkoutSourceModel(environment: environment)
    let snapshot = SavedSnapshot()
    model.onSaved = {
      snapshot.wasCalled = true
      snapshot.preferenceAtThatMoment = try? store.workoutSourcePreference()
    }
    let activeRun = Task { try await environment.request(.appOpen) }
    do {
      try await waitForCondition { await runner.triggers.count == 1 }
      model.choose("Strava")
      try await waitForCondition { await coordinator.idleWaiterCount == 1 }
      // The save is parked behind the run: nothing stored, nobody told.
      #expect(try store.workoutSourcePreference() == nil)
      #expect(!snapshot.wasCalled)
      #expect(model.isSaving)
      #expect(model.selected == "Strava")
      await runner.open()
      try await waitForCondition { snapshot.wasCalled && !model.isSaving }
    } catch {
      await runner.open()
      activeRun.cancel()
      _ = await activeRun.result
      throw error
    }
    _ = try await activeRun.value
    #expect(snapshot.preferenceAtThatMoment == "Strava")
    #expect(try store.workoutSourcePreference() == "Strava")
    #expect(model.selected == "Strava")
    #expect(model.saveError == nil)
  }

  @Test func aFailedSaveMovesTheCheckmarkBackToTheEarlierChoice() async throws {
    let environment = makeTestEnvironment(storeState: .blocked(errorText: "test"))
    let model = WorkoutSourceModel(environment: environment)
    model.selected = "Apple Watch"
    let snapshot = SavedSnapshot()
    model.onSaved = { snapshot.wasCalled = true }
    model.choose("Strava")
    #expect(model.selected == "Strava")
    #expect(model.isSaving)
    try await waitForCondition { model.saveError != nil && !model.isSaving }
    #expect(model.selected == "Apple Watch")
    #expect(model.names.contains("Apple Watch"))
    #expect(!snapshot.wasCalled)
  }

  @Test func loadListsTheSourcesAndTheSavedChoice() async throws {
    let store = try LocalStore.inMemory()
    try storeWorkout(source: "Strava", in: store)
    try storeWorkout(source: "Apple Watch", in: store)
    let model = WorkoutSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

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
    let model = WorkoutSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Garmin", "Strava"])
    #expect(model.selected == "Garmin")
    #expect(model.selectedDisplayName == "Garmin")
  }

  @Test func loadOrdersNamesThatDifferOnlyInCaseLikeTheStore() async throws {
    let store = try LocalStore.inMemory()
    try storeWorkout(source: "strava", in: store)
    try store.setWorkoutSourcePreference("Strava")
    let model = WorkoutSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Strava", "strava"])
  }

  @Test func theAppModelRequestsExactlyOneRunWhenAWorkoutSourceIsSaved() async throws {
    let store = try LocalStore.inMemory()
    let runner = RecordingRunner()
    let model = AppModel(environment: makeTestEnvironment(store: store, runner: runner))
    model.phase = .ready
    model.workoutSources.choose("Strava")
    try await waitForCondition { await runner.triggers.count >= 1 }
    // The run ending (flag down) is the signal that nothing more is coming from this request.
    try await waitForCondition { !model.isAppOpenRunActive }
    #expect(model.appOpenRunRequestCount == 1)
    #expect(await runner.triggers == [.appOpen])
  }
}
