import Foundation
import Testing
import VitalCourierCore

@testable import VitalCourier

private func storeSleep(source: String, in store: LocalStore) throws {
  let sleep = HealthSample(
    uuid: UUID(), type: .sleep, start: Date(timeIntervalSince1970: 1_781_000_000),
    end: Date(timeIntervalSince1970: 1_781_003_600), value: .category("asleepCore"), source: source,
    device: nil, metadata: [:], timeZoneIdentifier: "America/Sao_Paulo")
  try store.applyChanges(
    HealthChanges(added: [sleep]), for: .sleep, fallbackTimeZone: TimeZone(identifier: "America/Sao_Paulo")!)
}

/// What `onSaved` saw at the moment it was called.
@MainActor
private final class SavedRecorder {
  var wasCalled = false
  var storedPreference: Result<String?, any Error>?
  var wasSaving: Bool?
}

@MainActor
@Suite struct SleepSourceModelTests {
  @Test func loadListsTheSourcesAndTheSavedChoice() async throws {
    let store = try LocalStore.inMemory()
    try storeSleep(source: "Oura", in: store)
    try storeSleep(source: "Apple Watch", in: store)
    let model = SleepSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Apple Watch", "Oura"])
    #expect(model.selected == nil)
    #expect(model.selectedDisplayName == String(localized: "Automatic"))
    #expect(model.loadError == nil)

    try store.setSleepSourcePreference("Oura")
    await model.load()
    #expect(model.selected == "Oura")
    #expect(model.selectedDisplayName == "Oura")
  }

  @Test func loadKeepsASavedSourceThatHasNoSamplesLeft() async throws {
    let store = try LocalStore.inMemory()
    try storeSleep(source: "Oura", in: store)
    try store.setSleepSourcePreference("Garmin")
    let model = SleepSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    await model.load()
    #expect(model.names == ["Garmin", "Oura"])
    #expect(model.selected == "Garmin")
    #expect(model.selectedDisplayName == "Garmin")
  }

  @Test func aFailedLoadKeepsTheListAndShowsTheError() async {
    let model = SleepSourceModel(environment: makeTestEnvironment(storeState: .blocked(errorText: "test")))
    model.names = ["Apple Watch"]

    await model.load()
    #expect(model.names == ["Apple Watch"])
    #expect(model.loadError != nil)
  }

  @Test func aLoadDuringASaveKeepsTheNewCheckmark() async throws {
    let store = try LocalStore.inMemory()
    try storeSleep(source: "Apple Watch", in: store)
    try store.setSleepSourcePreference("Apple Watch")
    let model = SleepSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))
    // The state `choose("Garmin")` leaves while its save runs, set by hand so no save races the load.
    model.selected = "Garmin"
    model.isSaving = true

    await model.load()
    #expect(model.selected == "Garmin")
    #expect(model.names == ["Apple Watch", "Garmin"])
  }

  @Test func choosingASourceSavesItBeforeCallingOnSaved() async throws {
    let store = try LocalStore.inMemory()
    let model = SleepSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))
    let recorder = SavedRecorder()
    model.onSaved = { [weak model] in
      recorder.wasCalled = true
      recorder.storedPreference = Result { try store.sleepSourcePreference() }
      recorder.wasSaving = model?.isSaving
    }

    model.choose("Garmin")
    try await waitForCondition { recorder.wasCalled }
    let storedPreference = try #require(recorder.storedPreference).get()
    #expect(storedPreference == "Garmin")
    #expect(recorder.wasSaving == false)
    #expect(model.saveError == nil)
  }

  @Test func aSecondChoiceWhileSavingIsIgnored() async throws {
    let store = try LocalStore.inMemory()
    let model = SleepSourceModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    model.choose("A")
    model.choose("B")
    #expect(model.selected == "A")
    try await waitForCondition { !model.isSaving }
    #expect(model.selected == "A")
    #expect(try store.sleepSourcePreference() == "A")
  }

  @Test func aFailedSaveMovesTheCheckmarkBack() async throws {
    let model = SleepSourceModel(environment: makeTestEnvironment(storeState: .blocked(errorText: "test")))
    model.selected = "Apple Watch"
    let recorder = SavedRecorder()
    model.onSaved = { recorder.wasCalled = true }

    model.choose("Garmin")
    #expect(model.selected == "Garmin")
    #expect(model.isSaving)
    try await waitForCondition { !model.isSaving }
    #expect(model.saveError != nil)
    #expect(model.selected == "Apple Watch")
    #expect(model.names.contains("Apple Watch"))
    #expect(!recorder.wasCalled)
  }

  @Test func theAppModelAsksForOneRunWhenASleepSourceIsSaved() async throws {
    let store = try LocalStore.inMemory()
    let runner = RecordingRunner()
    let model = AppModel(environment: makeTestEnvironment(store: store, runner: runner))
    model.phase = .ready

    model.sleepSources.choose("Garmin")
    try await waitForCondition { await runner.triggers.count >= 1 }
    // The run ending (flag down) is the signal that nothing more is coming from this request.
    try await waitForCondition { !model.isAppOpenRunActive }
    #expect(model.appOpenRunRequestCount == 1)
    #expect(await runner.triggers == [.appOpen])
  }
}
