import Foundation
import Synchronization
import Testing

@testable import VitalCourierCore

/// A flag the runner's `@Sendable` closure reads, which a test can flip.
final class AllowedFlag: Sendable {
  private let storage: Mutex<Bool>
  init(_ value: Bool) { storage = Mutex(value) }
  var value: Bool { storage.withLock { $0 } }
  func set(_ value: Bool) { storage.withLock { $0 = value } }
}

@Suite struct ExportRunnerBackfillTests {
  let allFormats: Set<ExportFormat> = [.json, .markdown, .csv]
  let backfillOptions = RunOptions(read: true, verify: .last30Days, markAllDirty: false, workoutEffortBackfill: true)
  let octoberStart = "2026-10-10T12:00:00Z"
  let novemberStart = "2026-11-05T12:00:00Z"
  let octoberJSON = "Vital Courier/json/workouts/2026-10.json"
  let novemberJSON = "Vital Courier/json/workouts/2026-11.json"
  let octoberCSV = "Vital Courier/csv/workouts/2026-10.csv"
  let novemberCSV = "Vital Courier/csv/workouts/2026-11.csv"

  func makeRunner(
    store: LocalStore, health: FakeHealthSource, destination: FakeDestination, allowed: AllowedFlag,
    enabledTypes: [HealthType] = [.workouts]
  ) -> ExportRunner {
    let formats = allFormats
    return ExportRunner(
      store: store, health: health, destination: { destination }, now: { date("2026-12-13T15:00:00Z") },
      timeZone: { saoPaulo }, enabledTypes: { enabledTypes }, exportFormats: { formats },
      coveredExportFormats: { formats }, workoutEffortBackfillAllowed: { allowed.value })
  }

  /// Two stored workouts before the 30-day window, marks cleared, and the same samples in the fake.
  func seedStoredWorkouts(store: LocalStore, health: FakeHealthSource) async throws {
    let samples = [
      makeSample(type: .workouts, start: octoberStart, workout: WorkoutTotals(duration: 1800)),
      makeSample(type: .workouts, start: novemberStart, workout: WorkoutTotals(duration: 1800)),
    ]
    try store.applyChanges(HealthChanges(added: samples), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-10-10"))
    try store.clearDirty(type: .workouts, day: day("2026-11-05"))
    #expect(try store.dirtyEntries().isEmpty)
    await health.setSamples(samples, for: .workouts)
    await health.setEarliest(date(octoberStart))
  }

  struct Fixture {
    let store: LocalStore
    let health: FakeHealthSource
    let destination: FakeDestination
    let allowed: AllowedFlag
    let runner: ExportRunner
  }

  func makeFixture(allowed: Bool) async throws -> Fixture {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let destination = FakeDestination()
    let allowedFlag = AllowedFlag(allowed)
    try await seedStoredWorkouts(store: store, health: health)
    let runner = makeRunner(store: store, health: health, destination: destination, allowed: allowedFlag)
    return Fixture(store: store, health: health, destination: destination, allowed: allowedFlag, runner: runner)
  }

  @discardableResult
  func run(_ fixture: Fixture, options: RunOptions? = nil) async -> RunOutcome {
    await fixture.runner.run(trigger: .appOpen, options: options ?? backfillOptions) {}
  }

  @Test func theFixtureWindowsAreTheOnesThePlanCountsOn() async throws {
    let fixture = try await makeFixture(allowed: true)
    await run(fixture)

    let intervals = await fixture.health.requestedSampleIntervals[.workouts] ?? []
    #expect(intervals.count == 4)
    #expect(intervals[0].start == date("2026-11-13T15:00:00Z"))
    #expect(intervals[1].start == date(octoberStart))
    #expect(intervals[2].start == date("2026-11-01T03:00:00Z"))
    #expect(intervals[3].start == date("2026-12-01T03:00:00Z"))
  }

  @Test func aRunBeforeTheFlagNeverBackfills() async throws {
    let fixture = try await makeFixture(allowed: false)
    await run(fixture)

    #expect(try fixture.store.workoutEffortBackfillDone() == false)
    #expect(await fixture.health.requestedSampleIntervals[.workouts]?.count == 1)
    #expect(try fixture.store.dirtyEntries().isEmpty)
    #expect(fixture.destination.writeOrder.isEmpty)
  }

  @Test func theBackfillVerifiesWorkoutsAlone() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let allowed = AllowedFlag(true)
    try await seedStoredWorkouts(store: store, health: health)
    let runner = makeRunner(
      store: store, health: health, destination: FakeDestination(), allowed: allowed,
      enabledTypes: [.workouts, .steps])
    await runner.run(trigger: .appOpen, options: backfillOptions) {}

    #expect(try store.workoutEffortBackfillDone())
    let stepsIntervals = await health.requestedSampleIntervals[.steps] ?? []
    #expect(stepsIntervals.count == 1)
    #expect(stepsIntervals.first?.start == date("2026-11-13T15:00:00Z"))
  }

  @Test func aFlagFlippedAfterTheRunnerExistsStillBackfills() async throws {
    let fixture = try await makeFixture(allowed: false)
    fixture.allowed.set(true)
    await run(fixture)

    #expect(try fixture.store.workoutEffortBackfillDone())
  }

