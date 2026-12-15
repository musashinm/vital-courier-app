import Foundation
import GRDB
import Testing

@testable import VitalCourierCore

@Suite struct LocalStoreSampleTests {
  @Test func insertsSamplesMarksTheirDayDirtyAndSavesTheAnchor() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-27T12:00:00Z")
    try store.applyChanges(
      HealthChanges(added: [sample], newAnchor: Data([1, 2])), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .steps, month: "2026-09").map(\.uuid) == [sample.uuid])
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
    #expect(try store.anchor(for: .steps) == Data([1, 2]))
    #expect(try store.anchor(for: .weight) == nil)
  }

  @Test func theSameUUIDTwiceKeepsOneRowAndItsFirstDay() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-27T01:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: saoPaulo)
    // Same sample again after a trip: the phone is now in Lisbon, where it would land on the 27th.
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: lisbon)

    let stored = try store.samples(type: .steps, month: "2026-09")
    #expect(stored.count == 1)
    #expect(stored.first?.timeZoneIdentifier == "America/Sao_Paulo")
    // The row keeps its Sao Paulo day (the 26th); the statistics query now runs in Lisbon, where the sample falls on the 27th, so that day is dirty too.
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-26"), day("2026-09-27")])
  }

  @Test func aWristTemperatureSampleMarksItsStartDayAndItsWakeDay() throws {
    let store = try LocalStore.inMemory()
    // 23:40 on the 26th to 07:10 on the 27th, Sao Paulo time.
    let sample = makeSample(
      type: .wristTemperature, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z", value: .quantity(35.42))
    try store.applyChanges(HealthChanges(added: [sample]), for: .wristTemperature, fallbackTimeZone: saoPaulo)

    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-26"), day("2026-09-27")])
  }

  @Test func aBreathingDisturbancesSampleMarksItsStartDayAndItsWakeDay() throws {
    let store = try LocalStore.inMemory()
    // 23:40 on the 26th to 07:10 on the 27th, Sao Paulo time.
    let sample = makeSample(
      type: .breathingDisturbances, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z", value: .quantity(2.4))
    try store.applyChanges(HealthChanges(added: [sample]), for: .breathingDisturbances, fallbackTimeZone: saoPaulo)

    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-26"), day("2026-09-27")])
  }

  @Test func aCardioFitnessSampleMarksItsDay() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .cardioFitness, start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:30:00Z", value: .quantity(38.7))
    try store.applyChanges(HealthChanges(added: [sample]), for: .cardioFitness, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .cardioFitness) == [day("2026-09-27")])
  }

  @Test func addingAWalkingSpeedSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .walkingSpeed, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(1.3))
    try store.applyChanges(HealthChanges(added: [sample]), for: .walkingSpeed, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .walkingSpeed) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingAStepLengthSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .walkingStepLength, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(0.72))
    try store.applyChanges(HealthChanges(added: [sample]), for: .walkingStepLength, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .walkingStepLength) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func deletionRemovesTheRowAndMarksItsDayDirty() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-27T12:00:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.applyChanges(HealthChanges(deletedUUIDs: [sample.uuid, UUID()]), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .steps, month: "2026-09").isEmpty)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-27")])
  }

  @Test func aSleepSampleMarksItsStartDayAndItsWakeDay() throws {
    let store = try LocalStore.inMemory()
    // 23:00 on the 26th to 07:00 on the 27th, Sao Paulo time.
    let sample = makeSample(
      type: .sleep, start: "2026-09-27T02:00:00Z", end: "2026-09-27T10:00:00Z", value: .category("asleepCore"))
    try store.applyChanges(HealthChanges(added: [sample]), for: .sleep, fallbackTimeZone: saoPaulo)

    #expect(try store.dirtyEntries().map(\.day) == [day("2026-09-26"), day("2026-09-27")])
  }

  @Test func readsSamplesByDayRangeAndUUIDsByStartInterval() throws {
    let store = try LocalStore.inMemory()
    let first = makeSample(start: "2026-09-26T15:00:00Z")
    let second = makeSample(start: "2026-09-27T15:00:00Z")
    let third = makeSample(start: "2026-09-28T15:00:00Z")
    try store.applyChanges(HealthChanges(added: [first, second, third]), for: .steps, fallbackTimeZone: saoPaulo)

    let range = try store.samples(type: .steps, fromDay: day("2026-09-26"), toDay: day("2026-09-27"))
    #expect(range.map(\.uuid) == [first.uuid, second.uuid])

    let interval = DateInterval(start: date("2026-09-27T00:00:00Z"), end: date("2026-09-29T00:00:00Z"))
    #expect(try store.sampleUUIDs(type: .steps, startingIn: interval) == [second.uuid, third.uuid])
  }

  @Test func roundTripsEveryField() throws {
    let store = try LocalStore.inMemory()
    var sample = makeSample(
      type: .sleep, start: "2026-09-27T02:00:00Z", end: "2026-09-27T03:00:00Z", value: .category("asleepREM"),
      source: "Watch", device: "Apple Watch", zone: "Europe/Lisbon")
    sample.metadata = ["HKTimeZone": "Europe/Lisbon"]
    try store.applyChanges(HealthChanges(added: [sample]), for: .sleep, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .sleep, month: "2026-09") == [sample])
  }

  @Test func openOnDiskCreatesTheDatabaseAndExcludesItFromBackup() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    _ = try LocalStore.open(directory: directory)

    #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("local-store.sqlite").path))
    let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)
  }

  // MARK: Samples that cross midnight

  func dirtyDays(_ store: LocalStore, type: HealthType) throws -> [DayKey] {
    try store.dirtyEntries().filter { $0.type == type }.map(\.day)
  }

  @Test func aSampleInsideOneDayOverlapsOnlyThatDay() {
    let days = LocalStore.overlappedDays(
      start: date("2026-09-27T15:00:00Z"), end: date("2026-09-27T16:00:00Z"), zone: saoPaulo)
    #expect(days == [day("2026-09-27")])
  }

  @Test func aSampleAcrossMidnightOverlapsBothDays() {
    // 23:30 on the 27th to 00:30 on the 28th, Sao Paulo time.
    let days = LocalStore.overlappedDays(
      start: date("2026-09-28T02:30:00Z"), end: date("2026-09-28T03:30:00Z"), zone: saoPaulo)
    #expect(days == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func aSampleEndingExactlyAtMidnightOverlapsOnlyItsStartDay() {
    let days = LocalStore.overlappedDays(
      start: date("2026-09-28T02:00:00Z"), end: date("2026-09-28T03:00:00Z"), zone: saoPaulo)
    #expect(days == [day("2026-09-27")])
  }

  @Test func aZeroLengthOrBackwardsSampleOverlapsItsStartDay() {
    let instant = date("2026-09-28T02:59:59Z")
    #expect(LocalStore.overlappedDays(start: instant, end: instant, zone: saoPaulo) == [day("2026-09-27")])
    #expect(
      LocalStore.overlappedDays(start: instant, end: date("2026-09-20T00:00:00Z"), zone: saoPaulo) == [
        day("2026-09-27")
      ])
  }

  @Test func aThreeDaySampleOverlapsEveryDayItTouches() {
    let days = LocalStore.overlappedDays(
      start: date("2026-09-27T15:00:00Z"), end: date("2026-09-29T15:00:00Z"), zone: saoPaulo)
    #expect(days == [day("2026-09-27"), day("2026-09-28"), day("2026-09-29")])
  }

  @Test func calendarDaySteppingSurvivesTheSpringForwardDay() {
    let newYork = TimeZone(identifier: "America/New_York")!
    // 23:00 EST on March 7 to 01:00 EDT on March 9: three local days, the middle one only 23 hours long.
    let across = LocalStore.overlappedDays(
      start: date("2026-03-08T04:00:00Z"), end: date("2026-03-09T05:00:00Z"), zone: newYork)
    #expect(across == [day("2026-03-07"), day("2026-03-08"), day("2026-03-09")])
    // 00:30 EST on March 8 to 00:00 EDT on March 9: the end is the next midnight, so only March 8.
    let shortDay = LocalStore.overlappedDays(
      start: date("2026-03-08T05:30:00Z"), end: date("2026-03-09T04:00:00Z"), zone: newYork)
    #expect(shortDay == [day("2026-03-08")])
  }

  @Test func addingAStepsSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .steps) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func deletingAStepsSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.applyChanges(HealthChanges(deletedUUIDs: [sample.uuid]), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .steps) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func aRestingHeartRateSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .restingHeartRate, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .restingHeartRate, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .restingHeartRate) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func aWalkingHeartRateSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .walkingHeartRateAverage, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .walkingHeartRateAverage, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .walkingHeartRateAverage) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func aHeartRateSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .heartRate, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .heartRate, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .heartRate) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func aReplacedWalkingHeartRateEstimateDirtiesItsDayAndKeepsOnlyTheNewSample() throws {
    let store = try LocalStore.inMemory()
    let original = makeSample(
      type: .walkingHeartRateAverage, start: "2026-09-27T15:00:00Z", end: "2026-09-27T15:01:00Z", value: .quantity(1.5))
    try store.applyChanges(HealthChanges(added: [original]), for: .walkingHeartRateAverage, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    let replacement = makeSample(
      type: .walkingHeartRateAverage, start: "2026-09-27T16:00:00Z", end: "2026-09-27T16:01:00Z", value: .quantity(1.54)
    )
    try store.applyChanges(
      HealthChanges(added: [replacement], deletedUUIDs: [original.uuid]), for: .walkingHeartRateAverage,
      fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .walkingHeartRateAverage) == [day("2026-09-27")])
    #expect(
      try store.samples(type: .walkingHeartRateAverage, fromDay: day("2026-09-27"), toDay: day("2026-09-27")).map(
        \.uuid) == [replacement.uuid])
  }

  @Test func aWeightSampleAcrossMidnightDirtiesOnlyItsStartDay() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .weight, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .weight, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .weight) == [day("2026-09-27")])
  }

  @Test func aBodyFatSampleAcrossMidnightDirtiesOnlyItsStartDay() throws {
    // Weight's start-day rule: no wake day, no overlap spreading (Body Fat, Lean Body Mass and BMI Spec).
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .bodyFatPercentage, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(0.224))
    try store.applyChanges(HealthChanges(added: [sample]), for: .bodyFatPercentage, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .bodyFatPercentage) == [day("2026-09-27")])
  }

  @Test func aStoredZoneDifferentFromTheQueryZoneDirtiesTheQueryZoneDays() throws {
    let store = try LocalStore.inMemory()
    // 03:30 to 04:30 in Lisbon is 23:30 on the 27th to 00:30 on the 28th in Sao Paulo, where the statistics are queried.
    let sample = makeSample(start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "Europe/Lisbon")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .steps) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllDirtiesTheSecondDayOfAStoredCrossingSample() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "UTC")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: saoPaulo)

    // Stored zone UTC keeps the sample on the 28th only; Sao Paulo, the statistics zone, adds the 27th.
    #expect(try dirtyDays(store, type: .steps) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllDirtiesTheSecondDayInTheStoredZone() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "America/Sao_Paulo")
    try store.applyChanges(HealthChanges(added: [sample]), for: .steps, fallbackTimeZone: lisbon)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: lisbon)

    // Stored zone Sao Paulo splits the sample across the 27th and 28th; Lisbon alone would keep it on the 28th.
    #expect(try dirtyDays(store, type: .steps) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllMarksTheSameDaysForAHeartRateSampleWhoseStartDayDiffersBetweenZones() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .heartRate, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "UTC")
    try store.applyChanges(HealthChanges(added: [sample]), for: .heartRate, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: saoPaulo)

    #expect(try dirtyDays(store, type: .heartRate) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllMarksEveryDayOfALargeHeartRateHistory() throws {
    let store = try LocalStore.inMemory()
    let sampleCount = 50_000
    let batchSize = 2_000
    let firstStart = date("2026-01-01T03:00:00Z")
    for batchStart in stride(from: 0, to: sampleCount, by: batchSize) {
      let samples = (batchStart..<batchStart + batchSize).map { minute in
        let start = firstStart.addingTimeInterval(Double(minute) * 60)
        return HealthSample(
          uuid: UUID(), type: .heartRate, start: start, end: start.addingTimeInterval(1),
          value: .quantity(60), source: "Watch", device: "Apple Watch", metadata: [:],
          timeZoneIdentifier: "America/Sao_Paulo"
        )
      }
      try store.applyChanges(HealthChanges(added: samples), for: .heartRate, fallbackTimeZone: saoPaulo)
    }
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: saoPaulo, types: [.heartRate])

    let lastStart = firstStart.addingTimeInterval(Double(sampleCount - 1) * 60)
    let lastDay = DayKey(date: lastStart, timeZone: saoPaulo)
    var expectedDays: [DayKey] = []
    var current = day("2026-01-01")
    while current <= lastDay {
      expectedDays.append(current)
      current = current.adding(days: 1)
    }
    #expect(try dirtyDays(store, type: .heartRate) == expectedDays)
  }

  @Test func addingAnActiveEnergySampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .activeEnergy, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .activeEnergy, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .activeEnergy) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingADistanceSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .walkingRunningDistance, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .walkingRunningDistance, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .walkingRunningDistance) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingACyclingSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .cyclingDistance, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .cyclingDistance, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .cyclingDistance) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingAPhysicalEffortSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .physicalEffort, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .physicalEffort, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .physicalEffort) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingARestingEnergySampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .restingEnergy, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .restingEnergy, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .restingEnergy) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingAFlightsSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .flightsClimbed, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .flightsClimbed, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .flightsClimbed) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingAStandSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .standMinutes, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .standMinutes, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .standMinutes) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingADaylightSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .timeInDaylight, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .timeInDaylight, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .timeInDaylight) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func deletingADaylightSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .timeInDaylight, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .timeInDaylight, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.applyChanges(
      HealthChanges(deletedUUIDs: [sample.uuid]), for: .timeInDaylight, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .timeInDaylight) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingAnExerciseSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .exerciseMinutes, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .exerciseMinutes, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .exerciseMinutes) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func deletingAnExerciseSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(type: .exerciseMinutes, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z")
    try store.applyChanges(HealthChanges(added: [sample]), for: .exerciseMinutes, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.applyChanges(
      HealthChanges(deletedUUIDs: [sample.uuid]), for: .exerciseMinutes, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .exerciseMinutes) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func anExerciseSampleInAnotherStoredZoneDirtiesTheQueryZoneDays() throws {
    let store = try LocalStore.inMemory()
    // 03:30 to 04:30 in Lisbon is 23:30 on the 27th to 00:30 on the 28th in Sao Paulo, where the statistics are queried.
    let sample = makeSample(
      type: .exerciseMinutes, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "Europe/Lisbon")
    try store.applyChanges(HealthChanges(added: [sample]), for: .exerciseMinutes, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .exerciseMinutes) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllDirtiesBothDaysOfAStoredCrossingExerciseSample() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .exerciseMinutes, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "UTC")
    try store.applyChanges(HealthChanges(added: [sample]), for: .exerciseMinutes, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: saoPaulo)

    // Stored zone UTC keeps the sample on the 28th only; Sao Paulo, the statistics zone, adds the 27th.
    #expect(try dirtyDays(store, type: .exerciseMinutes) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllLimitedToOtherTypesLeavesExerciseClean() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .exerciseMinutes, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", zone: "UTC")
    try store.applyChanges(HealthChanges(added: [sample]), for: .exerciseMinutes, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: saoPaulo, types: [.steps])

    #expect(try dirtyDays(store, type: .exerciseMinutes).isEmpty)
  }

  @Test func addingARespiratorySampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .respiratoryRate, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(0.25))
    try store.applyChanges(HealthChanges(added: [sample]), for: .respiratoryRate, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .respiratoryRate) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingAGlucoseSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .bloodGlucose, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(1.04))
    try store.applyChanges(HealthChanges(added: [sample]), for: .bloodGlucose, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .bloodGlucose) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func addingABloodOxygenSampleAcrossMidnightDirtiesBothDays() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .bloodOxygen, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(0.96))
    try store.applyChanges(HealthChanges(added: [sample]), for: .bloodOxygen, fallbackTimeZone: saoPaulo)

    #expect(try dirtyDays(store, type: .bloodOxygen) == [day("2026-09-27"), day("2026-09-28")])
  }

  @Test func rebuildAllDirtiesBothDaysOfAStoredCrossingRespiratorySample() throws {
    let store = try LocalStore.inMemory()
    let sample = makeSample(
      type: .respiratoryRate, start: "2026-09-28T02:30:00Z", end: "2026-09-28T03:30:00Z", value: .quantity(0.25),
      zone: "UTC")
    try store.applyChanges(HealthChanges(added: [sample]), for: .respiratoryRate, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }

    try store.markAllDirty(statisticsZone: saoPaulo)

    // Stored zone UTC keeps the sample on the 28th only; Sao Paulo, the statistics zone, adds the 27th.
    #expect(try dirtyDays(store, type: .respiratoryRate) == [day("2026-09-27"), day("2026-09-28")])
  }

  private func makeWorkout(
    start: String = "2026-12-05T10:00:00Z", end: String = "2026-12-05T10:45:00Z", zone: String? = nil,
    uuid: UUID = UUID(), activeEnergy: Double? = 2_142_208
  ) -> HealthSample {
    makeSample(
      type: .workouts, start: start, end: end, value: .category("running"), zone: zone, uuid: uuid,
      workout: WorkoutTotals(
        duration: 2722.5, activeEnergy: activeEnergy, distance: 8210.4, heartRateAverage: 2.5333,
        heartRateMaximum: 2.85))
  }

  private func rowCounts(_ store: LocalStore) throws -> (sample: Int, workout: Int) {
    try store.dbQueue.read { db in
      (
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sample") ?? -1,
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout") ?? -1
      )
    }
  }

  @Test func aWorkoutSampleStoresItsTotals() throws {
    let store = try LocalStore.inMemory()
    let workout = makeWorkout()
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .workouts, month: "2026-12").map(\.workout) == [workout.workout])
    #expect(try store.workouts(day: day("2026-12-05")).map(\.uuid) == [workout.uuid])
    #expect(try store.workouts(day: day("2026-12-05")).first?.workout == workout.workout)
  }

  @Test func reAddingAWorkoutReplacesItsTotals() throws {
    let store = try LocalStore.inMemory()
    let uuid = UUID()
    try store.applyChanges(
      HealthChanges(added: [makeWorkout(uuid: uuid)]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.applyChanges(
      HealthChanges(added: [makeWorkout(uuid: uuid, activeEnergy: 5)]), for: .workouts, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .workouts, month: "2026-12").first?.workout?.activeEnergy == 5)
    let counts = try rowCounts(store)
    #expect(counts.sample == 1)
    #expect(counts.workout == 1)
  }

  @Test func deletingAWorkoutRemovesBothRows() throws {
    let store = try LocalStore.inMemory()
    let workout = makeWorkout()
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .workouts, day: day("2026-12-05"))

    try store.applyChanges(HealthChanges(deletedUUIDs: [workout.uuid]), for: .workouts, fallbackTimeZone: saoPaulo)

    let counts = try rowCounts(store)
    #expect(counts.sample == 0)
    #expect(counts.workout == 0)
    #expect(try store.dirtyEntries().map(\.day) == [day("2026-12-05")])
  }

  private func makeEffortWorkout(uuid: UUID = UUID(), totals: WorkoutTotals) -> HealthSample {
    makeSample(
      type: .workouts, start: "2026-12-05T10:00:00Z", end: "2026-12-05T10:45:00Z", value: .category("running"),
      uuid: uuid, workout: totals)
  }

  @Test func effortsRoundTripThroughTheStore() throws {
    let store = try LocalStore.inMemory()
    let totals = WorkoutTotals(duration: 1800, effortScore: 7, estimatedEffortScore: 6.4)
    let workout = makeEffortWorkout(totals: totals)
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .workouts, month: "2026-12").map(\.workout) == [totals])
    #expect(try store.workouts(day: day("2026-12-05")).map(\.workout) == [totals])
    let window = DateInterval(start: date("2026-12-01T00:00:00Z"), end: date("2026-12-31T00:00:00Z"))
    #expect(try store.workoutTotals(startingIn: window)[workout.uuid]?.totals == totals)
  }

  @Test func reAddingAWorkoutReplacesItsEfforts() throws {
    let store = try LocalStore.inMemory()
    let uuid = UUID()
    for score in [7.0, 8.0] {
      try store.applyChanges(
        HealthChanges(added: [makeEffortWorkout(uuid: uuid, totals: WorkoutTotals(duration: 1800, effortScore: score))]
        ),
        for: .workouts, fallbackTimeZone: saoPaulo)
    }

    #expect(try store.samples(type: .workouts, month: "2026-12").first?.workout?.effortScore == 8)
    #expect(try rowCounts(store).workout == 1)
  }

  @Test func aReadEffortOfNilReplacesAStoredScore() throws {
    let store = try LocalStore.inMemory()
    let uuid = UUID()
    for score in [7.0, nil] {
      try store.applyChanges(
        HealthChanges(added: [makeEffortWorkout(uuid: uuid, totals: WorkoutTotals(duration: 1800, effortScore: score))]
        ),
        for: .workouts, fallbackTimeZone: saoPaulo)
    }

    #expect(try store.samples(type: .workouts, month: "2026-12").first?.workout?.effortScore == nil)
  }

  @Test func anUnreadEffortKeepsTheStoredScores() throws {
    let store = try LocalStore.inMemory()
    let uuid = UUID()
    let first = WorkoutTotals(duration: 1800, effortScore: 7, estimatedEffortScore: 6.4)
    try store.applyChanges(
      HealthChanges(added: [makeEffortWorkout(uuid: uuid, totals: first)]), for: .workouts, fallbackTimeZone: saoPaulo)
    let unread = WorkoutTotals(duration: 1800, activeEnergy: 5, effortsRead: false)
    try store.applyChanges(
      HealthChanges(added: [makeEffortWorkout(uuid: uuid, totals: unread)]), for: .workouts, fallbackTimeZone: saoPaulo)

    let stored = try #require(try store.samples(type: .workouts, month: "2026-12").first?.workout)
    #expect(stored.activeEnergy == 5)
    #expect(stored.effortScore == 7)
    #expect(stored.estimatedEffortScore == 6.4)
  }

  @Test func aNewWorkoutWithUnreadEffortsStoresNulls() throws {
    let store = try LocalStore.inMemory()
    let unread = WorkoutTotals(duration: 1800, effortsRead: false)
    try store.applyChanges(
      HealthChanges(added: [makeEffortWorkout(totals: unread)]), for: .workouts, fallbackTimeZone: saoPaulo)

    let stored = try #require(try store.samples(type: .workouts, month: "2026-12").first?.workout)
    #expect(stored.effortScore == nil)
    #expect(stored.estimatedEffortScore == nil)
    #expect(stored.effortsRead)
  }

  @Test func deletingAWorkoutRemovesItsEfforts() throws {
    let store = try LocalStore.inMemory()
    let workout = makeEffortWorkout(totals: WorkoutTotals(duration: 1800, effortScore: 7, estimatedEffortScore: 6))
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.applyChanges(HealthChanges(deletedUUIDs: [workout.uuid]), for: .workouts, fallbackTimeZone: saoPaulo)

    let effortRows = try store.dbQueue.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout WHERE effortScore IS NOT NULL")
    }
    #expect(effortRows == 0)
    #expect(try rowCounts(store).workout == 0)
  }

  @Test func aWorkoutAcrossMidnightDirtiesOnlyItsStartDay() throws {
    let store = try LocalStore.inMemory()
    // 23:40 to 00:20 Sao Paulo time.
    let workout = makeWorkout(start: "2026-12-06T02:40:00Z", end: "2026-12-06T03:20:00Z")
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)

    #expect(try store.dirtyEntries().map(\.day) == [day("2026-12-05")])
  }

  @Test func aWorkoutRowWithoutTotalsIsCorrupt() throws {
    let store = try LocalStore.inMemory()
    try store.dbQueue.write { db in
      try db.execute(
        sql: """
          INSERT INTO sample (uuid, type, startTime, endTime, valueNumber, valueText, source, device, metadata, zone, day, month)
          VALUES ('22222222-2222-2222-2222-222222222222', 'workouts', 100, 200, NULL, 'running', 'Watch', NULL, '{}', 'America/Sao_Paulo', '2026-12-05', '2026-12')
          """)
    }

    #expect(throws: LocalStoreError.self) { try store.samples(type: .workouts, month: "2026-12") }
  }

  @Test func aWorkoutWithoutTotalsIsRejectedAndRollsBackTheWholeBatch() throws {
    let store = try LocalStore.inMemory()
    let valid = makeWorkout()
    let withoutTotals = makeSample(
      type: .workouts, start: "2026-12-05T11:00:00Z", end: "2026-12-05T11:45:00Z", value: .category("running"))

    #expect(throws: LocalStoreError.corruptRow("workout \(withoutTotals.uuid.uuidString) has no totals")) {
      try store.applyChanges(
        HealthChanges(added: [valid, withoutTotals]), for: .workouts, fallbackTimeZone: saoPaulo)
    }
    let counts = try rowCounts(store)
    #expect(counts.sample == 0)
    #expect(counts.workout == 0)
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func aNonWorkoutSampleCarryingTotalsWritesNoWorkoutRow() throws {
    let store = try LocalStore.inMemory()
    let steps = makeSample(start: "2026-12-05T10:00:00Z", workout: WorkoutTotals(duration: 60))
    try store.applyChanges(HealthChanges(added: [steps]), for: .steps, fallbackTimeZone: saoPaulo)

    let counts = try rowCounts(store)
    #expect(counts.sample == 1)
    #expect(counts.workout == 0)
  }

  @Test func otherTypesReadBackWithoutTotals() throws {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try store.samples(type: .steps, month: "2026-09").map(\.workout) == [nil])
  }

  @Test func nonWorkoutReadsStillReturnTheirSamplesAlongsideStoredWorkouts() throws {
    let store = try LocalStore.inMemory()
    let steps = makeSample(start: "2026-12-05T10:00:00Z")
    try store.applyChanges(HealthChanges(added: [steps]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.applyChanges(HealthChanges(added: [makeWorkout()]), for: .workouts, fallbackTimeZone: saoPaulo)

    let byMonth = try store.samples(type: .steps, month: "2026-12")
    let byDay = try store.samples(type: .steps, fromDay: day("2026-12-05"), toDay: day("2026-12-05"))
    #expect(byMonth.map(\.uuid) == [steps.uuid])
    #expect(byDay.map(\.uuid) == [steps.uuid])
    #expect(byMonth.first?.workout == nil)
    #expect(byDay.first?.workout == nil)
  }

  @Test func workoutTotalsUseTheStartTimeWindow() throws {
    let store = try LocalStore.inMemory()
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    let workout = makeWorkout(start: "2026-09-29T16:00:00Z", end: "2026-09-29T16:45:00Z", zone: "Asia/Tokyo")
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: tokyo)

    let inside = try store.workoutTotals(
      startingIn: DateInterval(start: date("2026-09-29T00:00:00Z"), end: date("2026-09-30T00:00:00Z")))
    #expect(inside == [workout.uuid: StoredWorkout(day: day("2026-09-30"), totals: workout.workout!)])
    let before = try store.workoutTotals(
      startingIn: DateInterval(start: date("2026-09-29T00:00:00Z"), end: date("2026-09-29T16:00:00Z")))
    #expect(before.isEmpty)
  }
}
