import Foundation
import Testing
@_spi(Testing) import VitalCourierCore

@testable import VitalCourier

/// Holds the first daily statistic query until `open()`, so a test can act while a run is between reading the sleep source and saving the night.
private actor HeldStatisticHealthSource: HealthSource {
  private var isOpen = false
  private var waiter: CheckedContinuation<Void, Never>?
  private(set) var isHoldingAQuery = false

  func open() {
    isOpen = true
    waiter?.resume()
    waiter = nil
  }

  func isReadable() -> Bool { true }
  func changes(for type: HealthType, since anchor: Data?) -> HealthChanges { HealthChanges() }
  func samples(for type: HealthType, in interval: DateInterval) -> [HealthSample] { [] }
  func earliestSampleDate(types: [HealthType]) -> Date? { nil }
  func dailyStatistic(for type: HealthType, day: DayKey, timeZone: TimeZone) async -> DailyStatistic? {
    if !isOpen {
      isHoldingAQuery = true
      await withCheckedContinuation { waiter = $0 }
    }
    return DailyStatistic(value: 60)
  }
}

/// Records the sleep source line of every write of the night's note, in order.
private final class NoteRecorder: ExportDestination, @unchecked Sendable {
  private let lock = NSLock()
  private var lines: [String] = []

  func write(_ data: Data, to relativePath: String) {
    guard relativePath == "Vital Courier/daily/2026-06-09.md" else { return }
    let note = String(data: data, encoding: .utf8) ?? ""
    let line = note.split(separator: "\n").first { $0.hasPrefix("vc_sleep_source") }.map(String.init)
    lock.withLock { lines.append(line ?? "no vc_sleep_source") }
  }

  func sleepSourceLines() -> [String] {
    lock.withLock { lines }
  }
}

private struct Scene {
  let health: HeldStatisticHealthSource
  let notes: NoteRecorder
  let store: LocalStore
  let coordinator: TriggerCoordinator
}

@MainActor
private final class Flag {
  var isSet = false
}

/// An export request that `value()` gives a deadline, so a stuck run fails the test instead of hanging it.
@MainActor
private struct BoundedRequest {
  private let task: Task<Void, any Error>
  private let finished: Flag

  init(_ environment: AppEnvironment) {
    let finished = Flag()
    self.finished = finished
    task = Task {
      defer { finished.isSet = true }
      _ = try await environment.request(.observerWake)
    }
  }

  func value() async throws {
    do {
      try await waitForCondition { finished.isSet }
    } catch {
      task.cancel()
      throw error
    }
    try await task.value
  }

  func cancel() {
    task.cancel()
  }
}

private let appleWatchLine = #"vc_sleep_source: "Apple Watch""#
private let ouraLine = #"vc_sleep_source: "Oura""#
// 2026-06-09 01:00 in São Paulo.
private let nightStart = Date(timeIntervalSince1970: 1_780_977_600)

@MainActor
@Suite struct SleepSourceSaveTests {
  private let zone = TimeZone(identifier: "America/Sao_Paulo")!

  private func sample(_ type: HealthType, _ value: SampleValue, source: String, hours: Double) -> HealthSample {
    HealthSample(
      uuid: UUID(), type: type, start: nightStart, end: nightStart.addingTimeInterval(hours * 3600), value: value,
      source: source, device: nil, metadata: [:], timeZoneIdentifier: zone.identifier)
  }

  /// One night from two sources (Automatic picks the longer, Apple Watch) and a heart rate mark on the same day, which a run computes before sleep.
  private func makeScene() throws -> Scene {
    let store = try LocalStore.inMemory()
    let nights = [
      sample(.sleep, .category("asleepCore"), source: "Apple Watch", hours: 7),
      sample(.sleep, .category("asleepCore"), source: "Oura", hours: 6),
    ]
    try store.applyChanges(HealthChanges(added: nights), for: .sleep, fallbackTimeZone: zone)
    try store.applyChanges(
      HealthChanges(added: [sample(.heartRate, .quantity(60), source: "Apple Watch", hours: 0)]), for: .heartRate,
      fallbackTimeZone: zone)
    let health = HeldStatisticHealthSource()
    let notes = NoteRecorder()
    let zone = self.zone
    // Past the app-open run's 30-day Verify window: the fake Health source would report the seeded samples as deleted.
    let now = nightStart.addingTimeInterval(60 * 86_400)
    let runner = ExportRunner(
      store: store, health: health, destination: { notes }, now: { now }, timeZone: { zone })
    return Scene(health: health, notes: notes, store: store, coordinator: TriggerCoordinator(runner: runner))
  }

  @Test func aSourceChosenDuringARunReachesTheNoteInTheNextRun() async throws {
    let scene = try makeScene()
    let (health, notes, store, coordinator) = (scene.health, scene.notes, scene.store, scene.coordinator)
    let environment = makeTestEnvironment(storeState: .ready(store: store, coordinator: coordinator))
    let model = AppModel(environment: environment)
    model.phase = .ready
    let firstRun = BoundedRequest(environment)
    do {
      try await waitForCondition { await health.isHoldingAQuery }
      model.sleepSources.choose("Oura")
      // The save either waits for the run or has already been written.
      try await waitForCondition {
        if await coordinator.idleWaiterCount == 1 { return true }
        return try store.sleepSourcePreference() == "Oura"
      }
      #expect(await coordinator.idleWaiterCount == 1)
      #expect(try store.sleepSourcePreference() == nil)
      #expect(model.sleepSources.isSaving)
      await health.open()
      try await firstRun.value()
      // The run that `onSaved` asks for does the rewrite.
      try await waitForCondition {
        model.appOpenRunRequestCount == 1 && !model.isAppOpenRunActive && !model.sleepSources.isSaving
      }
    } catch {
      await health.open()
      firstRun.cancel()
      throw error
    }
    #expect(notes.sleepSourceLines() == [appleWatchLine, ouraLine])
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func aSourceChosenBetweenRunsReachesTheNote() async throws {
    let scene = try makeScene()
    let (health, notes, store, coordinator) = (scene.health, scene.notes, scene.store, scene.coordinator)
    let environment = makeTestEnvironment(storeState: .ready(store: store, coordinator: coordinator))
    let model = SleepSourceModel(environment: environment)
    await health.open()
    try await BoundedRequest(environment).value()
    #expect(notes.sleepSourceLines() == [appleWatchLine])

    model.choose("Oura")
    try await waitForCondition { !model.isSaving }
    try await BoundedRequest(environment).value()
    #expect(notes.sleepSourceLines() == [appleWatchLine, ouraLine])
  }
}