  @Test func aCompleteBackfillWritesTheRowAndDirtiesEveryWorkoutDay() async throws {
    let fixture = try await makeFixture(allowed: true)
    let store = fixture.store
    let captured = Mutex<[DirtyEntry]>([])
    fixture.destination.runOnFirstWrite { captured.withLock { $0 = (try? store.dirtyEntries()) ?? [] } }
    await run(fixture)

    #expect(Set(captured.withLock { $0 }.map(\.day)) == [day("2026-10-10"), day("2026-11-05")])
    #expect(Set(captured.withLock { $0 }.map(\.type)) == [.workouts])
    #expect(try store.workoutEffortBackfillDone())
    for path in [octoberJSON, novemberJSON, octoberCSV, novemberCSV] {
      #expect(fixture.destination.writeCount(at: path) == 1)
    }
  }

  @Test func aFailedMiddleWindowLeavesTheRowUnsetAndALaterRunSetsIt() async throws {
    let fixture = try await makeFixture(allowed: true)
    await fixture.health.failSamplesCall(number: 3, for: .workouts)
    let first = await run(fixture)

    #expect(try fixture.store.workoutEffortBackfillDone() == false)
    #expect(first.errors.contains { $0.hasPrefix("verify workouts:") })

    await run(fixture)
    #expect(try fixture.store.workoutEffortBackfillDone())
  }

  @Test func aCancelledPassLeavesTheRowUnset() async throws {
    let fixture = try await makeFixture(allowed: true)
    await fixture.health.cancelCurrentTaskOnSamplesCall(number: 4, for: .workouts)
    await Task { await run(fixture) }.value

    #expect(try fixture.store.workoutEffortBackfillDone() == false)
  }

  @Test func aFailedReadSkipsTheBackfill() async throws {
    let fixture = try await makeFixture(allowed: true)
    await fixture.health.failChanges(for: .workouts)
    let outcome = await run(fixture)

    #expect(outcome.readOutcome == .failed)
    #expect(await fixture.health.requestedSampleIntervals[.workouts]?.count == 1)
    #expect(try fixture.store.workoutEffortBackfillDone() == false)
  }

  @Test func aRefusedReadSkipsTheBackfill() async throws {
    let fixture = try await makeFixture(allowed: true)
    await fixture.health.refuseChanges(for: .workouts)
    let outcome = await run(fixture)

    #expect(outcome.readOutcome == .skippedLocked)
    #expect(await fixture.health.requestedSampleIntervals[.workouts] == nil)
    #expect(try fixture.store.workoutEffortBackfillDone() == false)
  }

  @Test func aLockedRunSkipsTheBackfill() async throws {
    let fixture = try await makeFixture(allowed: true)
    await fixture.health.setReadable(false)
    let outcome = await run(fixture)

    #expect(outcome.readOutcome == .skippedLocked)
    #expect(try fixture.store.workoutEffortBackfillDone() == false)
  }

  @Test func aFailedEarliestLookupLeavesTheRowUnset() async throws {
    let fixture = try await makeFixture(allowed: true)
    await fixture.health.setFailsEarliest(true)
    await run(fixture)

    #expect(try fixture.store.workoutEffortBackfillDone() == false)
  }

  @Test func withoutTheOptionNoRunBackfills() async throws {
    let fixture = try await makeFixture(allowed: true)
    await run(fixture, options: .forTrigger(.backgroundRefresh))

    #expect(try fixture.store.workoutEffortBackfillDone() == false)
  }

  @Test func aMergedBatchStillBackfills() async throws {
    let fixture = try await makeFixture(allowed: true)
    await run(fixture, options: RunOptions.forTrigger(.backgroundRefresh).merged(with: backfillOptions))

    #expect(try fixture.store.workoutEffortBackfillDone())
  }

  @Test func aQueuedRequestAfterASuccessfulBackfillSkipsThePass() async throws {
    let fixture = try await makeFixture(allowed: true)
    await run(fixture)
    #expect(try fixture.store.workoutEffortBackfillDone())
    for entry in try fixture.store.dirtyEntries() { try fixture.store.clearDirty(type: entry.type, day: entry.day) }
    let before = await fixture.health.requestedSampleIntervals[.workouts]?.count ?? 0

    await run(fixture)

    #expect((await fixture.health.requestedSampleIntervals[.workouts]?.count ?? 0) == before + 1)
    #expect(try fixture.store.dirtyEntries().isEmpty)
  }

  @Test func aRelaunchAfterSuccessSkipsThePass() async throws {
    let fixture = try await makeFixture(allowed: true)
    await run(fixture)
    for entry in try fixture.store.dirtyEntries() { try fixture.store.clearDirty(type: entry.type, day: entry.day) }
    let before = await fixture.health.requestedSampleIntervals[.workouts]?.count ?? 0

    let relaunched = makeRunner(
      store: fixture.store, health: fixture.health, destination: fixture.destination, allowed: fixture.allowed)
    await relaunched.run(trigger: .appOpen, options: backfillOptions) {}

    #expect((await fixture.health.requestedSampleIntervals[.workouts]?.count ?? 0) == before + 1)
    #expect(try fixture.store.dirtyEntries().isEmpty)
  }

  @Test func zeroWorkoutsCompletesTheBackfill() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.setEarliest(nil)
    let runner = makeRunner(
      store: store, health: health, destination: FakeDestination(), allowed: AllowedFlag(true))
    await runner.run(trigger: .appOpen, options: backfillOptions) {}

    #expect(try store.workoutEffortBackfillDone())
  }
}
