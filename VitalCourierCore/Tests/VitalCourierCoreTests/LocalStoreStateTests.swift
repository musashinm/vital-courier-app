import Foundation
import GRDB
import Testing

@testable import VitalCourierCore

@Suite struct LocalStoreStateTests {
  func storeWithOneDirtyStepsDay() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    return store
  }

  func storeWithTwoWorkoutDaysAndStepsCleared() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [
        makeSample(type: .workouts, start: "2026-10-10T12:00:00Z", workout: WorkoutTotals(duration: 1800)),
        makeSample(type: .workouts, start: "2026-11-05T12:00:00Z", workout: WorkoutTotals(duration: 1800)),
      ]), for: .workouts, fallbackTimeZone: saoPaulo)
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-10-10T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    #expect(try store.dirtyEntries().isEmpty)
    return store
  }

  @Test func theBackfillRowIsAbsentByDefault() throws {
    #expect(try LocalStore.inMemory().workoutEffortBackfillDone() == false)
  }

  @Test func completingTheBackfillWritesTheRowAndDirtiesOnlyWorkoutDays() throws {
    let store = try storeWithTwoWorkoutDaysAndStepsCleared()
    try store.completeWorkoutEffortBackfill()

    #expect(try store.workoutEffortBackfillDone())
    #expect(
      Set(try store.dirtyEntries()) == [
        DirtyEntry(type: .workouts, day: day("2026-10-10"), fresh: false),
        DirtyEntry(type: .workouts, day: day("2026-11-05"), fresh: false),
      ])
  }

  func failEveryInsert(into sql: String, store: LocalStore) throws {
    try store.dbQueue.write { db in
      try db.execute(sql: sql)
    }
  }

  @Test func aFailedMarkWriteLeavesNoBackfillRow() throws {
    let store = try storeWithTwoWorkoutDaysAndStepsCleared()
    try failEveryInsert(
      into: "CREATE TRIGGER failDirtyInsert BEFORE INSERT ON dirty BEGIN SELECT RAISE(ABORT, 'no marks'); END",
      store: store)

    #expect(throws: (any Error).self) { try store.completeWorkoutEffortBackfill() }
    #expect(try store.workoutEffortBackfillDone() == false)
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func aFailedRowWriteLeavesNoDirtyMarks() throws {
    let store = try storeWithTwoWorkoutDaysAndStepsCleared()
    try failEveryInsert(
      into: """
        CREATE TRIGGER failRowInsert BEFORE INSERT ON setting
        WHEN NEW.settingKey = 'workoutEffortBackfillDone'
        BEGIN SELECT RAISE(ABORT, 'no row'); END
        """,
      store: store)

    #expect(throws: (any Error).self) { try store.completeWorkoutEffortBackfill() }
    #expect(try store.workoutEffortBackfillDone() == false)
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func aCancelledTaskLeavesNoBackfillRowAndNoMarks() async throws {
    let store = try storeWithTwoWorkoutDaysAndStepsCleared()
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      try store.completeWorkoutEffortBackfill()
    }
    task.cancel()

    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(try store.workoutEffortBackfillDone() == false)
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func theBackfillRowSurvivesClearLocalCopy() throws {
    let store = try storeWithTwoWorkoutDaysAndStepsCleared()
    try store.completeWorkoutEffortBackfill()
    try store.clearLocalCopy()

    #expect(try store.workoutEffortBackfillDone())
  }

  @Test func completingTwiceKeepsOneRow() throws {
    let store = try storeWithTwoWorkoutDaysAndStepsCleared()
    try store.completeWorkoutEffortBackfill()
    try store.completeWorkoutEffortBackfill()

    #expect(try store.workoutEffortBackfillDone())
    let rows = try store.dbQueue.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM setting WHERE settingKey = 'workoutEffortBackfillDone'")
    }
    #expect(rows == 1)
  }

  @Test func savingADailyValueMarksItsEntryFresh() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.saveDailyValue(DailyValue(value: 8412), type: .steps, day: day("2026-09-27"))

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true)])
    #expect(try store.dailyValues(day: day("2026-09-27")) == [.steps: DailyValue(value: 8412)])
  }

  @Test func savingNilDeletesTheValueAndStillMarksFresh() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.saveDailyValue(DailyValue(value: 10), type: .steps, day: day("2026-09-27"))
    try store.saveDailyValue(nil, type: .steps, day: day("2026-09-27"))

    #expect(try store.dailyValues(day: day("2026-09-27")).isEmpty)
    #expect(try store.dirtyEntries().first?.fresh == true)
  }

  @Test func newChangesMakeAFreshEntryStaleAgain() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.saveDailyValue(DailyValue(value: 10), type: .steps, day: day("2026-09-27"))
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T13:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)

    #expect(try store.dirtyEntries().first?.fresh == false)
  }

  @Test func clearDirtyRemovesOnlyThatEntry() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.applyChanges(
      HealthChanges(added: [makeSample(type: .weight, start: "2026-09-27T12:00:00Z", value: .quantity(72))]),
      for: .weight, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .steps, day: day("2026-09-27"))

    #expect(try store.dirtyEntries().map(\.type) == [.weight])
  }

  @Test func clearDirtyForADayClearsAllGivenTypesTogether() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.applyChanges(
      HealthChanges(added: [makeSample(type: .weight, start: "2026-09-27T12:00:00Z", value: .quantity(72))]),
      for: .weight, fallbackTimeZone: saoPaulo)
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-28T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-27"))
    try store.saveDailyValue(DailyValue(value: 72), type: .weight, day: day("2026-09-27"))
    try store.clearDirty(day: day("2026-09-27"), types: [.steps, .weight])

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-28"), fresh: false)])
  }

  @Test func markAllDirtyCoversEveryStoredDayAsStale() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-29T12:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-27"))
    try store.clearDirty(type: .steps, day: day("2026-09-29"))
    try store.markAllDirty(statisticsZone: saoPaulo)

    #expect(
      try store.dirtyEntries() == [
        DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false),
        DirtyEntry(type: .steps, day: day("2026-09-29"), fresh: false),
      ])
  }

  /// A wrist temperature night from 23:40 on the 26th to 07:10 on the 27th, Sao Paulo time, with its marks cleared.
  func storeWithAClearedWristTemperatureNight() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [
        makeSample(
          type: .wristTemperature, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z", value: .quantity(35.42))
      ]), for: .wristTemperature, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    return store
  }

  @Test func markAllDirtyDirtiesTheWakeDayOfAWristTemperatureNight() throws {
    // The stored day is the start day, so without the wake-day pass the 27th's note never gets the value (VO2 Max, Walking Speed and Wrist Temperature Spec, Day assignment).
    let store = try storeWithAClearedWristTemperatureNight()

    try store.markAllDirty(statisticsZone: saoPaulo)

    #expect(
      try store.dirtyEntries() == [
        DirtyEntry(type: .wristTemperature, day: day("2026-09-26"), fresh: false),
        DirtyEntry(type: .wristTemperature, day: day("2026-09-27"), fresh: false),
      ])
  }

  @Test func markAllDirtySkipsWristTemperatureWakeDaysWhenItIsNotEnabled() throws {
    let store = try storeWithAClearedWristTemperatureNight()

    try store.markAllDirty(statisticsZone: saoPaulo, types: [.steps, .sleep])

    #expect(try store.dirtyEntries().isEmpty)
  }

  /// A breathing disturbances night from 23:40 on the 26th to 07:10 on the 27th, Sao Paulo time, with its marks cleared.
  func storeWithAClearedBreathingDisturbancesNight() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    try store.applyChanges(
      HealthChanges(added: [
        makeSample(
          type: .breathingDisturbances, start: "2026-09-27T02:40:00Z", end: "2026-09-27T10:10:00Z",
          value: .quantity(2.4))
      ]), for: .breathingDisturbances, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    return store
  }

  @Test func markAllDirtyDirtiesTheWakeDayOfABreathingDisturbancesNight() throws {
    // The stored day is the start day, so without the wake-day pass the 27th's note never gets the value (Time in Daylight and Breathing Disturbances Spec, Day assignment).
    let store = try storeWithAClearedBreathingDisturbancesNight()

    try store.markAllDirty(statisticsZone: saoPaulo)

    #expect(
      try store.dirtyEntries() == [
        DirtyEntry(type: .breathingDisturbances, day: day("2026-09-26"), fresh: false),
        DirtyEntry(type: .breathingDisturbances, day: day("2026-09-27"), fresh: false),
      ])
  }

  @Test func markAllDirtySkipsBreathingDisturbancesWakeDaysWhenItIsNotEnabled() throws {
    let store = try storeWithAClearedBreathingDisturbancesNight()

    try store.markAllDirty(statisticsZone: saoPaulo, types: [.steps, .sleep, .wristTemperature])

    #expect(try store.dirtyEntries().isEmpty)
  }

  /// Stored steps samples on the 27th and a weight value on the 20th with no sample, all with their marks cleared.
  func storeWithClearedMarks() throws -> LocalStore {
    let store = try storeWithOneDirtyStepsDay()
    try store.saveDailyValue(DailyValue(value: 70), type: .weight, day: day("2026-09-20"))
    try store.clearDirty(type: .steps, day: day("2026-09-27"))
    try store.clearDirty(type: .weight, day: day("2026-09-20"))
    return store
  }

  @Test func markAllForRewriteMarksSampleAndDailyDaysFresh() throws {
    let store = try storeWithClearedMarks()

    try store.markAllForRewrite(types: [.steps, .weight])

    #expect(
      try store.dirtyEntries() == [
        DirtyEntry(type: .weight, day: day("2026-09-20"), fresh: true),
        DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true),
      ])
  }

  @Test func aFlowOnlyDayIsNotMarkedForSpotting() throws {
    let store = try LocalStore.inMemory()
    let flow = makeSample(type: .menstrualFlow, start: "2026-10-12T11:00:00Z", value: .category("medium"))
    try store.applyChanges(HealthChanges(added: [flow]), for: .menstrualFlow, fallbackTimeZone: saoPaulo)
    try store.clearDirty(type: .menstrualFlow, day: day("2026-10-12"))

    try store.markAllForRewrite(types: [.menstrualFlow, .spotting])

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .menstrualFlow, day: day("2026-10-12"), fresh: true)])
  }

  @Test func markAllForRewriteKeepsAStaleMarkStale() throws {
    let store = try storeWithOneDirtyStepsDay()

    try store.markAllForRewrite(types: [.steps])

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test func markAllForRewriteSkipsTypesNotEnabled() throws {
    let store = try storeWithClearedMarks()

    try store.markAllForRewrite(types: [.steps])

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true)])
  }

  @Test func storesTheSleepSourcePreference() throws {
    let store = try LocalStore.inMemory()
    #expect(try store.sleepSourcePreference() == nil)
    try store.setSleepSourcePreference("Oura")
    #expect(try store.sleepSourcePreference() == "Oura")
    try store.setSleepSourcePreference(nil)
    #expect(try store.sleepSourcePreference() == nil)
  }

  @Test func workoutSourcePreferenceRoundTrips() throws {
    let store = try LocalStore.inMemory()
    #expect(try store.workoutSourcePreference() == nil)
    try store.setWorkoutSourcePreference("Strava")
    #expect(try store.workoutSourcePreference() == "Strava")
    try store.setWorkoutSourcePreference(nil)
    #expect(try store.workoutSourcePreference() == nil)
    let rows = try store.dbQueue.read { db in
      try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM setting WHERE settingKey = 'workoutSourcePreference'")
    }
    #expect(rows == 0)
  }

  private func storeWithWorkoutsOnTwoDaysAndASleepNight() throws -> LocalStore {
    let store = try LocalStore.inMemory()
    let workoutOne = makeSample(
      type: .workouts, start: "2026-12-09T10:00:00Z", end: "2026-12-09T11:00:00Z", value: .category("running"),
      workout: WorkoutTotals(duration: 3600))
    let workoutTwo = makeSample(
      type: .workouts, start: "2026-12-10T10:00:00Z", end: "2026-12-10T11:00:00Z", value: .category("cycling"),
      workout: WorkoutTotals(duration: 3600))
    try store.applyChanges(HealthChanges(added: [workoutOne, workoutTwo]), for: .workouts, fallbackTimeZone: saoPaulo)
    let night = makeSample(
      type: .sleep, start: "2026-12-10T02:00:00Z", end: "2026-12-10T09:00:00Z", value: .category("asleepCore"),
      source: "Apple Watch")
    try store.applyChanges(HealthChanges(added: [night]), for: .sleep, fallbackTimeZone: saoPaulo)
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    return store
  }

  /// Marks 2026-12-09 fresh and leaves 2026-12-10 without any mark, so a change has to turn a fresh mark stale and add a missing one.
  private func makeOneWorkoutDayFresh(_ store: LocalStore) throws {
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    try store.saveDailyValue(DailyValue(value: 1), type: .workouts, day: day("2026-12-09"))
    #expect(try store.dirtyEntries() == [DirtyEntry(type: .workouts, day: day("2026-12-09"), fresh: true)])
  }

  @Test func changingTheWorkoutSourceDirtiesEveryWorkoutDayAndNoSleepDay() throws {
    let store = try storeWithWorkoutsOnTwoDaysAndASleepNight()
    try makeOneWorkoutDayFresh(store)
    try store.setWorkoutSourcePreference("Strava")
    #expect(
      Set(try store.dirtyEntries()) == [
        DirtyEntry(type: .workouts, day: day("2026-12-09"), fresh: false),
        DirtyEntry(type: .workouts, day: day("2026-12-10"), fresh: false),
      ])
  }

  @Test func returningToAutomaticDirtiesEveryWorkoutDay() throws {
    let store = try storeWithWorkoutsOnTwoDaysAndASleepNight()
    try store.setWorkoutSourcePreference("Strava")
    try makeOneWorkoutDayFresh(store)
    try store.setWorkoutSourcePreference(nil)
    #expect(try store.workoutSourcePreference() == nil)
    #expect(
      Set(try store.dirtyEntries()) == [
        DirtyEntry(type: .workouts, day: day("2026-12-09"), fresh: false),
        DirtyEntry(type: .workouts, day: day("2026-12-10"), fresh: false),
      ])
  }

  @Test func anUnchangedWorkoutSourceMarksNothing() throws {
    let store = try storeWithWorkoutsOnTwoDaysAndASleepNight()
    try store.setWorkoutSourcePreference("Strava")
    for entry in try store.dirtyEntries() { try store.clearDirty(type: entry.type, day: entry.day) }
    try store.setWorkoutSourcePreference("Strava")
    #expect(try store.dirtyEntries().isEmpty)
  }

  @Test func keepsRunHistoryNewestFirst() throws {
    let store = try LocalStore.inMemory()
    var older = RunRecord(
      startedAt: date("2026-09-27T10:00:00Z"), trigger: "appOpen", readOutcome: "read", daysWritten: 1, daysFailed: 0,
      daysPending: 0, errors: [])
    var newer = RunRecord(
      startedAt: date("2026-09-27T11:00:00Z"), trigger: "appIntent", readOutcome: "not requested", daysWritten: 0,
      daysFailed: 1, daysPending: 2, errors: ["json steps 2026-09: disk full"])
    try store.appendRun(older)
    try store.appendRun(newer)
    older.id = 1
    newer.id = 2

    #expect(try store.recentRuns(limit: 10) == [newer, older])
    #expect(try store.recentRuns(limit: 1) == [newer])
  }

  @Test func clearLocalCopyKeepsSettingsAndHistory() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.applyChanges(HealthChanges(newAnchor: Data([9])), for: .steps, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 5), type: .steps, day: day("2026-09-27"))
    try store.setSleepSourcePreference("Oura")
    try store.appendRun(
      RunRecord(
        startedAt: date("2026-09-27T10:00:00Z"), trigger: "appOpen", readOutcome: "read", daysWritten: 1, daysFailed: 0,
        daysPending: 0, errors: []))
    try store.clearLocalCopy()

    #expect(try store.samples(type: .steps, month: "2026-09").isEmpty)
    #expect(try store.anchor(for: .steps) == nil)
    #expect(try store.dirtyEntries().isEmpty)
    #expect(try store.dailyValues(day: day("2026-09-27")).isEmpty)
    #expect(try store.sleepSourcePreference() == "Oura")
    #expect(try store.recentRuns(limit: 10).count == 1)
  }

  @Test func savingADailyValueOnACleanStoreCreatesAFreshMark() throws {
    let store = try LocalStore.inMemory()
    try store.saveDailyValue(DailyValue(value: 3), type: .steps, day: day("2026-09-27"))
    try store.saveDailyValue(nil, type: .weight, day: day("2026-09-27"))

    #expect(
      try store.dirtyEntries() == [
        DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: true),
        DirtyEntry(type: .weight, day: day("2026-09-27"), fresh: true),
      ])
  }

  @Test func ordersRunHistoryByStartTimeNotInsertionOrder() throws {
    let store = try LocalStore.inMemory()
    var newerStart = RunRecord(
      startedAt: date("2026-09-27T11:00:00Z"), trigger: "appIntent", readOutcome: "read", daysWritten: 0, daysFailed: 0,
      daysPending: 0, errors: [])
    var olderStart = RunRecord(
      startedAt: date("2026-09-27T10:00:00Z"), trigger: "appOpen", readOutcome: "read", daysWritten: 0, daysFailed: 0,
      daysPending: 0, errors: [])
    try store.appendRun(newerStart)
    try store.appendRun(olderStart)
    newerStart.id = 1
    olderStart.id = 2

    #expect(try store.recentRuns(limit: 10) == [newerStart, olderStart])
  }

  @Test func clearingADayLeavesAMarkThatWentStaleAgain() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-27"))
    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T13:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)

    try store.clearDirty(day: day("2026-09-27"), types: [.steps])

    #expect(try store.dirtyEntries() == [DirtyEntry(type: .steps, day: day("2026-09-27"), fresh: false)])
  }

  @Test func clearingADayReportsWhetherEveryMarkWasCleared() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-27"))
    let allCleared = try store.clearDirty(day: day("2026-09-27"), types: [.steps])
    #expect(allCleared == true)

    try store.applyChanges(
      HealthChanges(added: [makeSample(start: "2026-09-27T13:00:00Z")]), for: .steps, fallbackTimeZone: saoPaulo)
    let staleCleared = try store.clearDirty(day: day("2026-09-27"), types: [.steps])
    #expect(staleCleared == false)
  }

  @Test func clearingADayIsAllOrNothingWhenOneTypeWentStale() throws {
    let store = try storeWithOneDirtyStepsDay()
    try store.applyChanges(
      HealthChanges(added: [makeSample(type: .weight, start: "2026-09-27T12:00:00Z", value: .quantity(72))]),
      for: .weight, fallbackTimeZone: saoPaulo)
    try store.saveDailyValue(DailyValue(value: 1), type: .steps, day: day("2026-09-27"))
    // Weight stays stale (fresh = 0), steps is fresh.

    let allCleared = try store.clearDirty(day: day("2026-09-27"), types: [.steps, .weight])

    #expect(allCleared == false)
    #expect(Set(try store.dirtyEntries().map(\.type)) == [.steps, .weight])
  }

  @Test func v5WorkoutKeepsEveryEarlierRow() throws {
    let dbQueue = try DatabaseQueue()
    try LocalStore.migrator.migrate(dbQueue, upTo: "v4-runRecordTypes")
    try dbQueue.write { db in
      try db.execute(
        sql: """
          INSERT INTO sample (uuid, type, startTime, endTime, valueNumber, valueText, source, device, metadata, zone, day, month)
          VALUES ('11111111-1111-1111-1111-111111111111', 'steps', 100, 200, 42, NULL, 'iPhone', NULL, '{}', 'America/Sao_Paulo', '2026-09-27', '2026-09');
          INSERT INTO dailyValue (type, day, value) VALUES ('steps', '2026-09-27', 8412);
          INSERT INTO runRecord (startedAt, triggerName, readOutcome, daysWritten, daysFailed, daysPending, errors, changedTypes)
          VALUES (300, 'appOpen', 'read', 1, 0, 0, '[]', '["steps"]');
          """)
    }

    try LocalStore.migrator.migrate(dbQueue)

    let survived = try dbQueue.read { db in
      (
        sampleUUID: try String.fetchOne(db, sql: "SELECT uuid FROM sample"),
        sampleValue: try Double.fetchOne(db, sql: "SELECT valueNumber FROM sample"),
        dailyValue: try Double.fetchOne(db, sql: "SELECT value FROM dailyValue WHERE type = 'steps'"),
        changedTypes: try String.fetchOne(db, sql: "SELECT changedTypes FROM runRecord"),
        hasWorkoutTable: try db.tableExists("workout"),
        workoutRows: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout")
      )
    }
    #expect(survived.sampleUUID == "11111111-1111-1111-1111-111111111111")
    #expect(survived.sampleValue == 42)
    #expect(survived.dailyValue == 8412)
    #expect(survived.changedTypes == "[\"steps\"]")
    #expect(survived.hasWorkoutTable)
    #expect(survived.workoutRows == 0)
  }

  @Test func v6WorkoutEffortKeepsEveryWorkoutRow() throws {
    let dbQueue = try DatabaseQueue()
    try LocalStore.migrator.migrate(dbQueue, upTo: "v5-workout")
    try dbQueue.write { db in
      try db.execute(
        sql: """
          INSERT INTO sample (uuid, type, startTime, endTime, valueNumber, valueText, source, device, metadata, zone, day, month)
          VALUES ('22222222-2222-2222-2222-222222222222', 'workouts', 100, 1900, NULL, 'running', 'Watch', NULL, '{}', 'America/Sao_Paulo', '2026-12-10', '2026-12');
          INSERT INTO workout (uuid, durationSeconds, activeEnergyJoules, distanceMetres, heartRateAverage, heartRateMaximum)
          VALUES ('22222222-2222-2222-2222-222222222222', 1800, 900000, NULL, NULL, NULL);
          INSERT INTO sample (uuid, type, startTime, endTime, valueNumber, valueText, source, device, metadata, zone, day, month)
          VALUES ('11111111-1111-1111-1111-111111111111', 'steps', 100, 200, 42, NULL, 'iPhone', NULL, '{}', 'America/Sao_Paulo', '2026-12-10', '2026-12');
          """)
    }

    let sampleRowsBefore = try dbQueue.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM sample ORDER BY uuid")
    }

    try LocalStore.migrator.migrate(dbQueue)

    let sampleRowsAfter = try dbQueue.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM sample ORDER BY uuid")
    }
    #expect(sampleRowsAfter == sampleRowsBefore)

    let survived = try dbQueue.read { db in
      (
        sampleRows: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sample"),
        stepsValue: try Double.fetchOne(db, sql: "SELECT valueNumber FROM sample WHERE type = 'steps'"),
        workoutText: try String.fetchOne(db, sql: "SELECT valueText FROM sample WHERE type = 'workouts'"),
        duration: try Double.fetchOne(db, sql: "SELECT durationSeconds FROM workout"),
        energy: try Double.fetchOne(db, sql: "SELECT activeEnergyJoules FROM workout"),
        effortRow: try Row.fetchOne(db, sql: "SELECT effortScore, estimatedEffortScore FROM workout")
      )
    }
    #expect(survived.sampleRows == 2)
    #expect(survived.stepsValue == 42)
    #expect(survived.workoutText == "running")
    #expect(survived.duration == 1800)
    #expect(survived.energy == 900_000)
    let effortRow = try #require(survived.effortRow)
    let effortScore: Double? = effortRow["effortScore"]
    let estimatedEffortScore: Double? = effortRow["estimatedEffortScore"]
    #expect(effortScore == nil)
    #expect(estimatedEffortScore == nil)
  }

  @Test func clearLocalCopyEmptiesSampleAndWorkout() throws {
    let store = try LocalStore.inMemory()
    let totals = WorkoutTotals(duration: 1800, activeEnergy: 900_000)
    let workout = makeSample(
      type: .workouts, start: "2026-09-27T10:00:00Z", end: "2026-09-27T10:30:00Z", value: .category("running"),
      workout: totals)
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)

    try store.clearLocalCopy()

    let counts = try store.dbQueue.read { db in
      (
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sample"),
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM workout")
      )
    }
    #expect(counts.0 == 0)
    #expect(counts.1 == 0)
    try store.applyChanges(HealthChanges(added: [workout]), for: .workouts, fallbackTimeZone: saoPaulo)
    #expect(try store.samples(type: .workouts, month: "2026-09").map(\.workout) == [totals])
  }
}
