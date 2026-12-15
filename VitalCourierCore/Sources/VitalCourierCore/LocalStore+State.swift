import Foundation
import GRDB

public struct DailyValue: Equatable, Sendable {
  /// Steps: count. Exercise: minutes. Active energy: kilocalories. Walking + running distance: kilometres. Cycling
  /// distance: kilometres. Swimming distance: metres. Resting energy: kilocalories. Flights climbed: count. Stand
  /// minutes: minutes. Time in daylight: minutes (the day's sum). Physical effort: METs, kcal/(kg·hr) (the day's
  /// average). Walking speed: km/h (the day's average). Walking step
  /// length: cm (the day's average). Walking asymmetry and double support time: 0–1 fractions (the day's average).
  /// Resting heart rate: beats per minute. Walking heart rate average: beats per minute. Heart rate: beats per minute
  /// (the day's average). Heart rate variability: milliseconds (the day's average). Heart rate recovery: beats per
  /// minute (the day's average). Cardio fitness (VO2 max): ml/(kg·min) (the day's average). Respiratory rate: breaths
  /// per minute (the day's average). Breathing disturbances: HealthKit's count, an estimated rate per hour of sleep
  /// (the night's sample, on its wake day). Blood glucose: mg/dL (the day's average). Blood oxygen: a 0–1 fraction (the
  /// day's average; the note writes only the minimum and maximum, ×100). Weight: kg. Body fat percentage: a 0–1
  /// fraction (the note scales it to percent). Lean body mass: kg. Body mass index: HealthKit's count (kg/m²). Each the
  /// latest sample of its start day, like weight. Wrist temperature: °C. Sleep: asleep hours.
  public var value: Double
  public var deepHours: Double?
  public var remHours: Double?
  /// Sleep only: the source the night's totals came from.
  public var source: String?
  /// Heart rate, heart rate variability, respiratory rate, blood glucose, blood oxygen and physical effort only: the day's lowest and highest reading, in the same unit as `value`.
  public var minimum: Double?
  public var maximum: Double?

  public init(
    value: Double, deepHours: Double? = nil, remHours: Double? = nil, source: String? = nil, minimum: Double? = nil,
    maximum: Double? = nil
  ) {
    self.value = value
    self.deepHours = deepHours
    self.remHours = remHours
    self.source = source
    self.minimum = minimum
    self.maximum = maximum
  }
}

public struct RunRecord: Equatable, Sendable {
  /// The `runRecord` row id; nil until the record is saved. History pages by it.
  public var id: Int64?
  public var startedAt: Date
  public var trigger: String
  public var readOutcome: String
  public var daysWritten: Int
  public var daysFailed: Int
  public var daysPending: Int
  public var errors: [String]
  /// The types this run committed changes for (Run Detail Types Plan, Decision 5). nil when the read step never ran, and on every row saved before v4-runRecordTypes; an empty array when it ran and found nothing new.
  public var changedTypes: [HealthType]?

  public init(
    startedAt: Date, trigger: String, readOutcome: String, daysWritten: Int, daysFailed: Int, daysPending: Int,
    errors: [String], changedTypes: [HealthType]? = nil, id: Int64? = nil
  ) {
    self.id = id
    self.startedAt = startedAt
    self.trigger = trigger
    self.readOutcome = readOutcome
    self.daysWritten = daysWritten
    self.daysFailed = daysFailed
    self.daysPending = daysPending
    self.errors = errors
    self.changedTypes = changedTypes
  }
}

extension LocalStore {
  static let sleepSourceSettingKey = "sleepSourcePreference"

  /// Stores (or, for nil, deletes) a (type, day) daily value and marks that dirty entry fresh, in one transaction.
  public func saveDailyValue(_ value: DailyValue?, type: HealthType, day: DayKey) throws {
    try write { db in
      if let value {
        try db.execute(
          sql: """
            INSERT INTO dailyValue (type, day, value, deepHours, remHours, source, minValue, maxValue) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(type, day) DO UPDATE SET
                value = excluded.value, deepHours = excluded.deepHours,
                remHours = excluded.remHours, source = excluded.source,
                minValue = excluded.minValue, maxValue = excluded.maxValue
            """,
          arguments: [
            type.rawValue, day.description, value.value, value.deepHours, value.remHours, value.source, value.minimum,
            value.maximum,
          ])
      } else {
        try db.execute(
          sql: "DELETE FROM dailyValue WHERE type = ? AND day = ?", arguments: [type.rawValue, day.description])
      }
      try db.execute(
        sql: "INSERT INTO dirty (type, day, fresh) VALUES (?, ?, 1) ON CONFLICT(type, day) DO UPDATE SET fresh = 1",
        arguments: [type.rawValue, day.description]
      )
    }
  }

