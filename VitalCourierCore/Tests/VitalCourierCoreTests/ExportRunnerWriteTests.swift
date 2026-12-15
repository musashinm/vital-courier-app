import Foundation
import Synchronization
import Testing

@testable import VitalCourierCore

@Suite struct ExportRunnerWriteTests {
  let now = date("2026-09-30T15:00:00Z")
  let stepsJSON = "Vital Courier/json/steps/2026-09.json"
  let readmePath = "Vital Courier/README.md"
  let note27 = "Vital Courier/daily/2026-09-27.md"

  func makeRunner(store: LocalStore, health: FakeHealthSource, destination: FakeDestination?) -> ExportRunner {
    let fixedNow = now
    return ExportRunner(
      store: store, health: health, destination: { destination }, now: { fixedNow }, timeZone: { saoPaulo })
  }

  func readableRunWithOneStepsSample(store: LocalStore, destination: FakeDestination?) async -> RunOutcome {
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    return await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}
  }

  @Test func aFreshDayWritesJSONNoteAndReadmeThenClearsItsMarks() async throws {
    let store = try LocalStore.inMemory()
    let destination = FakeDestination()

    let outcome = await readableRunWithOneStepsSample(store: store, destination: destination)

    #expect(outcome.daysWritten == 1)
    #expect(destination.paths == [stepsJSON, note27, readmePath])
    #expect(destination.text(at: note27)?.contains("vc_steps: 8412") == true)
    #expect(try store.dirtyEntries().isEmpty)
    let run = try #require(try store.recentRuns(limit: 1).first)
    #expect(run.trigger == "observerWake")
    #expect(run.readOutcome == "read")
    #expect(run.daysWritten == 1)
  }

  @Test func aStepsSampleAcrossMidnightRewritesBothDaysNotes() async throws {
    let store = try LocalStore.inMemory()
    let destination = FakeDestination()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    // 23:30 on the 27th to 00:30 on the 28th, Sao Paulo time.
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")]), for: .steps)
    await health.setStatistic(900, for: .steps, day: day("2026-09-27"))
    await health.setStatistic(300, for: .steps, day: day("2026-09-28"))

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.daysWritten == 2)
    #expect(destination.text(at: note27)?.contains("vc_steps: 900") == true)
    #expect(destination.text(at: "Vital Courier/daily/2026-09-28.md")?.contains("vc_steps: 300") == true)
    #expect(log.all.contains("statistic steps|2026-09-27") && log.all.contains("statistic steps|2026-09-28"))
    #expect(try store.dirtyEntries().isEmpty)
  }

  func lockedStaleStepsDay(store: LocalStore) throws -> FakeHealthSource {
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    return FakeHealthSource()
  }

  @Test func aLockedRunWritesOnlyTheReadmeForStaleDays() async throws {
    let store = try LocalStore.inMemory()
    let health = try lockedStaleStepsDay(store: store)
    await health.setReadable(false)
    let destination = FakeDestination()

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .appIntent, options: .forTrigger(.appIntent)
    ) {}

    #expect(destination.paths == [readmePath])
    #expect(outcome.daysPending == 1)
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test func aLockedRebuildStillWritesJSONForStaleDays() async throws {
    let store = try LocalStore.inMemory()
    let health = try lockedStaleStepsDay(store: store)
    await health.setReadable(false)
    let destination = FakeDestination()

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .rebuildAll, options: .forTrigger(.rebuildAll)
    ) {}

    #expect(destination.paths == [readmePath, stepsJSON])
    #expect(outcome.daysPending == 1)
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test func aFailedJSONWriteOnAStaleDayCountsAsFailed() async throws {
    let store = try LocalStore.inMemory()
    let health = try lockedStaleStepsDay(store: store)
    await health.setReadable(false)
    let destination = FakeDestination()
    destination.failWrites(to: stepsJSON)

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .rebuildAll, options: .forTrigger(.rebuildAll)
    ) {}

    #expect(outcome.daysFailed == 1)
    #expect(outcome.daysPending == 0)
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test(arguments: [("2026-09-05", "2026-09-10"), ("2026-09-20", "2026-09-10")])
  func aFailedMonthFileCountsTheStaleDayAsPendingWhateverTheDayOrder(staleDay: String, freshDay: String) async throws {
    let store = try LocalStore.inMemory()
    for dayText in [staleDay, freshDay] {
      try store.applyChanges(
        HealthChanges(added: [makeSample(start: "\(dayText)T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    }
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day(freshDay))
    let health = FakeHealthSource()
    await health.setReadable(false)
    let destination = FakeDestination()
    destination.failWrites(to: stepsJSON)

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .appIntent, options: .forTrigger(.appIntent)
    ) {}

    #expect(outcome.daysFailed == 1)
    #expect(outcome.daysPending == 1)
  }

  func queueStepsInSeptemberAndAugust(health: FakeHealthSource) async {
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-08-15T12:00:00Z"), makeSample(start: "2026-09-27T12:00:00Z")]),
      for: .steps)
    await health.setStatistic(1, for: .steps, day: day("2026-08-15"))
    await health.setStatistic(2, for: .steps, day: day("2026-09-27"))
  }

  @Test func monthsAreExportedNewestFirst() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsInSeptemberAndAugust(health: health)
    let destination = FakeDestination()

    _ = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    let order = destination.writeOrder
    let septemberNote = try #require(order.firstIndex(of: note27))
    let augustJSON = try #require(order.firstIndex(of: "Vital Courier/json/steps/2026-08.json"))
    #expect(septemberNote < augustJSON)
  }

  @Test func aCancelBetweenMonthsLeavesTheFinishedMonthsFiles() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsInSeptemberAndAugust(health: health)
    await health.cancelCurrentTaskOnStatisticCall(number: 2)
    let destination = FakeDestination()
    let runner = makeRunner(store: store, health: health, destination: destination)

    let outcome = await Task { await runner.run(trigger: .backgroundRefresh, options: .forTrigger(.observerWake)) {} }
      .value

    #expect(destination.text(at: note27)?.contains("vc_steps: 2") == true)
    #expect(destination.text(at: "Vital Courier/daily/2026-08-15.md") == nil)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-08-15")])
    #expect(outcome.daysWritten == 1)
    #expect(outcome.daysPending == 1)
  }

  @Test func aRefusedStatisticStillWritesFreshDays() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [
        makeSample(start: "2026-07-10T12:00:00Z"), makeSample(start: "2026-08-15T12:00:00Z"),
        makeSample(start: "2026-09-27T12:00:00Z"),
      ]),
      for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 2), type: .steps, day: day("2026-09-27"))
    let health = FakeHealthSource()
    await health.setRefuseStatistics(true)
    let destination = FakeDestination()

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(destination.text(at: note27)?.contains("vc_steps: 2") == true)
    #expect(await health.statisticCallCount == 1)
    #expect(outcome.daysWritten == 1)
    #expect(outcome.daysPending == 2)
    #expect(try store.dirtyEntries().map(\.day).sorted() == [day("2026-07-10"), day("2026-08-15")])
  }

  @Test func theReadmeIsWrittenOncePerRun() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsInSeptemberAndAugust(health: health)
    let destination = FakeDestination()

    _ = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(destination.writeCount(at: readmePath) == 1)
  }

  @Test func aFailedNoteWriteKeepsTheMarks() async throws {
    let store = try LocalStore.inMemory()
    let destination = FakeDestination()
    destination.failWrites(to: note27)

    let outcome = await readableRunWithOneStepsSample(store: store, destination: destination)

    #expect(outcome.daysFailed == 1)
    #expect(outcome.errors.count == 1)
    #expect(destination.paths == [readmePath, stepsJSON])
    #expect(try store.dirtyEntries().count == 1)
  }

  @Test func withNoFolderNothingIsWrittenAndMarksStay() async throws {
    let store = try LocalStore.inMemory()

    let outcome = await readableRunWithOneStepsSample(store: store, destination: nil)

    #expect(outcome.errors == ["no folder picked"])
    #expect(outcome.daysPending == 1)
    #expect(try store.dirtyEntries().count == 1)
    #expect(try store.recentRuns(limit: 1).first?.errors == ["no folder picked"])
  }

  @Test func deletingTheLastSampleOfADayDropsTheKeyFromTheNote() async throws {
    let store = try LocalStore.inMemory()
    let destination = FakeDestination()
    let sample = makeSample(start: "2026-09-27T12:00:00Z")
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [sample]), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    let runner = makeRunner(store: store, health: health, destination: destination)
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    await health.queue(HealthChanges(deletedUUIDs: [sample.uuid]), for: .steps)
    await health.setStatistic(nil, for: .steps, day: day("2026-09-27"))
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    let note = try #require(destination.text(at: note27))
    #expect(!note.contains("vc_steps"))
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func oneStaleTypeHoldsBackTheWholeDaysNote() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.queue(
      HealthChanges(added: [makeSample(type: .restingHeartRate, start: "2026-09-27T12:00:00Z", value: .quantity(1))]),
      for: .restingHeartRate)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    await health.failStatistic(for: .restingHeartRate, day: day("2026-09-27"))
    let destination = FakeDestination()

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(destination.text(at: note27) == nil)
    #expect(outcome.daysPending == 1)
    #expect(Set(try store.dirtyEntries().map(\.type)) == [.steps, .restingHeartRate])
  }

  @Test func aMonthFileIsWrittenOncePerRun() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z"), makeSample(start: "2026-09-28T12:00:00Z")]),
      for: .steps)
    await health.setStatistic(1, for: .steps, day: day("2026-09-27"))
    await health.setStatistic(2, for: .steps, day: day("2026-09-28"))
    let destination = FakeDestination()

    let outcome = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.daysWritten == 2)
    #expect(destination.writeCount(at: stepsJSON) == 1)
  }

  @Test func aCancelledRunStopsAndLeavesTheRestDirty() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z"), makeSample(start: "2026-09-28T12:00:00Z")]),
      for: .steps)
    await health.setStatistic(1, for: .steps, day: day("2026-09-27"))
    await health.setStatistic(2, for: .steps, day: day("2026-09-28"))
    let destination = FakeDestination()
    destination.cancelCurrentTaskOnFirstWrite(to: stepsJSON)

    let runner = makeRunner(store: store, health: health, destination: destination)
    // Its own task, so the cancellation the fake triggers never touches the test's task.
    let outcome = await Task { await runner.run(trigger: .backgroundRefresh, options: .forTrigger(.observerWake)) {} }
      .value

    #expect(outcome.daysWritten == 1)
    #expect(outcome.daysPending == 1)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-28")])
  }

  @Test func aFailedReadmeWriteKeepsEveryMarkForARetry() async throws {
    let store = try LocalStore.inMemory()
    let destination = FakeDestination()
    destination.failWrites(to: readmePath)

    let outcome = await readableRunWithOneStepsSample(store: store, destination: destination)

    #expect(outcome.errors.count == 1)
    #expect(outcome.daysWritten == 0)
    #expect(outcome.daysFailed == 1)
    #expect(destination.paths == [stepsJSON, note27])
    #expect(try store.dirtyEntries().count == 1)
  }

  @Test func aSampleArrivingMidRunKeepsItsStaleMark() async throws {
    let store = try LocalStore.inMemory()
    let destination = FakeDestination()
    // The README is written before the daily values now, so the late sample arrives with the month's JSON instead.
    destination.runOnFirstWrite(to: stepsJSON) {
      do {
        try store.applyChanges(
          HealthChanges(added: [makeSample(start: "2026-09-27T13:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
      } catch {
        Issue.record("re-dirtying failed: \(error)")
      }
    }

    // The note is still written with the values read before the late sample; its mark stays, so the next run rewrites it.
    let outcome = await readableRunWithOneStepsSample(store: store, destination: destination)

    #expect(outcome.daysWritten == 0)
    #expect(outcome.daysPending == 1)
    #expect(outcome.daysFailed == 0)
    #expect(outcome.errors.isEmpty)
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  // MARK: Workouts

  typealias FormatSettings = ExportRunnerFormatTests.FormatSettings

  let workoutsJSON = "Vital Courier/json/workouts/2026-09.json"
  let workoutsCSV = "Vital Courier/csv/workouts/2026-09.csv"

  func makeAllFormatsRunner(store: LocalStore, health: FakeHealthSource, destination: FakeDestination) -> ExportRunner {
    let formats = FormatSettings()
    formats.selected = [.json, .markdown, .csv]
    formats.covered = [.json, .markdown, .csv]
    let fixedNow = now
    return ExportRunner(
      store: store, health: health, destination: { destination }, now: { fixedNow }, timeZone: { saoPaulo },
      exportFormats: { formats.selected }, coveredExportFormats: { formats.covered },
      setCoveredExportFormats: { formats.covered = $0 })
  }

  func workout(
    _ source: String, _ start: String, _ end: String, duration: Double, energy: Double? = nil
  ) -> HealthSample {
    makeSample(
      type: .workouts, start: start, end: end, value: .category("running"), source: source,
      device: source == "Watch" ? "Apple Watch" : "iPhone",
      workout: WorkoutTotals(duration: duration, activeEnergy: energy))
  }

  func run(_ runner: ExportRunner, _ trigger: Trigger = .observerWake) async -> RunOutcome {
    await runner.run(trigger: trigger, options: .forTrigger(trigger)) {}
  }

  /// A Watch run and a Strava copy of it on 2026-09-27: 09:00 for 45 minutes and 09:02 for 48.
  /// With energies, the copies differ (500 and 300 kcal in joules), so a note that summed both would show 800.
  func queueOverlappingPair(_ health: FakeHealthSource, withEnergies: Bool = false) async {
    let watch = workout(
      "Watch", "2026-09-27T12:00:00Z", "2026-09-27T12:45:00Z", duration: 2700, energy: withEnergies ? 2_092_000 : nil)
    let strava = workout(
      "Strava", "2026-09-27T12:02:00Z", "2026-09-27T12:50:00Z", duration: 2880, energy: withEnergies ? 1_255_200 : nil)
    await health.queue(HealthChanges(added: [watch, strava]), for: .workouts)
  }

  @Test func anOverlappingPairIsKeptInFilesAndDedupedInTheNote() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueOverlappingPair(health, withEnergies: true)
    let destination = FakeDestination()

    _ = await run(makeAllFormatsRunner(store: store, health: health, destination: destination))

    let json = try #require(destination.text(at: workoutsJSON))
    #expect(json.components(separatedBy: "\"uuid\"").count - 1 == 2)
    #expect(try #require(destination.text(at: workoutsCSV)).split(separator: "\n").count == 3)
    let note = try #require(destination.text(at: note27))
    #expect(note.contains("vc_workouts: 1\n"))
    #expect(note.contains("vc_workout_minutes: 45\n"))
    // The Watch copy wins with 500 kcal; summing both copies would write 800.
    #expect(note.contains("vc_workout_kcal: 500\n"))
    #expect(note.hasSuffix("## Workouts\n\n- 09:00 Running, 45 min, 500 kcal\n"))
  }

  @Test func changingThePreferenceSwapsTheNoteLine() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueOverlappingPair(health)
    let destination = FakeDestination()
    let runner = makeAllFormatsRunner(store: store, health: health, destination: destination)
    _ = await run(runner)

    try store.setWorkoutSourcePreference("Strava")
    _ = await run(runner)

    let note = try #require(destination.text(at: note27))
    #expect(note.contains("vc_workouts: 1\n"))
    #expect(note.contains("vc_workout_minutes: 48\n"))
    #expect(note.hasSuffix("## Workouts\n\n- 09:02 Running, 48 min\n"))
  }

  @Test func aCommittedPreferenceChangesTheNextExportsCount() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let long = workout("Watch", "2026-09-27T12:00:00Z", "2026-09-27T14:00:00Z", duration: 7200)
    let firstShort = workout("Strava", "2026-09-27T12:00:00Z", "2026-09-27T12:30:00Z", duration: 1800)
    let secondShort = workout("Strava", "2026-09-27T13:00:00Z", "2026-09-27T13:30:00Z", duration: 1800)
    await health.queue(HealthChanges(added: [long, firstShort, secondShort]), for: .workouts)
    let destination = FakeDestination()
    let runner = makeAllFormatsRunner(store: store, health: health, destination: destination)

    _ = await run(runner)
    #expect(try #require(destination.text(at: note27)).contains("vc_workouts: 1\n"))
    #expect(try store.dailyValues(day: day("2026-09-27"))[.workouts]?.value == 1)

    try store.setWorkoutSourcePreference("Strava")
    _ = await run(runner)
    #expect(try #require(destination.text(at: note27)).contains("vc_workouts: 2\n"))
    #expect(try store.dailyValues(day: day("2026-09-27"))[.workouts]?.value == 2)
  }

  @Test func aStepsRewriteKeepsTheWorkoutKeys() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueOverlappingPair(health)
    let destination = FakeDestination()
    let runner = makeAllFormatsRunner(store: store, health: health, destination: destination)
    _ = await run(runner)

    try store.saveDailyValue(DailyValue(value: 9000), type: .steps, day: day("2026-09-27"))
    _ = await run(runner)

    let note = try #require(destination.text(at: note27))
    #expect(note.contains("vc_steps: 9000\n"))
    #expect(note.contains("vc_workouts: 1\n"))
    #expect(note.hasSuffix("- 09:00 Running, 45 min\n"))
  }

  @Test func aLockedRunRightAfterAPreferenceChangeLeavesTheNotePending() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueOverlappingPair(health)
    let destination = FakeDestination()
    let runner = makeAllFormatsRunner(store: store, health: health, destination: destination)
    _ = await run(runner)
    let before = try #require(destination.text(at: note27))

    try store.setWorkoutSourcePreference("Strava")
    await health.setReadable(false)
    let outcome = await run(runner, .appIntent)

    #expect(destination.text(at: note27) == before)
    #expect(outcome.daysPending == 1)
    #expect(outcome.daysWritten == 0)
  }

  @Test func aLockedStepsRewriteUsesTheChosenSource() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueOverlappingPair(health)
    let destination = FakeDestination()
    let runner = makeAllFormatsRunner(store: store, health: health, destination: destination)
    try store.setWorkoutSourcePreference("Strava")
    _ = await run(runner)
    #expect(try #require(destination.text(at: note27)).hasSuffix("- 09:02 Running, 48 min\n"))

    try store.saveDailyValue(DailyValue(value: 9000), type: .steps, day: day("2026-09-27"))
    await health.setReadable(false)
    _ = await run(runner, .appIntent)

    let note = try #require(destination.text(at: note27))
    #expect(note.contains("vc_steps: 9000\n"))
    #expect(note.hasSuffix("## Workouts\n\n- 09:02 Running, 48 min\n"))
  }

  @Test func workoutsAcrossAMonthEndStayInTheirStartMonth() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    // 23:40 on the 30th to 00:20 on the 1st, Sao Paulo time.
    let late = workout("Watch", "2026-10-01T02:40:00Z", "2026-10-01T03:20:00Z", duration: 2400)
    await health.queue(HealthChanges(added: [late]), for: .workouts)
    let destination = FakeDestination()

    _ = await run(makeAllFormatsRunner(store: store, health: health, destination: destination))

    #expect(destination.paths.contains(workoutsJSON))
    #expect(!destination.paths.contains("Vital Courier/json/workouts/2026-10.json"))
    #expect(destination.text(at: "Vital Courier/daily/2026-09-30.md")?.contains("vc_workouts: 1\n") == true)
    #expect(!destination.paths.contains("Vital Courier/daily/2026-10-01.md"))
    // The CSV follows the JSON: one row in September's file, no October file.
    let septemberRows = try #require(destination.text(at: workoutsCSV)).split(separator: "\n")
    #expect(septemberRows.count == 2)
    #expect(septemberRows.last?.contains("2026-09-30T23:40:00.000-03:00") == true)
    #expect(!destination.paths.contains("Vital Courier/csv/workouts/2026-10.csv"))
  }

  @Test func aFailedPreferenceReadFailsTheDirtyDaysAndKeepsTheirMarks() async throws {
    let store = try LocalStore.inMemory()
    let steps27 = makeSample(start: "2026-09-27T12:00:00Z")
    let steps28 = makeSample(start: "2026-09-28T12:00:00Z")
    let watch = workout("Watch", "2026-09-27T12:00:00Z", "2026-09-27T12:45:00Z", duration: 2700)
    try store.applyChanges(HealthChanges(added: [steps27, steps28]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.applyChanges(HealthChanges(added: [watch]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-27"))
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-28"))
    try store.saveDailyValue(DailyValue(value: 1), type: .workouts, day: day("2026-09-27"))
    let before = try store.dirtyEntries()
    try await store.dbQueue.write { try $0.execute(sql: "DROP TABLE setting") }
    let destination = FakeDestination()

    let outcome = await run(
      makeAllFormatsRunner(store: store, health: FakeHealthSource(), destination: destination), .appIntent)

    #expect(before.count == 3 && before.allSatisfy(\.fresh))
    #expect(outcome.daysFailed == 2)
    #expect(outcome.daysWritten == 0)
    #expect(outcome.errors.filter { $0.hasPrefix("write:") }.count == 1)
    #expect(destination.paths.isEmpty)
    #expect(Set(try store.dirtyEntries()) == Set(before))
  }
}

/// Settings-driven format selection (spec, Format setting).
@Suite struct ExportRunnerFormatTests {
  let now = date("2026-09-30T15:00:00Z")
  let stepsJSON = "Vital Courier/json/steps/2026-09.json"
  let readmePath = "Vital Courier/README.md"
  let note27 = "Vital Courier/daily/2026-09-27.md"

  /// The selected and covered formats, changeable between and during runs.
  final class FormatSettings: Sendable {
    private let state = Mutex<(selected: Set<ExportFormat>, covered: Set<ExportFormat>)>(
      (ExportFormat.defaultSelection, ExportFormat.defaultSelection))
    var selected: Set<ExportFormat> {
      get { state.withLock { $0.selected } }
      set { state.withLock { $0.selected = newValue } }
    }
    var covered: Set<ExportFormat> {
      get { state.withLock { $0.covered } }
      set { state.withLock { $0.covered = newValue } }
    }
  }

  func makeRunner(
    store: LocalStore, health: FakeHealthSource, destination: FakeDestination?, formats: FormatSettings
  ) -> ExportRunner {
    let fixedNow = now
    return ExportRunner(
      store: store, health: health, destination: { destination }, now: { fixedNow }, timeZone: { saoPaulo },
      exportFormats: { formats.selected }, coveredExportFormats: { formats.covered },
      setCoveredExportFormats: { formats.covered = $0 })
  }

  func queueStepsSample(health: FakeHealthSource, uuid: UUID = UUID(), start: String = "2026-09-27T12:00:00Z") async {
    await health.queue(HealthChanges(added: [makeSample(start: start, uuid: uuid)]), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
  }

  func run(_ runner: ExportRunner, _ trigger: Trigger = .observerWake) async -> RunOutcome {
    await runner.run(trigger: trigger, options: .forTrigger(trigger)) {}
  }

  @Test func markdownOnlyWritesNoJSONAndClearsMarks() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsSample(health: health)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.markdown]

    let outcome = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    #expect(outcome.daysWritten == 1)
    #expect(destination.paths == [note27, readmePath])
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func jsonOnlyWritesNoNotesAndClearsFreshMarks() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsSample(health: health)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json]

    let outcome = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    #expect(outcome.daysWritten == 1)
    #expect(destination.paths == [stepsJSON, readmePath])
    #expect(destination.text(at: readmePath)?.contains("daily/") == false)
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func markdownOnlyLockedRebuildWritesOnlyTheReadmeAndKeepsMarks() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setReadable(false)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.markdown]

    let outcome = await run(
      makeRunner(store: store, health: health, destination: destination, formats: formats), .rebuildAll)

    #expect(destination.paths == [readmePath])
    #expect(outcome.daysWritten == 0)
    #expect(outcome.daysPending == 1)
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test func csvOnlyWritesTheCSVAndClearsMarks() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsSample(health: health)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.csv]

    let outcome = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    #expect(destination.paths == ["Vital Courier/csv/steps/2026-09.csv", readmePath])
    #expect(outcome.daysWritten == 1)
    #expect(try store.dirtyEntries().isEmpty)
    #expect(formats.covered == [.csv])
  }

  /// One steps day with its daily value saved and no marks left, as after a finished run.
  func storeWithAFinishedStepsDay() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 8412), type: .steps, day: day("2026-09-27"))
    try store.clearDirty(type: .steps, day: day("2026-09-27"))
    return store
  }

  @Test func aNewlySelectedFormatBackfillsWithoutHealthQueries() async throws {
    let store = try storeWithAFinishedStepsDay()
    let health = FakeHealthSource()
    await health.setRefuseReads(true)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.covered = [.markdown]

    let outcome = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    #expect(outcome.daysWritten == 1)
    #expect(destination.paths == [stepsJSON, note27, readmePath])
    #expect(await health.statisticCallCount == 0)
    #expect(formats.covered == [.json, .markdown])
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func aFormatTurnedOnDuringARunBackfillsInTheNextRun() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsSample(health: health)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.markdown]
    destination.runOnFirstWrite(to: note27) { formats.selected = [.json, .markdown] }
    let runner = makeRunner(store: store, health: health, destination: destination, formats: formats)

    _ = await run(runner)

    #expect(!destination.paths.contains(stepsJSON))
    #expect(try store.dirtyEntries().isEmpty)
    #expect(formats.covered == [.markdown])

    let followUp = await run(runner)

    #expect(followUp.daysWritten == 1)
    #expect(destination.paths.contains(stepsJSON))
    #expect(destination.writeCount(at: note27) == 2)
    #expect(formats.covered == [.json, .markdown])
  }

  @Test func aFormatTurnedOffThenOnAcrossARunBackfillsAgain() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsSample(health: health)
    let destination = FakeDestination()
    let formats = FormatSettings()
    let runner = makeRunner(store: store, health: health, destination: destination, formats: formats)
    _ = await run(runner)
    #expect(destination.writeCount(at: stepsJSON) == 1)

    formats.selected = [.markdown]
    let laterSample = UUID()
    await queueStepsSample(health: health, uuid: laterSample, start: "2026-09-27T14:00:00Z")
    _ = await run(runner)
    #expect(formats.covered == [.markdown])
    #expect(destination.writeCount(at: stepsJSON) == 1)

    formats.selected = [.json, .markdown]
    _ = await run(runner)

    #expect(destination.writeCount(at: stepsJSON) == 2)
    #expect(destination.text(at: stepsJSON)?.contains(laterSample.uuidString) == true)
    #expect(formats.covered == [.json, .markdown])
  }

  @Test func aFailedBackfillMarkLeavesCoveredUnchanged() async throws {
    let store = try storeWithAFinishedStepsDay()
    try await store.dbQueue.write { db in try db.execute(sql: "DROP TABLE dirty") }
    let health = FakeHealthSource()
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.covered = [.markdown]

    let outcome = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    #expect(outcome.errors.contains { $0.hasPrefix("export formats:") })
    #expect(formats.covered == [.markdown])
    #expect(destination.paths.isEmpty)
    #expect(await health.statisticCallCount == 0)
  }

  @Test func dailyValuesAreStoredWhateverTheFormats() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await queueStepsSample(health: health)
    let formats = FormatSettings()
    formats.selected = [.json]

    _ = await run(makeRunner(store: store, health: health, destination: FakeDestination(), formats: formats))

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.steps: DailyValue(value: 8412)])
  }

  @Test func aDaylightSampleIsExportedInSecondsWhileTheNoteShowsTruncatedMinutes() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let sample = makeSample(
      type: .timeInDaylight, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:30:00Z", value: .quantity(1800))
    await health.queue(HealthChanges(added: [sample]), for: .timeInDaylight)
    await health.setStatistic(30.9, for: .timeInDaylight, day: day("2026-09-27"))
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json, .csv, .markdown]

    _ = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    let json = destination.text(at: "Vital Courier/json/time-in-daylight/2026-09.json")
    #expect(json?.contains("\"value\":1800}") == true)
    #expect(json?.contains("\"unit\":\"s\"") == true)
    #expect(
      destination.text(at: "Vital Courier/csv/time-in-daylight/2026-09.csv")?.contains(",1800.0,s,") == true)
    #expect(destination.text(at: "Vital Courier/daily/2026-09-27.md")?.contains("vc_daylight_minutes: 30\n") == true)
  }

  @Test func physicalEffortIsExportedInMETsWhileTheNoteShowsTheDaysRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let resting = makeSample(
      type: .physicalEffort, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1.2),
      metadata: ["HKPhysicalEffortEstimationType": "2"])
    let ride = makeSample(
      type: .physicalEffort, start: "2026-09-27T20:00:00Z", end: "2026-09-27T20:01:00Z", value: .quantity(9.6))
    await health.queue(HealthChanges(added: [resting, ride]), for: .physicalEffort)
    // Not the raw samples' figures: the note has to show the statistic.
    await health.setStatisticRange(
      DailyStatistic(value: 3.44, minimum: 1, maximum: 13.46), for: .physicalEffort, day: day("2026-09-27"))
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json, .csv, .markdown]

    _ = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    let json = destination.text(at: "Vital Courier/json/physical-effort/2026-09.json")
    #expect(json?.contains("\"value\":1.2}") == true)
    #expect(json?.contains("\"value\":9.6}") == true)
    #expect(json?.contains("\"unit\":\"kcal/(kg*hr)\"") == true)
    #expect(json?.contains("\"HKPhysicalEffortEstimationType\":\"2\"") == true)
    let csv = destination.text(at: "Vital Courier/csv/physical-effort/2026-09.csv")
    let csvRows = (csv ?? "").split(separator: "\n").map(String.init)
    let restingRow = csvRows.first { $0.hasPrefix(resting.uuid.uuidString + ",") }
    let rideRow = csvRows.first { $0.hasPrefix(ride.uuid.uuidString + ",") }
    #expect(csvRows.count == 3)
    #expect(restingRow?.contains(",1.2,kcal/(kg*hr),") == true)
    #expect(restingRow?.hasSuffix(",\"{\"\"HKPhysicalEffortEstimationType\"\":\"\"2\"\"}\"") == true)
    #expect(rideRow?.contains(",9.6,kcal/(kg*hr),") == true)
    #expect(rideRow?.hasSuffix(",{}") == true)
    #expect(
      destination.text(at: "Vital Courier/daily/2026-09-27.md")?.contains(
        "vc_physical_effort: 3.4\nvc_physical_effort_min: 1.0\nvc_physical_effort_max: 13.5\n") == true)
  }

  @Test func aBreathingDisturbancesNightAcrossAMonthEndKeepsItsRowInTheStartMonthAndItsKeyOnTheWakeDay() async throws {
    // 23:40 on Aug 31 to 07:10 on Sep 1 in Tokyo, which Sao Paulo (the export zone) sees as 11:40 to 19:10 on Aug 31 (Time in Daylight and Breathing Disturbances Spec, Edge cases and Testing).
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let night = makeSample(
      type: .breathingDisturbances, start: "2026-08-31T14:40:00Z", end: "2026-08-31T22:10:00Z", value: .quantity(10.99),
      zone: "Asia/Tokyo")
    await health.queue(HealthChanges(added: [night]), for: .breathingDisturbances)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json, .csv, .markdown]
    let runner = makeRunner(store: store, health: health, destination: destination, formats: formats)

    _ = await run(runner)

    #expect(
      destination.text(at: "Vital Courier/json/breathing-disturbances/2026-08.json")?.contains(night.uuid.uuidString)
        == true)
    #expect(
      destination.text(at: "Vital Courier/csv/breathing-disturbances/2026-08.csv")?.contains(night.uuid.uuidString)
        == true)
    // The raw files keep 10.99 and the count unit, while the note rounds to one decimal.
    let augustJSON = destination.text(at: "Vital Courier/json/breathing-disturbances/2026-08.json")
    #expect(augustJSON?.contains("\"value\":10.99}") == true)
    #expect(augustJSON?.contains("\"unit\":\"count\"") == true)
    #expect(
      destination.text(at: "Vital Courier/csv/breathing-disturbances/2026-08.csv")?.contains(",10.99,count,") == true)
    // The September 1 wake-day mark is fresh, so September's month files are written, but without this sample: the JSON has an empty `samples` array and the CSV only its header.
    #expect(
      destination.text(at: "Vital Courier/json/breathing-disturbances/2026-09.json")?.contains("\"samples\":[]")
        == true)
    #expect(
      destination.text(at: "Vital Courier/csv/breathing-disturbances/2026-09.csv")
        == "uuid,start,end,value,unit,source,device,metadata\n")
    #expect(
      destination.text(at: "Vital Courier/daily/2026-09-01.md")?.contains("vc_breathing_disturbances: 11.0\n") == true)
    #expect(destination.text(at: "Vital Courier/daily/2026-08-31.md")?.contains("vc_breathing_disturbances") != true)

    await health.queue(HealthChanges(deletedUUIDs: [night.uuid]), for: .breathingDisturbances)
    _ = await run(runner)

    #expect(destination.text(at: "Vital Courier/daily/2026-09-01.md")?.contains("vc_breathing_disturbances") == false)
    #expect(try store.dailyValues(day: day("2026-09-01"))[.breathingDisturbances] == nil)
  }

  @Test func bodyCompositionIsExportedInHealthKitUnitsWhileTheNoteShowsPercent() async throws {
    // 05:00 on Sep 1 in Tokyo is 17:00 on Aug 31 in Sao Paulo (the export zone):
    // the row and the note key follow the sample's own zone (Body Fat, Lean Body Mass and BMI Spec).
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let start = "2026-08-31T20:00:00Z"
    let bodyFat = makeSample(type: .bodyFatPercentage, start: start, value: .quantity(0.224), zone: "Asia/Tokyo")
    let leanMass = makeSample(type: .leanBodyMass, start: start, value: .quantity(55.9), zone: "Asia/Tokyo")
    let index = makeSample(type: .bodyMassIndex, start: start, value: .quantity(23.5), zone: "Asia/Tokyo")
    await health.queue(HealthChanges(added: [bodyFat]), for: .bodyFatPercentage)
    await health.queue(HealthChanges(added: [leanMass]), for: .leanBodyMass)
    await health.queue(HealthChanges(added: [index]), for: .bodyMassIndex)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json, .csv, .markdown]
    let runner = makeRunner(store: store, health: health, destination: destination, formats: formats)

    _ = await run(runner)

    let root = "Vital Courier/"
    let fatJSON = destination.text(at: root + "json/body-fat-percentage/2026-09.json")
    #expect(fatJSON?.contains("\"value\":0.224}") == true)
    #expect(fatJSON?.contains("\"unit\":\"%\"") == true)
    #expect(destination.text(at: root + "csv/body-fat-percentage/2026-09.csv")?.contains(",0.224,%,") == true)
    let leanJSON = destination.text(at: root + "json/lean-body-mass/2026-09.json")
    #expect(leanJSON?.contains("\"value\":55.9}") == true)
    #expect(leanJSON?.contains("\"unit\":\"kg\"") == true)
    #expect(destination.text(at: root + "csv/lean-body-mass/2026-09.csv")?.contains(",55.9,kg,") == true)
    let indexJSON = destination.text(at: root + "json/body-mass-index/2026-09.json")
    #expect(indexJSON?.contains("\"value\":23.5}") == true)
    #expect(indexJSON?.contains("\"unit\":\"count\"") == true)
    #expect(destination.text(at: root + "csv/body-mass-index/2026-09.csv")?.contains(",23.5,count,") == true)
    #expect(
      destination.text(at: root + "json/body-fat-percentage/2026-08.json")?.contains(bodyFat.uuid.uuidString) != true)
    let septemberFirst = destination.text(at: root + "daily/2026-09-01.md")
    #expect(septemberFirst?.contains("vc_body_fat_pct: 22.4\n") == true)
    #expect(septemberFirst?.contains("vc_lean_body_mass_kg: 55.9\n") == true)
    #expect(septemberFirst?.contains("vc_bmi: 23.5\n") == true)
    // Nothing of this sample lands in Sao Paulo's August: no raw file and no note for Aug 31.
    for folder in ["body-fat-percentage", "lean-body-mass", "body-mass-index"] {
      #expect(!destination.paths.contains(root + "json/\(folder)/2026-08.json"))
      #expect(!destination.paths.contains(root + "csv/\(folder)/2026-08.csv"))
    }
    #expect(!destination.paths.contains(root + "daily/2026-08-31.md"))

    await health.queue(HealthChanges(deletedUUIDs: [bodyFat.uuid]), for: .bodyFatPercentage)
    _ = await run(runner)

    let afterDeletion = destination.text(at: root + "daily/2026-09-01.md")
    #expect(afterDeletion?.contains("vc_body_fat_pct") == false)
    #expect(afterDeletion?.contains("vc_lean_body_mass_kg: 55.9\n") == true)
    #expect(afterDeletion?.contains("vc_bmi: 23.5\n") == true)
    #expect(try store.dailyValues(day: day("2026-09-01"))[.bodyFatPercentage] == nil)
  }

  @Test func sportTypesAreExportedInHealthKitUnitsAndARideAcrossAMonthEndStaysInItsStartMonth() async throws {
    // The ride runs from 23:30 on Aug 31 to 00:30 on Sep 1 in Sao Paulo, the export zone.
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let ride = makeSample(
      type: .cyclingDistance, start: "2026-09-01T02:30:00Z", end: "2026-09-01T03:30:00Z", value: .quantity(18296))
    let swim = makeSample(type: .swimmingDistance, start: "2026-08-31T15:00:00Z", value: .quantity(1474.6))
    let firstRecovery = makeSample(type: .heartRateRecovery, start: "2026-08-31T15:00:00Z", value: .quantity(0.4))
    let secondRecovery = makeSample(type: .heartRateRecovery, start: "2026-08-31T20:00:00Z", value: .quantity(0.66))
    await health.queue(HealthChanges(added: [ride]), for: .cyclingDistance)
    await health.queue(HealthChanges(added: [swim]), for: .swimmingDistance)
    await health.queue(HealthChanges(added: [firstRecovery, secondRecovery]), for: .heartRateRecovery)
    await health.setStatistic(9.1, for: .cyclingDistance, day: day("2026-08-31"))
    await health.setStatistic(9.196, for: .cyclingDistance, day: day("2026-09-01"))
    // Not the raw sample's 1474.6: the note has to show the statistic.
    await health.setStatistic(1524.6, for: .swimmingDistance, day: day("2026-08-31"))
    // Not the raw readings' 31.8 average: the note has to show the statistic.
    await health.setStatistic(34.8, for: .heartRateRecovery, day: day("2026-08-31"))
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json, .csv, .markdown]
    let runner = makeRunner(store: store, health: health, destination: destination, formats: formats)

    _ = await run(runner)

    let root = "Vital Courier/"
    let rideID = ride.uuid.uuidString
    let rideJSON = destination.text(at: root + "json/cycling-distance/2026-08.json")
    #expect(rideJSON?.contains("\"value\":18296}") == true)
    #expect(rideJSON?.contains("\"unit\":\"m\"") == true)
    #expect(rideJSON?.components(separatedBy: rideID).count == 2)
    let rideCSV = destination.text(at: root + "csv/cycling-distance/2026-08.csv")
    #expect(rideCSV?.contains(",18296.0,m,") == true)
    #expect(rideCSV?.components(separatedBy: rideID).count == 2)
    #expect(destination.text(at: root + "json/cycling-distance/2026-09.json")?.contains(rideID) != true)
    #expect(destination.text(at: root + "csv/cycling-distance/2026-09.csv")?.contains(rideID) != true)
    let swimJSON = destination.text(at: root + "json/swimming-distance/2026-08.json")
    #expect(swimJSON?.contains("\"value\":1474.6}") == true)
    #expect(swimJSON?.contains("\"unit\":\"m\"") == true)
    #expect(destination.text(at: root + "csv/swimming-distance/2026-08.csv")?.contains(",1474.6,m,") == true)
    let recoveryJSON = destination.text(at: root + "json/heart-rate-recovery/2026-08.json")
    #expect(recoveryJSON?.contains("\"value\":0.4}") == true)
    #expect(recoveryJSON?.contains("\"value\":0.66}") == true)
    #expect(recoveryJSON?.contains("\"unit\":\"count/s\"") == true)
    let recoveryCSV = destination.text(at: root + "csv/heart-rate-recovery/2026-08.csv")
    #expect(recoveryCSV?.contains(",0.4,count/s,") == true)
    #expect(recoveryCSV?.contains(",0.66,count/s,") == true)
    let augustLast = destination.text(at: root + "daily/2026-08-31.md")
    #expect(augustLast?.contains("vc_cycling_km: 9.10\nvc_swimming_m: 1525\n") == true)
    #expect(augustLast?.contains("vc_hr_recovery_bpm: 35\n") == true)
    let septemberFirst = destination.text(at: root + "daily/2026-09-01.md")
    #expect(septemberFirst?.contains("vc_cycling_km: 9.20\n") == true)
    #expect(septemberFirst?.contains("vc_swimming_m") == false)
    #expect(septemberFirst?.contains("vc_hr_recovery_bpm") == false)

    await health.queue(HealthChanges(deletedUUIDs: [ride.uuid]), for: .cyclingDistance)
    await health.setStatistic(nil, for: .cyclingDistance, day: day("2026-08-31"))
    await health.setStatistic(nil, for: .cyclingDistance, day: day("2026-09-01"))
    _ = await run(runner)

    let augustAfter = destination.text(at: root + "daily/2026-08-31.md")
    #expect(augustAfter?.contains("vc_cycling_km") == false)
    #expect(augustAfter?.contains("vc_swimming_m: 1525\n") == true)
    #expect(augustAfter?.contains("vc_hr_recovery_bpm: 35\n") == true)
    let septemberAfter = try #require(destination.text(at: root + "daily/2026-09-01.md"))
    #expect(!septemberAfter.contains("vc_cycling_km"))
    let rideJSONAfter = try #require(destination.text(at: root + "json/cycling-distance/2026-08.json"))
    #expect(rideJSONAfter.contains("\"samples\":[]"))
    #expect(!rideJSONAfter.contains(rideID))
    let rideCSVAfter = try #require(destination.text(at: root + "csv/cycling-distance/2026-08.csv"))
    #expect(rideCSVAfter == "uuid,start,end,value,unit,source,device,metadata\n")
  }

  @Test func aBreathingDisturbancesNightStartingInAnotherZonesAugustStaysInAugustFilesNotTheExportZonesSeptember()
    async throws
  {
    // 22:00 on Aug 31 to 06:00 on Sep 1 in Los Angeles (PDT, UTC-7), which Sao Paulo (the export zone, UTC-3) sees as 02:00 to 10:00 on Sep 1: grouping by the export zone would put the row in September.
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let night = makeSample(
      type: .breathingDisturbances, start: "2026-09-01T05:00:00Z", end: "2026-09-01T13:00:00Z", value: .quantity(3.1),
      zone: "America/Los_Angeles")
    await health.queue(HealthChanges(added: [night]), for: .breathingDisturbances)
    let destination = FakeDestination()
    let formats = FormatSettings()
    formats.selected = [.json, .csv]

    _ = await run(makeRunner(store: store, health: health, destination: destination, formats: formats))

    #expect(
      destination.text(at: "Vital Courier/json/breathing-disturbances/2026-08.json")?.contains(night.uuid.uuidString)
        == true)
    #expect(
      destination.text(at: "Vital Courier/csv/breathing-disturbances/2026-08.csv")?.contains(night.uuid.uuidString)
        == true)
    #expect(
      destination.text(at: "Vital Courier/json/breathing-disturbances/2026-09.json")?.contains("\"samples\":[]")
        == true)
    #expect(
      destination.text(at: "Vital Courier/csv/breathing-disturbances/2026-09.csv")
        == "uuid,start,end,value,unit,source,device,metadata\n")
  }
}

