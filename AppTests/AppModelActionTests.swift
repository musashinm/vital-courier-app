import Foundation
import Testing
@_spi(Testing) import VitalCourierCore

@testable import VitalCourier

private struct FolderRefused: Error {}

/// Bookmarks are the path's bytes; the one for `/Refused` is made but can't be resolved. Never touches the file system.
private let fakeRootAccess = FolderRootAccess(
  resolve: { bookmark in
    // swiftlint:disable:next optional_data_string_conversion - the bytes are the UTF-8 path `makeBookmark` below made
    let path = String(decoding: bookmark, as: UTF8.self)
    if path == "/Refused" { throw FolderRefused() }
    return (URL(filePath: path), false)
  },
  makeBookmark: { Data($0.path.utf8) },
  probe: { _ in true })

/// Records whether the store holds a health value as each run enters, then forwards to the gated runner.
private actor StoreObservingRunner: ExportRunning {
  private let store: LocalStore
  private let runner: GatedRunner
  private(set) var storedValueAtEntry: [Result<Bool, any Error>] = []

  init(store: LocalStore, forwardingTo runner: GatedRunner) {
    self.store = store
    self.runner = runner
  }

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    storedValueAtEntry.append(Result { try store.statusSnapshot().hasStoredHealthValue })
    return await runner.run(trigger: trigger, options: options, onReadCommitted: onReadCommitted)
  }
}

@MainActor
@Suite struct AppModelActionTests {
  @Test func turningAFormatOnSavesItAndShowsOneRun() async throws {
    let runner = GatedRunner()
    let environment = makeTestEnvironment(store: try LocalStore.inMemory(), runner: runner)
    let model = AppModel(environment: environment)

    model.setExportFormat(.csv, isOn: true)
    #expect(model.exportFormats.contains(.csv))
    #expect(environment.settings.exportFormats.contains(.csv))
    do {
      try await waitForCondition { await runner.triggers.count == 1 }
      #expect(model.isRunActive)
      await runner.open()
      try await waitForCondition { !model.isRunActive }
    } catch {
      await runner.open()
      throw error
    }
    #expect(await runner.triggers == [.appOpen])
  }

  @Test func turningAFormatOffSavesIt() throws {
    let environment = makeTestEnvironment(store: try LocalStore.inMemory(), runner: RecordingRunner())
    let model = AppModel(environment: environment)

    model.setExportFormat(.markdown, isOn: false)
    #expect(model.exportFormats == [.json])
    #expect(environment.settings.exportFormats == [.json])
  }

  @Test func theLastFormatCannotBeTurnedOff() throws {
    let environment = makeTestEnvironment(store: try LocalStore.inMemory(), runner: RecordingRunner())
    let model = AppModel(environment: environment)

    model.setExportFormat(.markdown, isOn: false)
    model.setExportFormat(.json, isOn: false)

    #expect(model.exportFormats == [.json])
    #expect(environment.settings.exportFormats == [.json])
  }

  @Test func rebuildAllShowsItselfUntilTheRunEnds() async throws {
    let runner = GatedRunner()
    let model = AppModel(environment: makeTestEnvironment(store: try LocalStore.inMemory(), runner: runner))
    model.rebuildError = "earlier"

    model.rebuildAll()
    #expect(model.maintenance == .rebuilding)
    #expect(model.rebuildError == nil)
    do {
      try await waitForCondition { await runner.triggers.count == 1 }
      #expect(model.maintenance == .rebuilding)
      model.rebuildError = "kept"
      model.rebuildAll()
      // The ignored call returns before it resets the error.
      #expect(model.rebuildError == "kept")
      await runner.open()
      try await waitForCondition { model.maintenance == .idle }
    } catch {
      await runner.open()
      throw error
    }
    #expect(await runner.triggers == [.rebuildAll])
  }

  @Test func aRebuildThatCannotRunShowsTheError() async throws {
    let model = AppModel(environment: makeTestEnvironment(storeState: .blocked(errorText: "test")))

    model.rebuildAll()
    try await waitForCondition { model.maintenance == .idle }

    #expect(model.rebuildError != nil)
  }

  @Test func clearingWaitsForTheActiveRunThenClearsAndReadsAgain() async throws {
    let store = try LocalStore.inMemory()
    try storeWorkout(source: "Strava", in: store)
    let runner = GatedRunner()
    let observingRunner = StoreObservingRunner(store: store, forwardingTo: runner)
    let coordinator = TriggerCoordinator(runner: observingRunner)
    let environment = makeTestEnvironment(storeState: .ready(store: store, coordinator: coordinator))
    let model = AppModel(environment: environment)
    model.phase = .ready
    let firstRequest = Task { try await environment.request(.appOpen) }
    do {
      try await waitForCondition { await runner.triggers.count == 1 }
      model.clearLocalCopy()
      // Parked behind the run, or (wrongly) already cleared.
      try await waitForCondition {
        if await coordinator.idleWaiterCount == 1 { return true }
        return try !store.statusSnapshot().hasStoredHealthValue
      }
      #expect(model.maintenance == .clearing)
      #expect(try store.statusSnapshot().hasStoredHealthValue)
      await runner.open()
      _ = try await firstRequest.value
      try await waitForCondition {
        let runCount = await runner.triggers.count
        return runCount == 2 && !model.isRunActive
      }
    } catch {
      await runner.open()
      _ = await firstRequest.result
      throw error
    }
    #expect(try !store.statusSnapshot().hasStoredHealthValue)
    #expect(await runner.triggers == [.appOpen, .appOpen])
    // The reread must enter after the clear, not merely finish after it.
    let storedValueAtEntry = try await observingRunner.storedValueAtEntry.map { try $0.get() }
    #expect(storedValueAtEntry == [true, false])
  }

