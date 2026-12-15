import Foundation
import Testing

@testable import VitalCourierCore

@Suite struct ExportRunnerReadTests {
  let now = date("2026-09-30T15:00:00Z")

  func makeRunner(store: LocalStore, health: FakeHealthSource, destination: FakeDestination? = nil) -> ExportRunner {
    let fixedNow = now
    return ExportRunner(
      store: store, health: health, destination: { destination }, now: { fixedNow }, timeZone: { saoPaulo })
  }

  @Test func anObserverRunReadsStoresAndComputesDailyValues() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")], newAnchor: Data([7])), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    let commits = EventLog()

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) { commits.append("committed") }

    #expect(outcome.readOutcome == .read)
    // No folder in this suite, so the write step records its one error; the read side had none.
    #expect(outcome.errors == ["no folder picked"])
    #expect(commits.all == ["committed"])
    #expect(try store.anchor(for: .steps) == Data([7]))
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true)])
    #expect(try store.dailyValues(day: day("2026-09-27")) == [.steps: DailyValue(value: 8412)])
  }

  @Test func theReadCallbackFiresBeforeDailyValuesAreQueried() async throws {
    let store = try LocalStore.inMemory()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    { log.append("committed") }

    let entries = log.all
    let committed = try #require(entries.firstIndex(of: "committed"))
    let firstStatistic = try #require(entries.firstIndex { $0.hasPrefix("statistic") })
    #expect(committed < firstStatistic)
  }

  @Test func aLockedPhoneSkipsReadingButStillCallsBack() async throws {
    let store = try LocalStore.inMemory()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    await health.setReadable(false)
    let commits = EventLog()

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) { commits.append("committed") }

    #expect(outcome.readOutcome == .skippedLocked)
    #expect(commits.all == ["committed"])
    #expect(log.all.isEmpty)
  }

  @Test func aRefusedReadCountsAsLocked() async throws {
    let health = FakeHealthSource()
    await health.setRefuseReads(true)
    let outcome = await makeRunner(store: try LocalStore.inMemory(), health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}
    #expect(outcome.readOutcome == .skippedLocked)
    #expect(outcome.errors.isEmpty)
  }

  @Test func theAppIntentNeverReads() async throws {
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    let outcome = await makeRunner(store: try LocalStore.inMemory(), health: health).run(
      trigger: .appIntent, options: .forTrigger(.appIntent)
    ) {}
    #expect(outcome.readOutcome == .notRequested)
    #expect(log.all.isEmpty)
  }

  @Test func verifyRemovesRecentSamplesHealthKitDroppedAndLeavesOlderOnes() async throws {
    let store = try LocalStore.inMemory()
    let recent = makeSample(start: "2026-09-25T12:00:00Z")
    let old = makeSample(start: "2026-08-01T12:00:00Z")
    try store.applyChanges(HealthChanges(added: [recent, old]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .steps, day: day("2026-09-25"))
    try store.clearDirty(type: .steps, day: day("2026-08-01"))
    let health = FakeHealthSource()
    await health.setSamples([], for: .steps)

    _ = await makeRunner(store: store, health: health).run(trigger: .appOpen, options: .forTrigger(.appOpen)) {}

    #expect(try store.samples(type: .steps, month: "2026-09").isEmpty)
    #expect(try store.samples(type: .steps, month: "2026-08").map(\.uuid) == [old.uuid])
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-25")])
  }

  @Test func verifyAddsSamplesTheStoreIsMissing() async throws {
    let store = try LocalStore.inMemory()
    let missing = makeSample(start: "2026-09-28T12:00:00Z")
    let health = FakeHealthSource()
    await health.setSamples([missing], for: .steps)

    _ = await makeRunner(store: store, health: health).run(trigger: .appOpen, options: .forTrigger(.appOpen)) {}

    #expect(try store.samples(type: .steps, month: "2026-09").map(\.uuid) == [missing.uuid])
  }

  @Test func aFailedStatisticLeavesTheEntryStaleAndIsRecorded() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.failStatistic(for: .steps, day: day("2026-09-27"))

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try store.dirtyEntries().first?.fresh == false)
    // The statistic failure plus the write step's "no folder picked".
    #expect(outcome.errors.count == 2)
    #expect(outcome.errors.contains { $0.hasPrefix("daily values steps") })
  }

  @Test func aWristTemperatureNightCountsOnItsWakeDayOnly() async throws {
    // 23:40 on the 26th to 07:10 on the 27th, Sao Paulo time (VO2 Max, Walking Speed and Wrist Temperature Spec, Day assignment).
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .wristTemperature, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z", value: .quantity(35.42))
      ]), for: .wristTemperature)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.wristTemperature] == DailyValue(value: 35.42))
    #expect(try store.dailyValues(day: day("2026-09-26"))[.wristTemperature] == nil)
  }

  @Test func twoWristTemperatureSamplesOnOneWakeDayKeepTheLatestEnd() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .wristTemperature, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z", value: .quantity(35.42)),
        makeSample(
          type: .wristTemperature, start: "2026-09-27T16:00:00Z", end: "2026-09-27T17:30:00Z", value: .quantity(35.1)),
      ]), for: .wristTemperature)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.wristTemperature] == DailyValue(value: 35.1))
  }

  @Test func aBreathingDisturbancesNightCountsOnItsWakeDayOnly() async throws {
    // 23:40 on the 26th to 07:10 on the 27th, Sao Paulo time (Time in Daylight and Breathing Disturbances Spec, Day assignment).
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .breathingDisturbances, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z",
          value: .quantity(2.4))
      ]), for: .breathingDisturbances)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.breathingDisturbances] == DailyValue(value: 2.4))
    #expect(try store.dailyValues(day: day("2026-09-26"))[.breathingDisturbances] == nil)
  }

  @Test func twoBreathingDisturbancesSamplesOnOneWakeDayKeepTheLatestEnd() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .breathingDisturbances, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z",
          value: .quantity(2.4)),
        makeSample(
          type: .breathingDisturbances, start: "2026-09-27T05:00:00Z", end: "2026-09-27T08:00:00Z",
          value: .quantity(3.1)),
      ]), for: .breathingDisturbances)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.breathingDisturbances] == DailyValue(value: 2.4))
  }

  @Test func weightUsesTheLatestSampleOfTheDay() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(type: .weight, start: "2026-09-27T11:00:00Z", value: .quantity(72.8)),
        makeSample(type: .weight, start: "2026-09-27T21:00:00Z", value: .quantity(72.1)),
      ]), for: .weight)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.weight] == DailyValue(value: 72.1))
  }

  // The store doesn't interpret the value, so one pair serves all three (Body Fat, Lean Body Mass and BMI Spec).
  @Test(arguments: [HealthType.bodyFatPercentage, .leanBodyMass, .bodyMassIndex])
  func bodyCompositionUsesTheLatestSampleOfTheDay(type: HealthType) async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(type: type, start: "2026-09-27T08:00:00Z", end: "2026-09-27T08:30:00Z", value: .quantity(23.9)),
        makeSample(type: type, start: "2026-09-27T11:00:00Z", end: "2026-09-27T23:00:00Z", value: .quantity(23.7)),
        makeSample(type: type, start: "2026-09-27T21:00:00Z", end: "2026-09-27T21:30:00Z", value: .quantity(23.5)),
      ]), for: type)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[type] == DailyValue(value: 23.7))
  }

  @Test func deletingTheDaysOnlyBodyFatSampleClearsItsValue() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let sample = makeSample(type: .bodyFatPercentage, start: "2026-09-27T12:00:00Z", value: .quantity(0.224))
    await health.queue(HealthChanges(added: [sample]), for: .bodyFatPercentage)
    let runner = makeRunner(store: store, health: health)

    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}
    #expect(try store.dailyValues(day: day("2026-09-27"))[.bodyFatPercentage] == DailyValue(value: 0.224))

    await health.queue(HealthChanges(deletedUUIDs: [sample.uuid]), for: .bodyFatPercentage)
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}
    #expect(try store.dailyValues(day: day("2026-09-27"))[.bodyFatPercentage] == nil)
  }

  @Test func sleepUsesTheAggregatorAndTheUsersPick() async throws {
    let store = try LocalStore.inMemory()
    try store.setSleepSourcePreference("iPhone")
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .sleep, start: "2026-09-27T02:00:00Z", end: "2026-09-27T09:00:00Z",
          value: .category("asleepUnspecified"), source: "iPhone", device: "iPhone"),
        makeSample(
          type: .sleep, start: "2026-09-27T02:30:00Z", end: "2026-09-27T07:30:00Z", value: .category("asleepCore"),
          source: "Watch", device: "Apple Watch"),
      ]), for: .sleep)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    let night = try #require(try store.dailyValues(day: day("2026-09-27"))[.sleep])
    #expect(night.source == "iPhone")
    #expect(night.value == 7)
  }

  @Test func aLateSampleForAWrittenDayMarksItDirtyAgain() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 10), type: .steps, day: day("2026-09-27"))
    try store.clearDirty(type: .steps, day: day("2026-09-27"))
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T20:00:00Z")]), for: .steps)
    await health.setStatistic(20, for: .steps, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true)])
    #expect(try store.dailyValues(day: day("2026-09-27"))[.steps] == DailyValue(value: 20))
  }

  @Test func rebuildAllMarksEveryDayDirtyEvenWhenLocked() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 10), type: .steps, day: day("2026-09-27"))
    try store.clearDirty(type: .steps, day: day("2026-09-27"))
    let health = FakeHealthSource()
    await health.setReadable(false)

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: .forTrigger(.rebuildAll)
    ) {}

    #expect(outcome.readOutcome == .skippedLocked)
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test func aFreshDirtyEntryIsNotQueriedAgain() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 10), type: .steps, day: day("2026-09-27"))
    #expect(try store.dirtyEntries().first?.fresh == true)
    let health = FakeHealthSource()
    await health.setStatistic(99, for: .steps, day: day("2026-09-27"))
    let destination = FakeDestination()

    _ = await makeRunner(store: store, health: health, destination: destination).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.steps] == DailyValue(value: 10))
    #expect(destination.text(at: "Vital Courier/daily/2026-09-27.md")?.contains("vc_steps: 10") == true)
    #expect(await health.statisticCallCount == 0)
  }

  @Test func aRunCutShortDuringDailyValuesDoesNotRepeatFinishedQueries() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [
        makeSample(start: "2026-09-26T12:00:00Z"), makeSample(start: "2026-09-27T12:00:00Z"),
      ]), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setStatistic(100, for: .steps, day: day("2026-09-26"))
    await health.setStatistic(200, for: .steps, day: day("2026-09-27"))
    await health.cancelCurrentTaskOnStatisticCall(number: 2)
    let runner = makeRunner(store: store, health: health)

    // The fake cancels the calling task, so the first run gets its own.
    await Task { await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {} }.value
    let firstRunQueries = await health.statisticCallCount

    // Cancelled mid-query: the value that query returned is not saved, so that entry stays non-fresh.
    #expect(
      Set(try store.dirtyEntries()) == [
        DirtyEntry(type: .steps, day: day("2026-09-26"), fresh: true),
        DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false),
      ])
    #expect(try store.dailyValues(day: day("2026-09-27"))[.steps] == nil)

    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    #expect(firstRunQueries == 2)
    #expect(
      Set(try store.dirtyEntries()) == [
        DirtyEntry(type: .steps, day: day("2026-09-26"), fresh: true),
        DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true),
      ])
    #expect(try store.dailyValues(day: day("2026-09-27"))[.steps] == DailyValue(value: 200))
    #expect(health.log.all.filter { $0 == "statistic steps|2026-09-26" }.count == 1)
  }

  @Test func aRefusedStatisticStopsTheStepWithoutAnErrorPerEntry() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [
        makeSample(start: "2026-09-25T12:00:00Z"), makeSample(start: "2026-09-26T12:00:00Z"),
        makeSample(start: "2026-09-27T12:00:00Z"),
      ]), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setRefuseStatistics(true)
    for dayText in ["2026-09-25", "2026-09-26", "2026-09-27"] {
      await health.setStatistic(5, for: .steps, day: day(dayText))
    }
    let runner = makeRunner(store: store, health: health)

    let outcome = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    #expect(!outcome.errors.contains { $0.contains("daily values") })
    #expect(try store.dirtyEntries().count == 3)
    #expect(try store.dirtyEntries().allSatisfy { !$0.fresh })
    #expect(await health.statisticCallCount == 1)

    await health.setRefuseStatistics(false)
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    #expect(try store.dirtyEntries().allSatisfy(\.fresh))
    #expect(try store.dailyValues(day: day("2026-09-26"))[.steps] == DailyValue(value: 5))
  }

  @Test func theDailyValuesStepReturnsFalseWhenHealthKitRefusesAStatisticsQuery() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setRefuseStatistics(true)
    let runner = makeRunner(store: store, health: health)
    var errors: [String] = []

    let finished = await runner.dailyValuesStep(
      types: [.steps], readable: [.steps], zone: saoPaulo, preferredWorkoutSource: nil, errors: &errors)

    #expect(finished == false)
    #expect(errors.isEmpty)
  }

  @Test func rebuildVerifyRemovesTheEarliestLocalSampleHealthKitDeleted() async throws {
    let store = try LocalStore.inMemory()
    let gone = makeSample(start: "2026-01-05T12:00:00Z")
    let kept = makeSample(start: "2026-03-05T12:00:00Z")
    try store.applyChanges(HealthChanges(added: [gone, kept]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .steps, day: day("2026-01-05"))
    try store.clearDirty(type: .steps, day: day("2026-03-05"))
    let health = FakeHealthSource()
    await health.setSamples([kept], for: .steps)
    await health.setEarliest(kept.start)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: RunOptions(read: true, verify: .allDates, markAllDirty: false)
    ) {}

    #expect(try store.samples(type: .steps, month: "2026-01").isEmpty)
    #expect(try store.samples(type: .steps, month: "2026-03").map(\.uuid) == [kept.uuid])
    #expect(try store.dirtyEntries().map(\.day).contains(day("2026-01-05")))
  }

  @Test func rebuildVerifyClearsLocalSamplesWhenHealthKitIsEmpty() async throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-02-05T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .steps, day: day("2026-02-05"))
    let health = FakeHealthSource()

    _ = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: RunOptions(read: true, verify: .allDates, markAllDirty: false)
    ) {}

    #expect(try store.samples(type: .steps, month: "2026-02").isEmpty)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-02-05")])
  }

  // `now` is 2026-09-30 12:00 in São Paulo, so July, August and September 2026 are the three months.
  @Test func allDatesVerifyAsksHealthKitOneMonthAtATime() async throws {
    let store = try LocalStore.inMemory()
    let samples = [
      makeSample(start: "2026-07-05T12:00:00Z"), makeSample(start: "2026-08-05T12:00:00Z"),
      makeSample(start: "2026-09-05T12:00:00Z"),
    ]
    try store.applyChanges(HealthChanges(added: samples), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setSamples(samples, for: .steps)
    await health.setEarliest(samples[0].start)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: RunOptions(read: true, verify: .allDates, markAllDirty: false)
    ) {}

    let augustStart = date("2026-08-01T03:00:00Z")
    let septemberStart = date("2026-09-01T03:00:00Z")
    let intervals = await health.requestedSampleIntervals[.steps]
    #expect(
      intervals == [
        DateInterval(start: samples[0].start, end: augustStart),
        DateInterval(start: augustStart, end: septemberStart),
        DateInterval(start: septemberStart, end: now),
      ])
  }

  @Test func windowedVerifyComparesAMonthEdgeSampleOnce() async throws {
    let store = try LocalStore.inMemory()
    // 23:59 on July 31 in São Paulo, ending after midnight in August.
    let edge = makeSample(start: "2026-08-01T02:59:00Z", end: "2026-08-01T03:30:00Z")
    let health = FakeHealthSource()
    await health.setSamples([edge], for: .steps)
    await health.setEarliest(edge.start)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: RunOptions(read: true, verify: .allDates, markAllDirty: false)
    ) {}

    let stored = try store.samples(type: .steps, month: "2026-07") + store.samples(type: .steps, month: "2026-08")
    #expect(stored.map(\.uuid) == [edge.uuid])
  }

  @Test func windowedVerifyRemovesALocalSampleMissingFromTheMiddleMonth() async throws {
    let store = try LocalStore.inMemory()
    let july = makeSample(start: "2026-07-05T12:00:00Z")
    let extraInAugust = makeSample(start: "2026-08-05T12:00:00Z")
    let september = makeSample(start: "2026-09-05T12:00:00Z")
    try store.applyChanges(
      HealthChanges(added: [july, extraInAugust, september]), for: .steps, fallbackTimeZone: saoPaulo)
    for key in ["2026-07-05", "2026-08-05", "2026-09-05"] { try store.clearDirty(type: .steps, day: day(key)) }
    let health = FakeHealthSource()
    await health.setSamples([july, september], for: .steps)
    await health.setEarliest(july.start)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: RunOptions(read: true, verify: .allDates, markAllDirty: false)
    ) {}

    #expect(try store.samples(type: .steps, month: "2026-08").isEmpty)
    #expect(try store.samples(type: .steps, month: "2026-07").map(\.uuid) == [july.uuid])
    #expect(try store.samples(type: .steps, month: "2026-09").map(\.uuid) == [september.uuid])
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-08-05")])
  }

  @Test func cancellingAllDatesVerifyDuringTheSecondMonthLeavesThatMonthAndLaterOnesUntouched() async throws {
    let store = try LocalStore.inMemory()
    let july = makeSample(start: "2026-07-05T12:00:00Z")
    let extraInAugust = makeSample(start: "2026-08-05T12:00:00Z")
    let extraInSeptember = makeSample(start: "2026-09-05T12:00:00Z")
    try store.applyChanges(
      HealthChanges(added: [july, extraInAugust, extraInSeptember]), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setSamples([july], for: .steps)
    await health.setEarliest(july.start)
    await health.cancelCurrentTaskOnSamplesCall(number: 2, for: .steps)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .rebuildAll, options: RunOptions(read: true, verify: .allDates, markAllDirty: false)
    ) {}

    // The cancel lands while August is being fetched, so August's diff must not be applied either.
    #expect(try store.samples(type: .steps, month: "2026-08").map(\.uuid) == [extraInAugust.uuid])
    #expect(try store.samples(type: .steps, month: "2026-09").map(\.uuid) == [extraInSeptember.uuid])
  }

  @Test func aCancelledRunReadsNothingAndLeavesMarks() async throws {
    let store = try LocalStore.inMemory()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")], newAnchor: Data([7])), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    let runner = makeRunner(store: store, health: health)
    let gate = AsyncStream<Void>.makeStream()
    let task = Task { () -> RunOutcome in
      for await _ in gate.stream {}
      return await runner.run(trigger: .appOpen, options: .forTrigger(.appOpen)) {}
    }
    task.cancel()
    gate.continuation.finish()
    let outcome = await task.value

    #expect(outcome.errors.isEmpty)
    #expect(log.all.isEmpty)
    #expect(try store.anchor(for: .steps) == nil)
    #expect(try store.samples(type: .steps, month: "2026-09").isEmpty)
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func triggerOptionsMatchTheSpec() {
    #expect(RunOptions.forTrigger(.observerWake) == RunOptions(read: true, verify: .none, markAllDirty: false))
    #expect(
      RunOptions.forTrigger(.appOpen)
        == RunOptions(read: true, verify: .last30Days, markAllDirty: false, workoutEffortBackfill: true))
    #expect(
      RunOptions.forTrigger(.backgroundRefresh) == RunOptions(read: true, verify: .last30Days, markAllDirty: false))
    #expect(RunOptions.forTrigger(.appIntent) == RunOptions(read: false, verify: .none, markAllDirty: false))
    #expect(RunOptions.forTrigger(.rebuildAll) == RunOptions(read: true, verify: .allDates, markAllDirty: true))
    #expect(
      RunOptions.forTrigger(.appIntent).merged(with: .forTrigger(.appOpen))
        == RunOptions(read: true, verify: .last30Days, markAllDirty: false, workoutEffortBackfill: true))
  }

  @Test func mergingKeepsTheBackfillWhenEitherAsks() {
    let asking = RunOptions(read: true, verify: .none, markAllDirty: false, workoutEffortBackfill: true)
    let quiet = RunOptions(read: true, verify: .none, markAllDirty: false)
    #expect(quiet.merged(with: asking).workoutEffortBackfill)
    #expect(asking.merged(with: quiet).workoutEffortBackfill)
    #expect(!quiet.merged(with: quiet).workoutEffortBackfill)
  }

  @Test func onlyAppOpenAsksForTheBackfill() {
    for trigger in Trigger.allCases {
      #expect(RunOptions.forTrigger(trigger).workoutEffortBackfill == (trigger == .appOpen))
    }
  }

  @Test func anExerciseDayStoresTheStatisticSumInMinutes() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .exerciseMinutes, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(60))
      ]), for: .exerciseMinutes)
    await health.setStatistic(34.9, for: .exerciseMinutes, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.exerciseMinutes: DailyValue(value: 34.9)])
  }

  @Test func aDayWithoutAnExerciseStatisticHasNoValue() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .exerciseMinutes, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(60))
      ]), for: .exerciseMinutes)

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.exerciseMinutes] == nil)
  }

  @Test func aRespiratoryDayStoresTheAverageAndItsRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .respiratoryRate, start: "2026-09-27T06:00:00Z", end: "2026-09-27T06:01:00Z", value: .quantity(0.25))
      ]), for: .respiratoryRate)
    await health.setStatisticRange(
      DailyStatistic(value: 14.5, minimum: 12.1, maximum: 17), for: .respiratoryRate, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(
      try store.dailyValues(day: day("2026-09-27")) == [
        .respiratoryRate: DailyValue(value: 14.5, minimum: 12.1, maximum: 17)
      ])
  }

  @Test func aPhysicalEffortDayStoresTheAverageAndItsRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .physicalEffort, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1.2))
      ]), for: .physicalEffort)
    await health.setStatisticRange(
      DailyStatistic(value: 3.4, minimum: 1, maximum: 13.5), for: .physicalEffort, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(
      try store.dailyValues(day: day("2026-09-27")) == [
        .physicalEffort: DailyValue(value: 3.4, minimum: 1, maximum: 13.5)
      ])
  }

  @Test func aBloodGlucoseDayStoresTheAverageAndItsRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .bloodGlucose, start: "2026-09-27T06:00:00Z", end: "2026-09-27T06:01:00Z", value: .quantity(1.04))
      ]), for: .bloodGlucose)
    await health.setStatisticRange(
      DailyStatistic(value: 104, minimum: 88, maximum: 142), for: .bloodGlucose, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(
      try store.dailyValues(day: day("2026-09-27")) == [
        .bloodGlucose: DailyValue(value: 104, minimum: 88, maximum: 142)
      ])
  }

  @Test func aBloodOxygenDayStoresTheFractionAndItsRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .bloodOxygen, start: "2026-09-27T06:00:00Z", end: "2026-09-27T06:01:00Z", value: .quantity(0.96))
      ]), for: .bloodOxygen)
    await health.setStatisticRange(
      DailyStatistic(value: 0.95, minimum: 0.90, maximum: 0.97), for: .bloodOxygen, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(
      try store.dailyValues(day: day("2026-09-27")) == [
        .bloodOxygen: DailyValue(value: 0.95, minimum: 0.90, maximum: 0.97)
      ])
  }

  @Test func anActiveEnergyDayStoresTheStatisticSumInKilocalories() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .activeEnergy, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1))
      ]), for: .activeEnergy)
    await health.setStatistic(511.6, for: .activeEnergy, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.activeEnergy: DailyValue(value: 511.6)])
  }

  @Test func aDistanceDayStoresTheStatisticSumInKilometres() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .walkingRunningDistance, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1)
        )
      ]), for: .walkingRunningDistance)
    await health.setStatistic(6.4249, for: .walkingRunningDistance, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.walkingRunningDistance: DailyValue(value: 6.4249)])
  }

  @Test func aCyclingDayStoresTheStatisticSumInKilometres() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .cyclingDistance, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(17000))
      ]), for: .cyclingDistance)
    await health.setStatistic(18.296, for: .cyclingDistance, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.cyclingDistance: DailyValue(value: 18.296)])
  }

  @Test func aSwimmingDayStoresTheStatisticSumInMetres() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .swimmingDistance, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1474.6))
      ]), for: .swimmingDistance)
    await health.setStatistic(1524.6, for: .swimmingDistance, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.swimmingDistance: DailyValue(value: 1524.6)])
  }

  @Test func aHeartRateRecoveryDayStoresTheStatisticAverage() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .heartRateRecovery, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(0.5))
      ]), for: .heartRateRecovery)
    await health.setStatistic(30.6, for: .heartRateRecovery, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.heartRateRecovery: DailyValue(value: 30.6)])
  }

  @Test func deletingTheDaysOnlyRideClearsItsValue() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let sample = makeSample(
      type: .cyclingDistance, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(17000))
    await health.queue(HealthChanges(added: [sample]), for: .cyclingDistance)
    await health.setStatistic(18.296, for: .cyclingDistance, day: day("2026-09-27"))
    let runner = makeRunner(store: store, health: health)

    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}
    #expect(try store.dailyValues(day: day("2026-09-27"))[.cyclingDistance] == DailyValue(value: 18.296))

    await health.queue(HealthChanges(deletedUUIDs: [sample.uuid]), for: .cyclingDistance)
    await health.setStatistic(nil, for: .cyclingDistance, day: day("2026-09-27"))
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}
    #expect(try store.dailyValues(day: day("2026-09-27"))[.cyclingDistance] == nil)
  }

  @Test func aRestingEnergyDayStoresTheStatisticSumInKilocalories() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .restingEnergy, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1))
      ]), for: .restingEnergy)
    await health.setStatistic(1687.6, for: .restingEnergy, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.restingEnergy: DailyValue(value: 1687.6)])
  }

  @Test func aFlightsDayStoresTheStatisticSumAsACount() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .flightsClimbed, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1))
      ]), for: .flightsClimbed)
    await health.setStatistic(7.9, for: .flightsClimbed, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.flightsClimbed: DailyValue(value: 7.9)])
  }

  @Test func aStandDayStoresTheStatisticSumInMinutes() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .standMinutes, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1))
      ]), for: .standMinutes)
    await health.setStatistic(143.9, for: .standMinutes, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.standMinutes: DailyValue(value: 143.9)])
  }

  @Test func aDaylightDayStoresTheStatisticSumInMinutes() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .timeInDaylight, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:40:00Z", value: .quantity(2400))
      ]), for: .timeInDaylight)
    await health.setStatistic(37.9, for: .timeInDaylight, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.timeInDaylight: DailyValue(value: 37.9)])
  }

  @Test func aCardioFitnessDayStoresTheStatisticAverage() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .cardioFitness, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(38.7))
      ]), for: .cardioFitness)
    await health.setStatistic(38.66, for: .cardioFitness, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.cardioFitness: DailyValue(value: 38.66)])
  }

  @Test func aWalkingSpeedDayStoresTheStatisticAverageInKilometresPerHour() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .walkingSpeed, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(1.3))
      ]), for: .walkingSpeed)
    await health.setStatistic(4.64, for: .walkingSpeed, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.walkingSpeed: DailyValue(value: 4.64)])
  }

  @Test func aWalkingStepLengthDayStoresTheStatisticAverageInCentimetres() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .walkingStepLength, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(0.72))
      ]), for: .walkingStepLength)
    await health.setStatistic(72.4, for: .walkingStepLength, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.walkingStepLength: DailyValue(value: 72.4)])
  }

  @Test func aWalkingAsymmetryDayStoresTheStatisticAverageAsAFraction() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .walkingAsymmetry, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(0.02))
      ]), for: .walkingAsymmetry)
    await health.setStatistic(0.0184, for: .walkingAsymmetry, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.walkingAsymmetry: DailyValue(value: 0.0184)])
  }

  @Test func aDoubleSupportTimeDayStoresTheStatisticAverageAsAFraction() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .doubleSupportTime, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z", value: .quantity(0.28))
      ]), for: .doubleSupportTime)
    await health.setStatistic(0.2843, for: .doubleSupportTime, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.doubleSupportTime: DailyValue(value: 0.2843)])
  }

  @Test func anHRVDayStoresTheAverageAndItsRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .heartRateVariability, start: "2026-09-27T06:00:00Z", end: "2026-09-27T06:01:00Z",
          value: .quantity(0.042))
      ]), for: .heartRateVariability)
    await health.setStatisticRange(
      DailyStatistic(value: 42, minimum: 21, maximum: 68), for: .heartRateVariability, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(
      try store.dailyValues(day: day("2026-09-27")) == [
        .heartRateVariability: DailyValue(value: 42, minimum: 21, maximum: 68)
      ])
  }

  @Test func aHeartRateDayStoresTheAverageAndItsRange() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(type: .heartRate, start: "2026-09-27T06:00:00Z", end: "2026-09-27T06:01:00Z", value: .quantity(1.2))
      ]), for: .heartRate)
    await health.setStatisticRange(
      DailyStatistic(value: 72.4, minimum: 48, maximum: 151.6), for: .heartRate, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(
      try store.dailyValues(day: day("2026-09-27")) == [
        .heartRate: DailyValue(value: 72.4, minimum: 48, maximum: 151.6)
      ])
  }

  @Test func aWalkingHeartRateDayStoresTheStatisticAverage() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [
        makeSample(
          type: .walkingHeartRateAverage, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:01:00Z",
          value: .quantity(1.54))
      ]), for: .walkingHeartRateAverage)
    await health.setStatistic(92.4, for: .walkingHeartRateAverage, day: day("2026-09-27"))

    _ = await makeRunner(store: store, health: health).run(trigger: .observerWake, options: .forTrigger(.observerWake))
    {}

    #expect(try store.dailyValues(day: day("2026-09-27")) == [.walkingHeartRateAverage: DailyValue(value: 92.4)])
  }

  func makeRunnerThatHasNotAskedAboutExerciseMinutes(store: LocalStore, health: FakeHealthSource) -> ExportRunner {
    let fixedNow = now
    return ExportRunner(
      store: store,
      health: health,
      destination: { nil },
      now: { fixedNow },
      timeZone: { saoPaulo },
      readableTypes: { HealthType.baseTypes.filter { $0 != .exerciseMinutes } }
    )
  }

  @Test func aRunNeverAsksHealthKitAboutATypeItHasNotAskedFor() async throws {
    let store = try LocalStore.inMemory()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")], newAnchor: Data([7])), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    // HealthKit refuses a type the app hasn't asked about (Code 5); before this task the refusal failed the whole read.
    await health.failChanges(for: .exerciseMinutes)

    let outcome = await makeRunnerThatHasNotAskedAboutExerciseMinutes(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .read)
    #expect(outcome.errors == ["no folder picked"])
    #expect(!log.all.contains { $0.contains(HealthType.exerciseMinutes.rawValue) })
    #expect(try store.anchor(for: .steps) == Data([7]))
    #expect(try store.dailyValues(day: day("2026-09-27")) == [.steps: DailyValue(value: 8412)])
  }

  @Test func aRebuildLeavesATypeItHasNotAskedForOutOfVerify() async throws {
    let store = try LocalStore.inMemory()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    await health.setEarliest(date("2026-09-01T12:00:00Z"))

    _ = await makeRunnerThatHasNotAskedAboutExerciseMinutes(store: store, health: health).run(
      trigger: .rebuildAll, options: .forTrigger(.rebuildAll)
    ) {}

    let requested = await health.earliestRequestedTypes
    #expect(!requested.isEmpty)
    #expect(requested.allSatisfy { !$0.contains(.exerciseMinutes) })
    #expect(log.all.contains("samples \(HealthType.steps.rawValue)"))
    #expect(!log.all.contains { $0.contains(HealthType.exerciseMinutes.rawValue) })
  }

  @Test func aDirtyDayOfATypeItHasNotAskedForIsNotQueriedAndStaysDirty() async throws {
    let store = try LocalStore.inMemory()
    let log = EventLog()
    let health = FakeHealthSource(log: log)
    try store.applyChanges(
      HealthChanges(added: [makeSample(type: .exerciseMinutes, start: "2026-09-27T12:00:00Z")]), for: .exerciseMinutes,
      fallbackTimeZone: saoPaulo)
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))

    let outcome = await makeRunnerThatHasNotAskedAboutExerciseMinutes(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.errors == ["no folder picked"])
    #expect(!log.all.contains { $0.contains(HealthType.exerciseMinutes.rawValue) })
    #expect(try store.dirtyEntries().contains { $0.type == .exerciseMinutes && $0.day == day("2026-09-27") })
    #expect(try store.dailyValues(day: day("2026-09-27")) == [.steps: DailyValue(value: 8412)])
  }

  @Test func aSkippedFreshDayOfATypeItHasNotAskedForIsMarkedNotFreshAndHoldsTheNote() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let destination = FakeDestination()
    // An earlier run calculated this day's exercise minutes, so its dirty mark is fresh, but the write failed and the mark stayed.
    try store.applyChanges(
      HealthChanges(added: [makeSample(type: .exerciseMinutes, start: "2026-09-27T12:00:00Z")]), for: .exerciseMinutes,
      fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 30), type: .exerciseMinutes, day: day("2026-09-27"))
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .exerciseMinutes, day: day("2026-09-27"), fresh: true)])
    // A same-day steps update makes that day's run reach the note.
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.setStatistic(8412, for: .steps, day: day("2026-09-27"))
    let fixedNow = now
    let runner = ExportRunner(
      store: store,
      health: health,
      destination: { destination },
      now: { fixedNow },
      timeZone: { saoPaulo },
      readableTypes: { HealthType.baseTypes.filter { $0 != .exerciseMinutes } }
    )

    let outcome = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    // writeStep holds a day with any not-fresh entry as pending: no note, no cleared marks.
    #expect(outcome.daysWritten == 0)
    #expect(outcome.daysPending == 1)
    #expect(destination.text(at: "Vital Courier/daily/2026-09-27.md") == nil)
    #expect(
      Set(try store.dirtyEntries()) == [
        DirtyEntry(type: .exerciseMinutes, day: day("2026-09-27"), fresh: false),
        DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true),
      ])
    // The old stored value is left alone for the run that can read the type again.
    #expect(try store.dailyValues(day: day("2026-09-27"))[.exerciseMinutes] == DailyValue(value: 30))
  }

  // MARK: Changed types on the run record

  func lastRecord(_ store: LocalStore) throws -> RunRecord { try #require(store.recentRuns(limit: 1).first) }

  @Test func aTypeWithAddedSamplesIsListed() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.queue(HealthChanges(added: [makeSample(type: .weight, start: "2026-09-27T12:00:00Z")]), for: .weight)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try lastRecord(store).changedTypes == [.steps, .weight])
  }

  @Test func aTypeWithNoChangesIsNotListed() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(), for: .steps)
    await health.queue(HealthChanges(added: [makeSample(type: .weight, start: "2026-09-27T12:00:00Z")]), for: .weight)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try lastRecord(store).changedTypes == [.weight])
  }

  @Test func aDeletionOnlyBatchIsListed() async throws {
    let store = try LocalStore.inMemory()
    let stored = makeSample(type: .weight, start: "2026-09-27T12:00:00Z")
    try store.applyChanges(HealthChanges(added: [stored]), for: .weight, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.queue(HealthChanges(deletedUUIDs: [stored.uuid]), for: .weight)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try lastRecord(store).changedTypes == [.weight])
  }

  @Test func aVerifyChangeIsListed() async throws {
    let store = try LocalStore.inMemory()
    let dropped = makeSample(start: "2026-09-25T12:00:00Z")
    try store.applyChanges(HealthChanges(added: [dropped]), for: .steps, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setSamples([], for: .steps)

    _ = await makeRunner(store: store, health: health).run(trigger: .appOpen, options: .forTrigger(.appOpen)) {}

    #expect(try lastRecord(store).changedTypes == [.steps])
  }

  @Test func aReadWithNothingNewStoresAnEmptyList() async throws {
    let store = try LocalStore.inMemory()

    _ = await makeRunner(store: store, health: FakeHealthSource()).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try lastRecord(store).changedTypes == [])
  }

  @Test func aLockedPhoneStoresNoList() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.setReadable(false)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try lastRecord(store).changedTypes == nil)
  }

  @Test func theAppIntentStoresNoList() async throws {
    let store = try LocalStore.inMemory()

    _ = await makeRunner(store: store, health: FakeHealthSource()).run(
      trigger: .appIntent, options: .forTrigger(.appIntent)
    ) {}

    #expect(try lastRecord(store).changedTypes == nil)
  }

  @Test func aRunCutShortKeepsWhatItCommitted() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.queue(HealthChanges(added: [makeSample(type: .weight, start: "2026-09-27T12:00:00Z")]), for: .weight)
    await health.cancelCurrentTaskOnNextChanges()
    let runner = makeRunner(store: store, health: health)

    _ = await Task { await runner.run(trigger: .backgroundRefresh, options: .forTrigger(.backgroundRefresh)) {} }.value

    #expect(try lastRecord(store).changedTypes == [.steps])
  }

  @Test func aCancelledRunWithNothingCommittedStoresNoList() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    let runner = makeRunner(store: store, health: health)
    let gate = AsyncStream<Void>.makeStream()
    let task = Task { () -> RunOutcome in
      for await _ in gate.stream {}
      return await runner.run(trigger: .appOpen, options: .forTrigger(.appOpen)) {}
    }
    task.cancel()
    gate.continuation.finish()
    _ = await task.value

    #expect(try lastRecord(store).changedTypes == nil)
  }

  @Test func aRefusedReadWithNothingCommittedStoresAnEmptyList() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.refuseChanges(for: .steps)

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .skippedLocked)
    #expect(try lastRecord(store).changedTypes == [])
  }

  @Test func aFailedReadWithNothingCommittedStoresAnEmptyList() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.failChanges(for: .steps)

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .failed)
    #expect(try lastRecord(store).changedTypes == [])
  }

  @Test func anUncommittedBatchIsNotListed() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")], newAnchor: nil, hasMore: true), for: .steps)

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .failed)
    #expect(try lastRecord(store).changedTypes == [])
  }

  @Test func rebuildAllListsOnlyTypesWithChanges() async throws {
    let store = try LocalStore.inMemory()
    let steps = makeSample(start: "2026-09-27T12:00:00Z")
    let weight = makeSample(type: .weight, start: "2026-09-27T12:00:00Z")
    try store.applyChanges(HealthChanges(added: [steps]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.applyChanges(HealthChanges(added: [weight]), for: .weight, fallbackTimeZone: saoPaulo)
    let health = FakeHealthSource()
    await health.setSamples([steps], for: .steps)
    await health.setSamples([weight], for: .weight)
    let runner = makeRunner(store: store, health: health)

    _ = await runner.run(trigger: .rebuildAll, options: .forTrigger(.rebuildAll)) {}
    #expect(try lastRecord(store).changedTypes == [])

    await health.queue(HealthChanges(added: [makeSample(type: .weight, start: "2026-09-28T12:00:00Z")]), for: .weight)
    _ = await runner.run(trigger: .rebuildAll, options: .forTrigger(.rebuildAll)) {}
    #expect(try lastRecord(store).changedTypes == [.weight])
  }

  @Test func aReadRefusedMidwayKeepsWhatItCommitted() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.refuseChanges(for: .weight)

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .skippedLocked)
    #expect(try lastRecord(store).changedTypes == [.steps])
  }

  @Test func aFailedReadKeepsEarlierTypes() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    await health.queue(HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps)
    await health.failChanges(for: .weight)

    let outcome = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .failed)
    #expect(try lastRecord(store).changedTypes == [.steps])
  }

  private func dayWorkout(_ source: String, _ start: String, _ end: String, device: String) -> HealthSample {
    makeSample(
      type: .workouts, start: start, end: end, value: .category("running"), source: source, device: device,
      workout: WorkoutTotals(duration: 1800))
  }

  @Test func theWorkoutDailyValueIsTheKeptCount() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let watch = dayWorkout("Watch", "2026-09-27T12:00:00Z", "2026-09-27T12:45:00Z", device: "Apple Watch")
    let strava = dayWorkout("Strava", "2026-09-27T12:02:00Z", "2026-09-27T12:48:00Z", device: "iPhone")
    let evening = dayWorkout("Watch", "2026-09-27T22:00:00Z", "2026-09-27T22:30:00Z", device: "Apple Watch")
    await health.queue(HealthChanges(added: [watch, strava, evening]), for: .workouts)

    _ = await makeRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.workouts] == DailyValue(value: 2))
  }

  @Test func aDayWithoutWorkoutsHasNoWorkoutValue() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let only = dayWorkout("Watch", "2026-09-27T12:00:00Z", "2026-09-27T12:45:00Z", device: "Apple Watch")
    await health.queue(HealthChanges(added: [only]), for: .workouts)
    let runner = makeRunner(store: store, health: health)
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}
    #expect(try store.dailyValues(day: day("2026-09-27"))[.workouts] == DailyValue(value: 1))

    await health.queue(HealthChanges(deletedUUIDs: [only.uuid]), for: .workouts)
    _ = await runner.run(trigger: .observerWake, options: .forTrigger(.observerWake)) {}

    #expect(try store.dailyValues(day: day("2026-09-27"))[.workouts] == nil)
  }

  func makeWorkoutRunner(store: LocalStore, health: FakeHealthSource, runAt: Date? = nil) -> ExportRunner {
    let fixedNow = runAt ?? now
    return ExportRunner(
      store: store, health: health, destination: { nil }, now: { fixedNow }, timeZone: { saoPaulo },
      enabledTypes: { [.workouts] })
  }

  private func workout(
    uuid: UUID, start: String, zone: String? = nil, activeEnergy: Double? = nil, distance: Double? = nil
  ) -> HealthSample {
    makeSample(
      type: .workouts, start: start, end: nil, value: .category("running"), zone: zone, uuid: uuid,
      workout: WorkoutTotals(duration: 1800, activeEnergy: activeEnergy, distance: distance))
  }

  @Test func aFailedWorkoutReadCommitsNothing() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let kept = workout(uuid: UUID(), start: "2026-09-27T10:00:00Z")
    let incoming = workout(uuid: UUID(), start: "2026-09-28T10:00:00Z")
    try store.applyChanges(
      HealthChanges(added: [kept], newAnchor: Data([1])), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-09-27"))
    #expect(try store.dirtyEntries().isEmpty)
    await health.queue(
      HealthChanges(added: [incoming], deletedUUIDs: [kept.uuid], newAnchor: Data([2])), for: .workouts)
    await health.failChanges(for: .workouts)

    let outcome = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .observerWake, options: .forTrigger(.observerWake)
    ) {}

    #expect(outcome.readOutcome == .failed)
    #expect(try store.samples(type: .workouts, month: "2026-09").map(\.uuid) == [kept.uuid])
    #expect(try store.anchor(for: .workouts) == Data([1]))
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func verifyReplacesAWorkoutWhoseDistanceAloneChanged() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    let first = workout(uuid: uuid, start: "2026-09-27T10:00:00Z", activeEnergy: 900_000)
    try store.applyChanges(HealthChanges(added: [first]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-09-27"))
    await health.setSamples(
      [workout(uuid: uuid, start: "2026-09-27T10:00:00Z", activeEnergy: 900_000, distance: 2000)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.distance == 2000)
    let entries = try store.dirtyEntries()
    #expect(entries.map(\.type) == [.workouts])
    #expect(entries.map(\.day) == [day("2026-09-27")])
  }

  @Test func verifyReplacesChangedWorkoutTotals() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    let first = workout(uuid: uuid, start: "2026-09-27T10:00:00Z")
    try store.applyChanges(HealthChanges(added: [first]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-09-27"))
    await health.setSamples([workout(uuid: uuid, start: "2026-09-27T10:00:00Z", activeEnergy: 900_000)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.activeEnergy == 900_000)
    let entries = try store.dirtyEntries()
    #expect(entries.map(\.type) == [.workouts])
    #expect(entries.map(\.day) == [day("2026-09-27")])
  }

  private func storedEffortWorkout(
    store: LocalStore, uuid: UUID, effortScore: Double? = 7, estimatedEffortScore: Double? = nil
  ) throws -> HealthSample {
    let stored = workoutWithEffort(
      uuid: uuid, effortScore: effortScore, estimatedEffortScore: estimatedEffortScore)
    try store.applyChanges(HealthChanges(added: [stored]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-09-27"))
    #expect(try store.dirtyEntries().isEmpty)
    return stored
  }

  private func workoutWithEffort(
    uuid: UUID, effortScore: Double?, estimatedEffortScore: Double? = nil, effortsRead: Bool = true
  ) -> HealthSample {
    makeSample(
      type: .workouts, start: "2026-09-27T10:00:00Z", end: nil, value: .category("running"), uuid: uuid,
      workout: WorkoutTotals(
        duration: 1800, effortScore: effortScore, estimatedEffortScore: estimatedEffortScore,
        effortsRead: effortsRead))
  }

  @Test func verifyReplacesAChangedEffortScore() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    _ = try storedEffortWorkout(store: store, uuid: uuid)
    await health.setSamples([workoutWithEffort(uuid: uuid, effortScore: 8)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.effortScore == 8)
    let entries = try store.dirtyEntries()
    #expect(entries.map(\.type) == [.workouts])
    #expect(entries.map(\.day) == [day("2026-09-27")])
  }

  @Test func verifyLeavesUnchangedEffortsAlone() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    _ = try storedEffortWorkout(store: store, uuid: uuid)
    await health.setSamples([workoutWithEffort(uuid: uuid, effortScore: 7)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func verifyStoresADeletedRatingAsNull() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    _ = try storedEffortWorkout(store: store, uuid: uuid)
    await health.setSamples([workoutWithEffort(uuid: uuid, effortScore: nil)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.effortScore == nil)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-27")])
  }

  @Test func verifyReplacesAChangedEstimateAlone() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    _ = try storedEffortWorkout(store: store, uuid: uuid, effortScore: nil, estimatedEffortScore: 5)
    await health.setSamples(
      [workoutWithEffort(uuid: uuid, effortScore: nil, estimatedEffortScore: 6)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.estimatedEffortScore == 6)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-27")])
  }

  @Test func verifyKeepsAStoredEstimateWhenEffortsWereNotRead() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    _ = try storedEffortWorkout(store: store, uuid: uuid, effortScore: nil, estimatedEffortScore: 5)
    await health.setSamples(
      [workoutWithEffort(uuid: uuid, effortScore: nil, estimatedEffortScore: nil, effortsRead: false)],
      for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.dirtyEntries().isEmpty)
    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.estimatedEffortScore == 5)
  }

  @Test func verifyIgnoresEffortsThatWereNotRead() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    _ = try storedEffortWorkout(store: store, uuid: uuid)
    await health.setSamples([workoutWithEffort(uuid: uuid, effortScore: nil, effortsRead: false)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.dirtyEntries().isEmpty)
    #expect(try store.samples(type: .workouts, month: "2026-09").first?.workout?.effortScore == 7)
  }

  @Test func verifyLeavesUnchangedWorkoutTotalsAlone() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    let same = workout(uuid: uuid, start: "2026-09-27T10:00:00Z", activeEnergy: 900_000)
    try store.applyChanges(HealthChanges(added: [same]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-09-27"))
    await health.setSamples([same], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func verifyFindsAWorkoutWhoseStoredDayDiffersFromTheRunZone() async throws {
    let store = try LocalStore.inMemory()
    let health = FakeHealthSource()
    let uuid = UUID()
    // 01:00 on 2026-10-01 in Tokyo, still 13:00 on 2026-09-30 in Sao Paulo. The run is at 22:00 on the 30th in Sao Paulo,
    // so the stored day (October 1) is outside the Sao Paulo date range while the start time is inside the window.
    let stored = workout(uuid: uuid, start: "2026-09-30T16:00:00Z", zone: "Asia/Tokyo")
    try store.applyChanges(HealthChanges(added: [stored]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-10-01"))
    await health.setSamples(
      [workout(uuid: uuid, start: "2026-09-30T16:00:00Z", zone: "Asia/Tokyo", activeEnergy: 700_000)], for: .workouts)

    _ = await makeWorkoutRunner(store: store, health: health, runAt: date("2026-10-01T01:00:00Z")).run(
      trigger: .appOpen, options: .forTrigger(.appOpen)
    ) {}

    #expect(try store.samples(type: .workouts, month: "2026-10").first?.workout?.activeEnergy == 700_000)
    let entries = try store.dirtyEntries()
    #expect(entries.map(\.day) == [day("2026-10-01")])
  }
}