// MARK: Effort rewrite after the upgrade

extension ExportRunnerWriteTests {
  func makeEffortRewriteRunner(store: LocalStore, health: FakeHealthSource, destination: FakeDestination)
    -> ExportRunner
  {
    let formats: Set<ExportFormat> = [.json, .markdown, .csv]
    return ExportRunner(
      store: store, health: health, destination: { destination }, now: { date("2026-12-13T15:00:00Z") },
      timeZone: { saoPaulo }, enabledTypes: { [.workouts] }, exportFormats: { formats },
      coveredExportFormats: { formats }, workoutEffortBackfillAllowed: { true })
  }

  @Test func anExportedUnratedMonthIsRewrittenWithFifteenColumns() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let destination = FakeDestination()
    let sample = makeSample(
      type: .workouts, start: "2026-10-10T12:00:00Z", value: .category("running"),
      workout: WorkoutTotals(duration: 1800))
    try store.applyChanges(HealthChanges(added: [sample]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-10-10"))
    #expect(try store.dirtyEntries().isEmpty)
    await health.setSamples([sample], for: .workouts)
    await health.setEarliest(sample.start)
    // What 0.6.0 left behind: a 13-column CSV and a JSON whose workout has no effort keys.
    let csvPath = "Vital Courier/csv/workouts/2026-10.csv"
    let jsonPath = "Vital Courier/json/workouts/2026-10.json"
    let legacyHeader = CSVWriter.header + ",duration,activeEnergy,distance,heartRateAverage,heartRateMaximum"
    let legacyRow =
      sample.uuid.uuidString + ",2026-10-10T12:00:00Z,2026-10-10T12:30:00Z,running,s,old,,,1800,,,,"
    try destination.write(Data((legacyHeader + "\n" + legacyRow + "\n").utf8), to: csvPath)
    try destination.write(
      Data(#"{"samples":[{"uuid":"\#(sample.uuid.uuidString)","workout":{"duration":1800}}]}"#.utf8), to: jsonPath)

    _ = await run(makeEffortRewriteRunner(store: store, health: health, destination: destination), .appOpen)

    #expect(destination.writeCount(at: csvPath) == 2)
    #expect(destination.writeCount(at: jsonPath) == 2)
    let csv = try #require(destination.text(at: csvPath))
    #expect(!csv.contains(",old"))
    #expect(csv.hasPrefix(CSVWriter.workoutHeader + "\n"))
    #expect(csv.hasPrefix("uuid,start,end,value,unit,source,device,metadata,duration,"))
    #expect(csv.split(separator: "\n")[0].hasSuffix(",effortScore,estimatedEffortScore"))
    #expect(csv.split(separator: "\n")[1].hasSuffix(",,"))
    let json = try #require(destination.text(at: "Vital Courier/json/workouts/2026-10.json"))
    let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    let samples = try #require(object["samples"] as? [[String: Any]])
    let workout = try #require(samples.first?["workout"] as? [String: Any])
    #expect(workout["effortScore"] is NSNull)
    #expect(workout["estimatedEffortScore"] is NSNull)
  }

  @Test func anExistingNoteGainsTheEffort() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let destination = FakeDestination()
    let uuid = UUID()
    let unrated = makeSample(
      type: .workouts, start: "2026-10-10T12:00:00Z", end: "2026-10-10T12:30:00Z", value: .category("running"),
      uuid: uuid, workout: WorkoutTotals(duration: 1800))
    try store.applyChanges(HealthChanges(added: [unrated]), for: .workouts, fallbackTimeZone: saoPaulo)
    await health.setSamples([unrated], for: .workouts)
    await health.setEarliest(unrated.start)
    let runner = makeEffortRewriteRunner(store: store, health: health, destination: destination)

    _ = await run(runner, .observerWake)
    let notePath = "Vital Courier/daily/2026-10-10.md"
    let before = try #require(destination.text(at: notePath))
    #expect(before.hasSuffix("- 09:00 Running, 30 min\n"))

    let rated = makeSample(
      type: .workouts, start: "2026-10-10T12:00:00Z", end: "2026-10-10T12:30:00Z", value: .category("running"),
      uuid: uuid, workout: WorkoutTotals(duration: 1800, effortScore: 7))
    await health.setSamples([rated], for: .workouts)
    _ = await run(runner, .appOpen)

    let after = try #require(destination.text(at: notePath))
    #expect(after.hasSuffix(", effort 7\n"))
  }

  @Test func aMonthWhoseLastWorkoutIsDeletedWritesAFifteenColumnHeader() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let destination = FakeDestination()
    let sample = makeSample(
      type: .workouts, start: "2026-10-10T12:00:00Z", value: .category("running"),
      workout: WorkoutTotals(duration: 1800))
    try store.applyChanges(HealthChanges(added: [sample]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-10-10"))
    // The all-dates Verify reads the fake's sample list, so it must be empty or it would reinsert the workout.
    await health.setSamples([], for: .workouts)
    await health.setEarliest(nil)
    await health.queue(HealthChanges(deletedUUIDs: [sample.uuid]), for: .workouts)

    _ = await run(makeEffortRewriteRunner(store: store, health: health, destination: destination), .appOpen)

    let text = try #require(destination.text(at: "Vital Courier/csv/workouts/2026-10.csv"))
    #expect(
      text == "uuid,start,end,value,unit,source,device,metadata,duration,activeEnergy,distance,"
        + "heartRateAverage,heartRateMaximum,effortScore,estimatedEffortScore\n")
    #expect(text.dropLast().split(separator: ",").count == 15)
  }
}
