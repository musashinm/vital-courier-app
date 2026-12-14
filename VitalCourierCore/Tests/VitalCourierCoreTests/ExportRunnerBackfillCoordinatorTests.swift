import Foundation
import Testing

@_spi(Testing) @testable import VitalCourierCore

/// Wraps the real runner and holds the first run before it reaches it, so nothing has run while other requests queue.
actor HoldingRunner: ExportRunning {
  struct Call {
    let trigger: Trigger
    let options: RunOptions
  }

  private let runner: ExportRunner
  private(set) var forwarded: [Call] = []
  private var gate: CheckedContinuation<Void, Never>?
  private var isReleased = false

  init(runner: ExportRunner) { self.runner = runner }

  func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async -> RunOutcome {
    forwarded.append(Call(trigger: trigger, options: options))
    if forwarded.count == 1 && !isReleased {
      await withCheckedContinuation { gate = $0 }
    }
    return await runner.run(trigger: trigger, options: options, onReadCommitted: onReadCommitted)
  }

  func release() {
    isReleased = true
    gate?.resume()
    gate = nil
  }
}

@Suite struct ExportRunnerBackfillCoordinatorTests {
  let octoberStart = "2026-10-10T12:00:00Z"
  let novemberStart = "2026-11-05T12:00:00Z"
  let workoutPaths = [
    "Vital Courier/json/workouts/2026-10.json", "Vital Courier/json/workouts/2026-11.json",
    "Vital Courier/csv/workouts/2026-10.csv", "Vital Courier/csv/workouts/2026-11.csv",
  ]

  struct Fixture {
    let store: LocalStore
    let health: FakeHealthSource
    let destination: FakeDestination
    let holding: HoldingRunner
    let coordinator: TriggerCoordinator
  }

  func makeFixture() async throws -> Fixture {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let destination = FakeDestination()
    let samples = [
      makeSample(
        type: .workouts, start: octoberStart, value: .category("running"), workout: WorkoutTotals(duration: 1800)),
      makeSample(
        type: .workouts, start: novemberStart, value: .category("running"), workout: WorkoutTotals(duration: 1800)),
    ]
    try store.applyChanges(HealthChanges(added: samples), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-10-10"))
    try store.clearDirty(type: .workouts, day: day("2026-11-05"))
    #expect(try store.dirtyEntries().isEmpty)
    await health.setSamples(samples, for: .workouts)
    await health.setEarliest(date(octoberStart))
    let formats: Set<ExportFormat> = [.json, .markdown, .csv]
    let runner = ExportRunner(
      store: store, health: health, destination: { destination }, now: { date("2026-12-13T15:00:00Z") },
      timeZone: { saoPaulo }, enabledTypes: { [.workouts] }, exportFormats: { formats },
      coveredExportFormats: { formats }, workoutEffortBackfillAllowed: { true })
    let holding = HoldingRunner(runner: runner)
    return Fixture(
      store: store, health: health, destination: destination, holding: holding,
      coordinator: TriggerCoordinator(runner: holding))
  }

  @Test func aRequestQueuedDuringTheBackfillDoesNotRepeatIt() async throws {
    let fixture = try await makeFixture()
    let coordinator = fixture.coordinator
    let holding = fixture.holding

    let first = Task { try await coordinator.request(.appOpen) }
    try await waitUntil { await holding.forwarded.count == 1 }
    let second = Task { try await coordinator.request(.appOpen) }
    try await waitUntil { await coordinator.pendingRequestCount == 1 }

    #expect(try fixture.store.workoutEffortBackfillDone() == false)
    #expect((await fixture.health.requestedSampleIntervals[.workouts] ?? []).isEmpty)
    #expect(fixture.destination.writeOrder.isEmpty)

    await holding.release()
    _ = try await first.value
    _ = try await second.value

    #expect(try fixture.store.workoutEffortBackfillDone())
    let forwarded = await holding.forwarded
    #expect(forwarded.count == 2)
    #expect(forwarded[1].options.workoutEffortBackfill)
    #expect(await fixture.health.requestedSampleIntervals[.workouts]?.count == 5)
    for path in workoutPaths { #expect(fixture.destination.writeCount(at: path) == 1) }
  }

  @Test func aMergedBatchWhoseFirstRequestIsABackgroundRefreshStillBackfills() async throws {
    let fixture = try await makeFixture()
    let coordinator = fixture.coordinator
    let holding = fixture.holding

    let wake = Task { try await coordinator.request(.observerWake) }
    try await waitUntil { await holding.forwarded.count == 1 }
    let refresh = Task { try await coordinator.request(.backgroundRefresh) }
    try await waitUntil { await coordinator.pendingRequestCount == 1 }
    let open = Task { try await coordinator.request(.appOpen) }
    try await waitUntil { await coordinator.pendingRequestCount == 2 }

    #expect(try fixture.store.workoutEffortBackfillDone() == false)

    await holding.release()
    _ = try await wake.value
    _ = try await refresh.value
    _ = try await open.value

    let forwarded = await holding.forwarded
    #expect(forwarded.count == 2)
    #expect(forwarded[1].trigger == .backgroundRefresh)
    #expect(forwarded[1].options.workoutEffortBackfill)
    #expect(try fixture.store.workoutEffortBackfillDone())
    #expect(await fixture.health.requestedSampleIntervals[.workouts]?.count == 4)
    for path in workoutPaths { #expect(fixture.destination.writeCount(at: path) == 1) }
  }
}