  /// Stored sleep samples in `from...to`, widened until every night in the result is whole.
  func sleepSamples(from: Date, to: Date) throws -> [HealthSample] {
    try dbQueue.read { db in try Self.sleepSamples(db, from: from, to: to) }
  }

  public func dailyValues(day: DayKey) throws -> [HealthType: DailyValue] {
    try dbQueue.read { db in
      var values: [HealthType: DailyValue] = [:]
      for row in try Row.fetchAll(db, sql: "SELECT * FROM dailyValue WHERE day = ?", arguments: [day.description]) {
        let typeRaw: String = row["type"]
        guard let type = HealthType(rawValue: typeRaw) else {
          throw LocalStoreError.corruptRow("dailyValue \(typeRaw) \(day)")
        }
        values[type] = DailyValue(
          value: row["value"], deepHours: row["deepHours"], remHours: row["remHours"], source: row["source"],
          minimum: row["minValue"], maximum: row["maxValue"])
      }
      return values
    }
  }

  /// Marks an existing dirty entry not fresh, for a day whose daily-values query failed. Does nothing when there is no entry.
  public func markNotFresh(type: HealthType, day: DayKey) throws {
    try write { db in
      try db.execute(
        sql: "UPDATE dirty SET fresh = 0 WHERE type = ? AND day = ?", arguments: [type.rawValue, day.description])
    }
  }

  public func clearDirty(type: HealthType, day: DayKey) throws {
    try write { db in
      try db.execute(sql: "DELETE FROM dirty WHERE type = ? AND day = ?", arguments: [type.rawValue, day.description])
    }
  }

  /// Clears the given (type, day) marks of one day, all or nothing, in a single transaction. Marks are deleted only when every one is still fresh: if any went stale again (a late sample after the caller read `dirtyEntries()`), nothing is deleted and every mark survives for the next run. Returns true only when all were deleted.
  @discardableResult
  public func clearDirty(day: DayKey, types: [HealthType]) throws -> Bool {
    try write { db in
      var freshCount = 0
      for type in types {
        freshCount +=
          try Int.fetchOne(
            db, sql: "SELECT COUNT(*) FROM dirty WHERE type = ? AND day = ? AND fresh = 1",
            arguments: [type.rawValue, day.description]) ?? 0
      }
      guard freshCount == types.count else { return false }
      for type in types {
        try db.execute(
          sql: "DELETE FROM dirty WHERE type = ? AND day = ? AND fresh = 1",
          arguments: [type.rawValue, day.description])
      }
      return true
    }
  }

  /// "Rebuild all": every (type, day) of `types` that has stored samples becomes dirty and not fresh. Sleep and the nightly sample types (`HealthType.nightlySampleTypes`) also get their wake days. `statisticsZone` is the zone the daily statistics are queried in. The runner passes the enabled types, so a switched-off type is never rebuilt.
  public func markAllDirty(statisticsZone: TimeZone, types: [HealthType] = HealthType.allCases) throws {
    let typeNames = types.map(\.rawValue)
    try write { db in
      try db.execute(
        sql: """
          INSERT INTO dirty (type, day, fresh) SELECT DISTINCT type, day, 0 FROM sample WHERE type IN (\(databaseQuestionMarks(count: typeNames.count)))
          ON CONFLICT(type, day) DO UPDATE SET fresh = 0
          """, arguments: StatementArguments(typeNames))
      if types.contains(.sleep) {
        try Self.markEverySleepWakeDayDirty(db)
      }
      for nightlyType in HealthType.nightlySampleTypes where types.contains(nightlyType) {
        try Self.markEveryNightlySampleWakeDayDirty(db, type: nightlyType)
      }
      try Self.markEveryOverlappedDayDirty(db, statisticsZone: statisticsZone, types: types)
    }
  }

  /// Marks every (type, day) of `types` found in `sample` and `dailyValue` for a rewrite, without touching a mark that already exists, so a stale mark stays stale. Needs no Health access. `cycleDailyValue` is left out: it has no type column, and every row of it comes from stored samples on that day, so `sample` already marks the right cycle type on the right day.
  public func markAllForRewrite(types: [HealthType]) throws {
    guard !types.isEmpty else { return }
    let typeNames = types.map(\.rawValue)
    let questionMarks = databaseQuestionMarks(count: typeNames.count)
    try write { db in
      try db.execute(
        sql: """
          INSERT INTO dirty (type, day, fresh)
          SELECT type, day, 1 FROM sample WHERE type IN (\(questionMarks))
          UNION
          SELECT type, day, 1 FROM dailyValue WHERE type IN (\(questionMarks))
          ON CONFLICT(type, day) DO NOTHING
          """, arguments: StatementArguments(typeNames + typeNames))
    }
  }