  @Test func clearingWhileHealthIsLockedKeepsAwaitingTheReread() async throws {
    let runner = RecordingRunner(readOutcome: .skippedLocked)
    let model = AppModel(environment: makeTestEnvironment(store: try LocalStore.inMemory(), runner: runner))
    model.phase = .ready

    model.clearLocalCopy()
    try await waitForCondition {
      let runCount = await runner.triggers.count
      return runCount == 1 && !model.isRunActive
    }

    #expect(model.awaitingReread)
  }

  @Test func aClearThatFailsShowsTheErrorAndAsksForNoRun() async throws {
    let model = AppModel(environment: makeTestEnvironment(storeState: .blocked(errorText: "test")))
    model.phase = .ready

    model.clearLocalCopy()
    try await waitForCondition { model.maintenance == .idle }

    #expect(model.clearError != nil)
    #expect(model.appOpenRunRequestCount == 0)
  }

  @Test func pickingAFolderSavesItAndAsksForOneRun() async throws {
    let runner = GatedRunner()
    let environment = makeTestEnvironment(
      store: try LocalStore.inMemory(), runner: runner, rootAccess: fakeRootAccess)
    let model = AppModel(environment: environment)
    model.phase = .ready

    model.pickFolder(URL(filePath: "/Health/Exports"))
    #expect(model.folderSave == .saving)
    do {
      try await waitForCondition { await runner.triggers.count == 1 }
      // Checked while the run is held: the status refresh after it sets the folder state again.
      #expect(model.folderSave == .saved(displayPath: "Health/Exports"))
      #expect(model.folderState == .valid(displayPath: "Health/Exports"))
      #expect(environment.settings.folderBookmark == Data("/Health/Exports".utf8))
      await runner.open()
      try await waitForCondition { !model.isAppOpenRunActive }
    } catch {
      await runner.open()
      throw error
    }
    #expect(model.appOpenRunRequestCount == 1)
    #expect(await runner.triggers == [.appOpen])
  }

  @Test func aFolderThatCannotBeSavedKeepsTheEarlierOne() async throws {
    let store = try LocalStore.inMemory()
    let environment = makeTestEnvironment(store: store, runner: RecordingRunner(), rootAccess: fakeRootAccess)
    let model = AppModel(environment: environment)
    model.folderState = try environment.folderAccess.savePickedFolder(URL(filePath: "/Health/Exports"))

    model.pickFolder(URL(filePath: "/Refused"))
    try await waitForCondition { try !store.recentRuns(limit: 1).isEmpty }

    var hasFailed = false
    if case .failed = model.folderSave { hasFailed = true }
    #expect(hasFailed)
    #expect(model.folderState == .valid(displayPath: "Health/Exports"))
    #expect(environment.folderAccess.state == .valid(displayPath: "Health/Exports"))
    #expect(environment.settings.folderBookmark == Data("/Health/Exports".utf8))
    #expect(environment.settings.folderDisplayPath == "Health/Exports")
    let newestRun = try #require(try store.recentRuns(limit: 1).first)
    #expect(newestRun.errors.first?.hasPrefix("folder save: ") == true)
  }

  @Test func finishingSetupSavesItAndAsksForOneRun() async throws {
    let runner = RecordingRunner()
    let environment = makeTestEnvironment(store: try LocalStore.inMemory(), runner: runner)
    let model = AppModel(environment: environment)
    // Claims the observer start, so `completeSetup` returns from `ObserverRegistration.start` before touching HealthKit.
    _ = environment.markObserversStarted()
    model.phase = .onboarding
    model.folderSave = .failed(errorText: "earlier")

    model.completeSetup()
    #expect(environment.settings.setupCompletedAt != nil)
    #expect(model.phase == .ready)
    #expect(model.folderSave == .idle)
    #expect(model.appOpenRunRequestCount == 1)
    try await waitForCondition {
      let runCount = await runner.triggers.count
      return runCount == 1 && !model.isAppOpenRunActive
    }

    #expect(await runner.triggers == [.appOpen])
  }

  @Test func requestsDuringARunLeadToOneMoreRun() async throws {
    let runner = GatedRunner()
    let model = AppModel(environment: makeTestEnvironment(store: try LocalStore.inMemory(), runner: runner))
    model.phase = .ready

    model.requestAppOpenRun()
    do {
      try await waitForCondition { await runner.triggers.count == 1 }
      model.requestAppOpenRun()
      model.requestAppOpenRun()
      await runner.open()
      try await waitForCondition { !model.isAppOpenRunActive }
    } catch {
      await runner.open()
      throw error
    }
    #expect(await runner.triggers == [.appOpen, .appOpen])
  }
}