  /// Rows per page when Rebuild all walks the stored samples; small enough that memory stays flat for a heart rate history.
  static let overlappedDayMarkingPageSize = 2_000

  /// Dirties every day each stored sample of a statistics type (`HealthType.usesStatisticsQuery`) in `types` overlaps, in its stored zone and in `statisticsZone`. The stored-day marks of `markAllDirty` miss the later days of a sample that crosses midnight. Rows are read in keyset pages by rowid, each fetched whole before its days are marked, so memory stays flat however many samples are stored.
  static func markEveryOverlappedDayDirty(_ db: Database, statisticsZone: TimeZone, types: [HealthType]) throws {
    let statisticsTypeNames = types.filter(\.usesStatisticsQuery).map(\.rawValue)
    guard !statisticsTypeNames.isEmpty else { return }
    let pageSQL = """
      SELECT rowid, type, zone, startTime, endTime FROM sample
      WHERE type IN (\(databaseQuestionMarks(count: statisticsTypeNames.count))) AND rowid > ?
      ORDER BY rowid LIMIT ?
      """
    var lastRowID: Int64 = 0
    while true {
      // A cursor is off the table: markDirty writes while we iterate, which leaves a cursor's remaining rows undefined.
      let page = try Row.fetchAll(
        db,
        sql: pageSQL,
        arguments: StatementArguments(
          statisticsTypeNames as [any DatabaseValueConvertible] + [lastRowID, overlappedDayMarkingPageSize])
      )
      var markedInPage: Set<String> = []
      for row in page {
        let typeRaw: String = row["type"]
        let zoneIdentifier: String = row["zone"]
        let startTime: Double = row["startTime"]
        let endTime: Double = row["endTime"]
        let storedZone = TimeZone(identifier: zoneIdentifier) ?? statisticsZone
        let start = Date(timeIntervalSince1970: startTime)
        let end = Date(timeIntervalSince1970: endTime)
        let days = overlappedDays(start: start, end: end, zone: storedZone).union(
          overlappedDays(start: start, end: end, zone: statisticsZone))
        // Samples a minute apart share a day, so skip the write for a (type, day) this page already marked.
        let unmarkedDays = days.filter { markedInPage.insert("\(typeRaw) \($0)").inserted }
        try markDirty(db, type: typeRaw, days: unmarkedDays)
      }
      guard page.count == overlappedDayMarkingPageSize, let lastRow = page.last else { return }
      lastRowID = lastRow["rowid"]
    }
  }

  /// Dirties the wake day of every stored sleep night, whichever source wins it. The stored-day marks of `markAllDirty` miss a night whose samples all start on the previous day.
  static func markEverySleepWakeDayDirty(_ db: Database) throws {
    let samples = try Row.fetchAll(
      db, sql: "SELECT * FROM sample WHERE type = ?", arguments: [HealthType.sleep.rawValue]
    ).map(Self.sample(from:))
    // Every stored sample carries its own zone, so the fallback is never used.
    let seeds = Set(samples.map(\.uuid))
    let nights = SleepAggregator.affectedNights(in: samples, containing: seeds, fallback: TimeZone.gmt)
    try markDirty(db, type: HealthType.sleep.rawValue, days: nights.wakeDays)
  }

  /// Dirties the wake day of every stored sample of one nightly sample type. The stored-day marks of `markAllDirty` miss a night that starts the evening before (VO2 Max, Walking Speed and Wrist Temperature Spec and Time in Daylight and Breathing Disturbances Spec, Day assignment).
  static func markEveryNightlySampleWakeDayDirty(_ db: Database, type: HealthType) throws {
    let samples = try Row.fetchAll(
      db, sql: "SELECT * FROM sample WHERE type = ?", arguments: [type.rawValue]
    ).map(Self.sample(from:))
    // Every stored sample carries its own zone, so the fallback is never used.
    let wakeDays = Set(samples.map { DayAssigner.wakeDay(for: $0, fallback: TimeZone.gmt) })
    try markDirty(db, type: type.rawValue, days: wakeDays)
  }

  public func sleepSourcePreference() throws -> String? {
    try dbQueue.read { db in
      try String.fetchOne(
        db, sql: "SELECT settingValue FROM setting WHERE settingKey = ?", arguments: [Self.sleepSourceSettingKey])
    }
  }

  public func setSleepSourcePreference(_ source: String?) throws {
    try write { db in
      let current = try String.fetchOne(
        db, sql: "SELECT settingValue FROM setting WHERE settingKey = ?", arguments: [Self.sleepSourceSettingKey])
      guard current != source else { return }
      if let source {
        try db.execute(
          sql:
            "INSERT INTO setting (settingKey, settingValue) VALUES (?, ?) ON CONFLICT(settingKey) DO UPDATE SET settingValue = excluded.settingValue",
          arguments: [Self.sleepSourceSettingKey, source]
        )
      } else {
        try db.execute(sql: "DELETE FROM setting WHERE settingKey = ?", arguments: [Self.sleepSourceSettingKey])
      }
      // The choice decides which source's totals each night's note shows.
      try Self.markEverySleepWakeDayDirty(db)
    }
  }

  public func appendRun(_ record: RunRecord) throws {
    // swiftlint:disable:next optional_data_string_conversion - our own JSONEncoder output is always valid UTF-8
    let errorsJSON = String(decoding: try JSONEncoder().encode(record.errors), as: UTF8.self)
    let changedTypesJSON: String? = try record.changedTypes.map { types in
      let sortedRawValues = HealthType.allCases.filter(Set(types).contains).map(\.rawValue)
      // swiftlint:disable:next optional_data_string_conversion - our own JSONEncoder output is always valid UTF-8
      return String(decoding: try JSONEncoder().encode(sortedRawValues), as: UTF8.self)
    }
    try write { db in
      try db.execute(
        sql: """
          INSERT INTO runRecord (startedAt, triggerName, readOutcome, daysWritten, daysFailed, daysPending, errors, changedTypes)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          """,
        arguments: [
          record.startedAt.timeIntervalSince1970, record.trigger, record.readOutcome,
          record.daysWritten, record.daysFailed, record.daysPending, errorsJSON,
          changedTypesJSON,
        ])
    }
  }

  public func recentRuns(limit: Int) throws -> [RunRecord] {
    try dbQueue.read { db in try Self.runs(db, before: nil, limit: limit) }
  }

  static func runRecord(from row: Row) throws -> RunRecord {
    let errorsText: String = row["errors"]
    let startedAt: Double = row["startedAt"]
    let changedTypesText: String? = row["changedTypes"]
    let changedTypes: [HealthType]? = try changedTypesText.map { text in
      try JSONDecoder().decode([String].self, from: Data(text.utf8)).map { rawValue in
        guard let type = HealthType(rawValue: rawValue) else {
          throw LocalStoreError.corruptRow("runRecord changedTypes \(text)")
        }
        return type
      }
    }
    return RunRecord(
      startedAt: Date(timeIntervalSince1970: startedAt),
      trigger: row["triggerName"],
      readOutcome: row["readOutcome"],
      daysWritten: row["daysWritten"],
      daysFailed: row["daysFailed"],
      daysPending: row["daysPending"],
      errors: try JSONDecoder().decode([String].self, from: Data(errorsText.utf8)),
      changedTypes: changedTypes,
      id: row["id"]
    )
  }

  /// Settings "Clear local copy": deletes the health data and anchors, so the next readable run re-reads everything from HealthKit.
  public func clearLocalCopy() throws {
    try write { db in
      try db.execute(
        sql: """
          DELETE FROM sample;
          DELETE FROM workout;
          DELETE FROM anchor;
          DELETE FROM dirty;
          DELETE FROM dailyValue;
          DELETE FROM cycleDailyValue;
          """)
    }
  }
}

extension RunRecord {
  /// Stored trigger name of a record that no run produced: a protection failure after a store write, or an observer acknowledgement timeout. History labels it "App event".
  public static let appEventTrigger = "appEvent"
  public static let fileProtectionErrorPrefix = "file protection: "
  public static let observerAcknowledgementErrorPrefix = "observer acknowledgement: "
}

extension LocalStore {
  /// Saves a run-history row for something that happened outside a run, so History and the Run detail show it.
  public func recordAppEvent(errors: [String], at startedAt: Date) throws {
    try appendRun(
      RunRecord(
        startedAt: startedAt, trigger: RunRecord.appEventTrigger, readOutcome: ReadOutcome.notRequested.rawValue,
        daysWritten: 0, daysFailed: 0, daysPending: 0, errors: errors))
  }

  /// Writes any pending protection failures to run history. Called when the store opens and after every write that is not a run (a run adds them to its own record): the sleep and workout source choices, Clear local copy, and the record written by the previous call. The queue is only emptied after the row is saved, so a throw leaves it pending; a protection failure while writing the row itself is appended behind them and stays pending for the next call or launch.
  public func recordProtectionFailuresInHistory(at startedAt: Date) throws {
    try drainPendingProtectionFailures { failures in
      guard !failures.isEmpty else { return nil }
      return RunRecord(
        startedAt: startedAt, trigger: RunRecord.appEventTrigger, readOutcome: ReadOutcome.notRequested.rawValue,
        daysWritten: 0, daysFailed: 0, daysPending: 0, errors: failures.map { RunRecord.fileProtectionErrorPrefix + $0 }
      )
    }
  }
}
