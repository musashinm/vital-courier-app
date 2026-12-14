import Foundation
import GRDB
import Synchronization

// swiftlint:disable file_length - the store keeps its schema, migrations and queries together; splitting it is a separate refactor

public enum LocalStoreError: Error, Equatable {
  case corruptRow(String)
  /// A History page cursor that was never saved, so it has no row id.
  case invalidCursor
}

public struct DirtyEntry: Hashable, Sendable {
  public let type: HealthType
  public let day: DayKey
  public let fresh: Bool

  public init(type: HealthType, day: DayKey, fresh: Bool) {
    self.type = type
    self.day = day
    self.fresh = fresh
  }
}

// swiftlint:disable type_body_length - the store owns the schema and every query; splitting it is a separate refactor
/// The app's own database (spec, Units: LocalStore). Holds a full copy of every sample so files can be rebuilt while the phone is locked.
public final class LocalStore: Sendable {
  static let fileName = "local-store.sqlite"

  let dbQueue: DatabaseQueue
  let directory: URL?
  /// Sets the file protection class on one URL. Injectable so tests can make it fail; the real one is `StoreFileProtection.setCompleteUntilFirstUserAuthentication`.
  let setProtection: @Sendable (URL) throws -> Void
  /// Where protection failures wait until a run-history row holds them. Outside the SQLite database on purpose: a failure caused by writing the history row itself, or one followed by the app exiting, must still be there on the next launch.
  let pendingFailureStore: any KeyValueStorage
  static let pendingProtectionFailuresKey = "pendingProtectionFailures"
  /// Serializes read-modify-write on the pending queue.
  private let pendingFailureLock = Mutex<Void>(())
  /// Serializes the whole drain (snapshot, append history row, discard) so two callers cannot snapshot the same failures or discard each other's newer ones. Separate from `pendingFailureLock` on purpose: saving the row can itself append a protection failure, and that append takes the queue lock.
  private let drainLock = Mutex<Void>(())

  public static func inMemory() throws -> LocalStore {
    try LocalStore(dbQueue: DatabaseQueue())
  }

  /// Opens or creates the store in `directory`. The directory is excluded from backup and protected with `completeUntilFirstUserAuthentication` before the database exists, then every file in it is protected after the migration (`protectFiles`). Protection failures queue in `UserDefaults`.
  public static func open(directory: URL) throws -> LocalStore {
    try open(
      directory: directory, pendingFailureStore: StandardUserDefaultsStorage(),
      setProtection: StoreFileProtection.setCompleteUntilFirstUserAuthentication)
  }

  static func open(
    directory: URL, pendingFailureStore: any KeyValueStorage, setProtection: @escaping @Sendable (URL) throws -> Void
  ) throws -> LocalStore {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var backupExcluded = URLResourceValues()
    backupExcluded.isExcludedFromBackup = true
    var mutableDirectory = directory
    try mutableDirectory.setResourceValues(backupExcluded)
    try setProtection(directory)

    let databasePath = directory.appendingPathComponent(fileName).path
    let store = try LocalStore(
      dbQueue: DatabaseQueue(path: databasePath), directory: directory, pendingFailureStore: pendingFailureStore,
      setProtection: setProtection)
    try store.protectFiles()
    return store
  }

  /// Protects the directory and every file in it. Called after opening (which migrates) and, through `write`, after every write. A no-op for the in-memory store.
  public func protectFiles() throws {
    try protectFiles(using: setProtection)
  }

  func protectFiles(using setProtection: (URL) throws -> Void) throws {
    guard let directory else { return }
    try StoreFileProtection.apply(to: directory, setProtection: setProtection)
  }

  /// The only place that writes to the database. Every write path (samples, daily values, dirty marks, the sleep preference, run history, Clear local copy) goes through it, so protection runs after each one. The write has already committed when protection fails, so the failure is kept in the durable pending queue, not thrown.
  func write<Result>(_ updates: (Database) throws -> Result) throws -> Result {
    let result = try dbQueue.write(updates)
    do {
      try protectFiles()
    } catch {
      appendPendingProtectionFailure(String(describing: error))
    }
    return result
  }

  /// Runs `body` while a write transaction is open and has modified the database, then rolls the transaction back. For Debug diagnostics: SQLite's rollback journal exists only inside such a window, so this is the one way to read its file attributes. Not a write path: nothing is committed, so it does not protect anything.
  public func withWriteTransactionOpen<Result>(_ body: () throws -> Result) throws -> Result {
    var result: Result?
    try dbQueue.inTransaction { db in
      let userVersion = try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
      try db.execute(sql: "PRAGMA user_version = \(userVersion + 1)")
      result = try body()
      return .rollback
    }
    return result.unsafelyUnwrapped
  }

  /// Protection failures not yet saved to run history, oldest first. Survives a relaunch. A queue that cannot be decoded is reported as one failure, not dropped.
  public func pendingProtectionFailures() -> [String] {
    pendingFailureLock.withLock { _ in readPendingFailures() }
  }

  /// The only way pending failures leave the queue, used by every path (`ExportRunner` and `recordProtectionFailuresInHistory`). Under the drain lock it snapshots the queue, saves the history row `makeRecord` builds from the snapshot, then discards exactly the snapshotted failures. `makeRecord` returns nil to save nothing (the app-event path with an empty queue); the queue is then left alone. A throw from `appendRun` leaves the queue untouched. Failures appended meanwhile stay, and they are never discarded by another drain's stale count.
  @discardableResult
  func drainPendingProtectionFailures(saving makeRecord: (_ failures: [String]) -> RunRecord?) throws -> Bool {
    try drainLock.withLock { _ in
      let failures = pendingProtectionFailures()
      guard let record = makeRecord(failures) else { return false }
      try appendRun(record)
      pendingFailureLock.withLock { _ in writePendingFailures(Array(readPendingFailures().dropFirst(failures.count))) }
      return true
    }
  }

  private func appendPendingProtectionFailure(_ failure: String) {
    pendingFailureLock.withLock { _ in writePendingFailures(readPendingFailures() + [failure]) }
  }

  private func readPendingFailures() -> [String] {
    guard let data = pendingFailureStore.data(forKey: Self.pendingProtectionFailuresKey) else { return [] }
    do {
      return try JSONDecoder().decode([String].self, from: data)
    } catch {
      return ["unreadable pending failure queue: \(error)"]
    }
  }

  private func writePendingFailures(_ failures: [String]) {
    guard !failures.isEmpty else {
      pendingFailureStore.set(nil, forKey: Self.pendingProtectionFailuresKey)
      return
    }
    do {
      pendingFailureStore.set(try JSONEncoder().encode(failures), forKey: Self.pendingProtectionFailuresKey)
    } catch {
      // Encoding a [String] cannot fail. A debug build stops here if that ever changes.
      assertionFailure("encoding the pending failure queue: \(error)")
    }
  }

  init(
    dbQueue: DatabaseQueue, directory: URL? = nil, pendingFailureStore: any KeyValueStorage = InMemoryStorage(),
    setProtection: @escaping @Sendable (URL) throws -> Void = StoreFileProtection
      .setCompleteUntilFirstUserAuthentication
  ) throws {
    self.dbQueue = dbQueue
    self.directory = directory
    self.pendingFailureStore = pendingFailureStore
    self.setProtection = setProtection
    try Self.migrator.migrate(dbQueue)
  }

  static var migrator: DatabaseMigrator {
    var migrator = DatabaseMigrator()
    migrator.registerMigration("v1") { db in
      try db.execute(
        sql: """
          CREATE TABLE sample (
              uuid TEXT PRIMARY KEY NOT NULL,
              type TEXT NOT NULL,
              startTime REAL NOT NULL,
              endTime REAL NOT NULL,
              valueNumber REAL,
              valueText TEXT,
              source TEXT NOT NULL,
              device TEXT,
              metadata TEXT NOT NULL,
              zone TEXT NOT NULL,
              day TEXT NOT NULL,
              month TEXT NOT NULL
          );
          CREATE INDEX sample_type_month ON sample(type, month);
          CREATE INDEX sample_type_day ON sample(type, day);
          CREATE INDEX sample_type_start ON sample(type, startTime);
          CREATE TABLE anchor (
              type TEXT PRIMARY KEY NOT NULL,
              data BLOB NOT NULL
          );
          CREATE TABLE dirty (
              type TEXT NOT NULL,
              day TEXT NOT NULL,
              fresh INTEGER NOT NULL DEFAULT 0,
              PRIMARY KEY (type, day)
          );
          CREATE TABLE dailyValue (
              type TEXT NOT NULL,
              day TEXT NOT NULL,
              value REAL NOT NULL,
              deepHours REAL,
              remHours REAL,
              source TEXT,
              PRIMARY KEY (type, day)
          );
          CREATE TABLE setting (
              settingKey TEXT PRIMARY KEY NOT NULL,
              settingValue TEXT NOT NULL
          );
          CREATE TABLE runRecord (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              startedAt REAL NOT NULL,
              triggerName TEXT NOT NULL,
              readOutcome TEXT NOT NULL,
              daysWritten INTEGER NOT NULL,
              daysFailed INTEGER NOT NULL,
              daysPending INTEGER NOT NULL,
              errors TEXT NOT NULL
          );
          """)
    }
    // Cycle Tracking Spec, Storage: one row per day holds both cycle types. SQL inlined on purpose: later code must never change what this migration does.
    migrator.registerMigration("v2-cycleDailyValue") { db in
      try db.execute(
        sql: """
          CREATE TABLE cycleDailyValue (
              day TEXT PRIMARY KEY NOT NULL,
              flow TEXT,
              periodStart INTEGER,
              spotting INTEGER
          );
          """)
    }
    // Respiratory Rate Spec, Storage: the day's minimum and maximum for the average-minimum-maximum types, null for every other type. SQL inlined on purpose: later code must never change what this migration does.
    migrator.registerMigration("v3-dailyValueMinMax") { db in
      try db.execute(
        sql: """
          ALTER TABLE dailyValue ADD COLUMN minValue REAL;
          ALTER TABLE dailyValue ADD COLUMN maxValue REAL;
          """)
    }
    // Run Detail Types Plan, Decision 5: the types a run committed changes for, as a JSON array of HealthType raw values; NULL when the read step never ran and on every row from before this migration. SQL inlined on purpose: later code must never change what this migration does.
    migrator.registerMigration("v4-runRecordTypes") { db in
      try db.execute(
        sql: """
          ALTER TABLE runRecord ADD COLUMN changedTypes TEXT;
          """)
    }
    // Workouts Spec, Storage: one row per workout sample, keyed by the sample's UUID, holding the totals `sample` has no column for. SQL inlined on purpose: later code must never change what this migration does.
    migrator.registerMigration("v5-workout") { db in
      try db.execute(
        sql: """
          CREATE TABLE workout (
              uuid TEXT PRIMARY KEY NOT NULL,
              durationSeconds REAL NOT NULL,
              activeEnergyJoules REAL,
              distanceMetres REAL,
              heartRateAverage REAL,
              heartRateMaximum REAL
          );
          """)
    }
    // Workout Effort Scores Spec, Storage: the user's effort rating and Apple's estimate for each workout, null when HealthKit has none. SQL inlined on purpose: later code must never change what this migration does.
    migrator.registerMigration("v6-workoutEffort") { db in
      try db.execute(
        sql: """
          ALTER TABLE workout ADD COLUMN effortScore REAL;
          ALTER TABLE workout ADD COLUMN estimatedEffortScore REAL;
          """)
    }
    return migrator
  }

  public func anchor(for type: HealthType) throws -> Data? {
    try dbQueue.read { db in
      try Data.fetchOne(db, sql: "SELECT data FROM anchor WHERE type = ?", arguments: [type.rawValue])
    }
  }

  // swiftlint:disable function_body_length - long by design; splitting it is a separate refactor
  /// One transaction (spec, Data flow step 1.2): new samples get their day once, deleted UUIDs lose their row, every touched (type, day) is marked dirty and not fresh, and the anchor is saved when there is one.
  public func applyChanges(_ changes: HealthChanges, for type: HealthType, fallbackTimeZone: TimeZone) throws {
    let metadataEncoder = JSONEncoder()
    metadataEncoder.outputFormatting = [.sortedKeys]
    try write { db in
      for sample in changes.added {
        // A workout's totals live in their own table, so a workout without them can't be stored (the read side would call the row corrupt).
        if sample.type == .workouts && sample.workout == nil {
          throw LocalStoreError.corruptRow("workout \(sample.uuid.uuidString) has no totals")
        }
        // A sleep sample can merge nights, so the wake days of its nights are collected from the stored samples before the write.
        let sleepWakeDays =
          sample.type == .sleep
          ? try Self.sleepWakeDaysAffected(db, uuid: sample.uuid, incoming: sample, fallbackTimeZone: fallbackTimeZone)
          : []
        let zone = DayAssigner.zone(for: sample, fallback: fallbackTimeZone)
        let sampleDay = DayKey(date: sample.start, timeZone: zone)
        // swiftlint:disable:next optional_data_string_conversion - our own JSONEncoder output is always valid UTF-8
        let metadata = String(decoding: try metadataEncoder.encode(sample.metadata), as: UTF8.self)
        var valueNumber: Double?
        var valueText: String?
        switch sample.value {
        case .quantity(let number): valueNumber = number
        case .category(let text): valueText = text
        }
        // On conflict the stored zone, day and month stay: a day is computed once (spec, Day assignment).
        try db.execute(
          sql: """
            INSERT INTO sample (uuid, type, startTime, endTime, valueNumber, valueText, source, device, metadata, zone, day, month)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(uuid) DO UPDATE SET
                startTime = excluded.startTime,
                endTime = excluded.endTime,
                valueNumber = excluded.valueNumber,
                valueText = excluded.valueText,
                source = excluded.source,
                device = excluded.device,
                metadata = excluded.metadata
            """,
          arguments: [
            sample.uuid.uuidString, sample.type.rawValue,
            sample.start.timeIntervalSince1970, sample.end.timeIntervalSince1970,
            valueNumber, valueText, sample.source, sample.device, metadata,
            zone.identifier, sampleDay.description, sampleDay.monthKey,
          ])
        if sample.type == .workouts, let totals = sample.workout {
          // A read that skipped the efforts leaves the stored scores alone (Workout Effort Scores Spec, Pre-sheet gate: "Skipped is not empty").
          let effortUpdate =
            totals.effortsRead
            ? """
            ,
                effortScore = excluded.effortScore,
                estimatedEffortScore = excluded.estimatedEffortScore
            """
            : ""
          try db.execute(
            sql: """
              INSERT INTO workout (
                  uuid, durationSeconds, activeEnergyJoules, distanceMetres, heartRateAverage, heartRateMaximum,
                  effortScore, estimatedEffortScore)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?)
              ON CONFLICT(uuid) DO UPDATE SET
                  durationSeconds = excluded.durationSeconds,
                  activeEnergyJoules = excluded.activeEnergyJoules,
                  distanceMetres = excluded.distanceMetres,
                  heartRateAverage = excluded.heartRateAverage,
                  heartRateMaximum = excluded.heartRateMaximum\(effortUpdate)
              """,
            arguments: [
              sample.uuid.uuidString, totals.duration, totals.activeEnergy, totals.distance,
              totals.heartRateAverage, totals.heartRateMaximum, totals.effortScore, totals.estimatedEffortScore,
            ])
        }
        try Self.markTouched(db, uuid: sample.uuid, fallbackTimeZone: fallbackTimeZone)
        try Self.markDirty(db, type: HealthType.sleep.rawValue, days: sleepWakeDays)
      }
      for uuid in changes.deletedUUIDs {
        let sleepWakeDays = try Self.sleepWakeDaysAffected(
          db, uuid: uuid, incoming: nil, fallbackTimeZone: fallbackTimeZone)
        try Self.markTouched(db, uuid: uuid, fallbackTimeZone: fallbackTimeZone)
        try db.execute(sql: "DELETE FROM sample WHERE uuid = ?", arguments: [uuid.uuidString])
        try db.execute(sql: "DELETE FROM workout WHERE uuid = ?", arguments: [uuid.uuidString])
        // The deletion can split a night, so the pieces' wake days are dirtied too.
        try Self.markDirty(db, type: HealthType.sleep.rawValue, days: sleepWakeDays)
      }
      if let anchor = changes.newAnchor {
        try db.execute(
          sql: "INSERT INTO anchor (type, data) VALUES (?, ?) ON CONFLICT(type) DO UPDATE SET data = excluded.data",
          arguments: [type.rawValue, anchor]
        )
      }
    }
  }
  // swiftlint:enable function_body_length

  /// Every day the half-open interval [start, end) overlaps in `zone`, stepping by calendar day. The start day is always included, so an end at or before the start gives the start day only.
  static func overlappedDays(start: Date, end: Date, zone: TimeZone) -> Set<DayKey> {
    var days: Set<DayKey> = []
    var current = DayKey(date: start, timeZone: zone)
    days.insert(current)
    // Stepping by DayKey.adding(days:) is calendar arithmetic, so a 23 or 25 hour day is still one step.
    while end > current.adding(days: 1).interval(in: zone).start {
      current = current.adding(days: 1)
      days.insert(current)
    }
    return days
  }

  /// Marks the stored day of a sample dirty and, for sleep and the nightly sample types (`HealthType.nightlySampleTypes`), its wake day too. For the types whose daily value comes from HealthKit's statistics query (`HealthType.usesStatisticsQuery`), which splits a sample across every day it overlaps, it marks every day the sample overlaps in its stored zone and in the query zone (`fallbackTimeZone`). Does nothing for an unknown UUID.
  static func markTouched(_ db: Database, uuid: UUID, fallbackTimeZone: TimeZone) throws {
    guard
      let row = try Row.fetchOne(
        db,
        sql: "SELECT type, day, zone, startTime, endTime FROM sample WHERE uuid = ?",
        arguments: [uuid.uuidString]
      )
    else { return }
    let typeRaw: String = row["type"]
    let storedDay: String = row["day"]
    try markDirty(db, type: typeRaw, day: storedDay)
    if typeRaw == HealthType.sleep.rawValue || nightlySampleTypeRawValues.contains(typeRaw) {
      let zoneIdentifier: String = row["zone"]
      let endTime: Double = row["endTime"]
      let zone = TimeZone(identifier: zoneIdentifier) ?? fallbackTimeZone
      let wakeDay = DayKey(date: Date(timeIntervalSince1970: endTime), timeZone: zone)
      try markDirty(db, type: typeRaw, day: wakeDay.description)
    }
    if statisticsTypeRawValues.contains(typeRaw) {
      let zoneIdentifier: String = row["zone"]
      let startTime: Double = row["startTime"]
      let endTime: Double = row["endTime"]
      let storedZone = TimeZone(identifier: zoneIdentifier) ?? fallbackTimeZone
      let start = Date(timeIntervalSince1970: startTime)
      let end = Date(timeIntervalSince1970: endTime)
      let days = overlappedDays(start: start, end: end, zone: storedZone).union(
        overlappedDays(start: start, end: end, zone: fallbackTimeZone))
      try markDirty(db, type: typeRaw, days: days)
    }
  }

  /// The types whose daily value is a HealthKit statistics query, which splits a sample across the days it overlaps.
  static let statisticsTypeRawValues: Set<String> = Set(
    HealthType.allCases.filter(\.usesStatisticsQuery).map(\.rawValue))

  /// The types whose one sample a night also counts on its wake day (`HealthType.nightlySampleTypes`).
  static let nightlySampleTypeRawValues: Set<String> = Set(HealthType.nightlySampleTypes.map(\.rawValue))

  /// Every stored sleep sample in whole nights around `from...to`: the range is widened by the night gap and then again around whatever that finds, until it stops growing. It ends on its own: the range only widens when a stored asleep sample reaches past it, and the store holds finitely many samples. There is deliberately no cap, because a capped search would return a truncated night as if it were complete.
  static func sleepSamples(_ db: Database, from seedStart: Date, to seedEnd: Date) throws -> [HealthSample] {
    let gap = SleepAggregator.nightGap
    var lower = seedStart.addingTimeInterval(-gap)
    var upper = seedEnd.addingTimeInterval(gap)
    while true {
      let samples = try Row.fetchAll(
        db,
        sql: "SELECT * FROM sample WHERE type = ? AND startTime <= ? AND endTime >= ? ORDER BY startTime, uuid",
        arguments: [HealthType.sleep.rawValue, upper.timeIntervalSince1970, lower.timeIntervalSince1970]
      ).map(Self.sample(from:))
      let asleep = samples.filter(SleepAggregator.isAsleep)
      let widenedLower = asleep.map(\.start).min().map { min(lower, $0.addingTimeInterval(-gap)) } ?? lower
      let widenedUpper = asleep.map(\.end).max().map { max(upper, $0.addingTimeInterval(gap)) } ?? upper
      if widenedLower == lower && widenedUpper == upper { return samples }
      lower = widenedLower
      upper = widenedUpper
    }
  }

  static func sleepWakeDaysAffected(_ db: Database, uuid: UUID, incoming: HealthSample?, fallbackTimeZone: TimeZone)
    throws -> Set<DayKey>
  {
    var rangeStart = incoming?.start
    var rangeEnd = incoming?.end
    if let row = try Row.fetchOne(
      db, sql: "SELECT type, startTime, endTime FROM sample WHERE uuid = ?", arguments: [uuid.uuidString])
    {
      let typeRaw: String = row["type"]
      guard typeRaw == HealthType.sleep.rawValue else { return [] }
      let startTime: Double = row["startTime"]
      let endTime: Double = row["endTime"]
      rangeStart = min(rangeStart ?? .distantFuture, Date(timeIntervalSince1970: startTime))
      rangeEnd = max(rangeEnd ?? .distantPast, Date(timeIntervalSince1970: endTime))
    }
    guard let rangeStart, let rangeEnd else { return [] }
    let stored = try sleepSamples(db, from: rangeStart, to: rangeEnd)
    return SleepAggregator.wakeDaysAffected(stored: stored, replacing: uuid, with: incoming, fallback: fallbackTimeZone)
  }

  static func markDirty(_ db: Database, type: String, days: Set<DayKey>) throws {
    for day in days { try markDirty(db, type: type, day: day.description) }
  }

  static func markDirty(_ db: Database, type: String, day: String) throws {
    try db.execute(
      sql: "INSERT INTO dirty (type, day, fresh) VALUES (?, ?, 0) ON CONFLICT(type, day) DO UPDATE SET fresh = 0",
      arguments: [type, day]
    )
  }

  public func dirtyEntries() throws -> [DirtyEntry] {
    try dbQueue.read { db in
      try Row.fetchAll(db, sql: "SELECT type, day, fresh FROM dirty ORDER BY day, type").map { row in
        let typeRaw: String = row["type"]
        let dayText: String = row["day"]
        guard let type = HealthType(rawValue: typeRaw), let day = DayKey(dayText) else {
          throw LocalStoreError.corruptRow("dirty \(typeRaw) \(dayText)")
        }
        return DirtyEntry(type: type, day: day, fresh: row["fresh"])
      }
    }
  }

  public func samples(type: HealthType, month monthKey: String) throws -> [HealthSample] {
    try dbQueue.read { db in
      try Row.fetchAll(
        db,
        sql: """
          \(Self.sampleSelect(for: type))
          WHERE sample.type = ? AND sample.month = ? ORDER BY sample.startTime, sample.uuid
          """,
        arguments: [type.rawValue, monthKey]
      ).map(Self.sample(from:))
    }
  }

  public func samples(type: HealthType, fromDay: DayKey, toDay: DayKey) throws -> [HealthSample] {
    try dbQueue.read { db in
      try Row.fetchAll(
        db,
        sql: """
          \(Self.sampleSelect(for: type))
          WHERE sample.type = ? AND sample.day >= ? AND sample.day <= ? ORDER BY sample.startTime, sample.uuid
          """,
        arguments: [type.rawValue, fromDay.description, toDay.description]
      ).map(Self.sample(from:))
    }
  }

  /// Workouts read the sample columns plus their totals; every other type keeps the plain select, so it pays nothing for the side table.
  private static func sampleSelect(for type: HealthType) -> String {
    type == .workouts ? sampleWithTotalsSelect : "SELECT sample.* FROM sample"
  }

  private static let sampleWithTotalsSelect = """
    SELECT sample.*, workout.durationSeconds, workout.activeEnergyJoules, workout.distanceMetres,
        workout.heartRateAverage, workout.heartRateMaximum, workout.effortScore, workout.estimatedEffortScore
    FROM sample LEFT JOIN workout USING (uuid)
    """

  /// The day's workouts with their totals, ordered by start time then UUID.
  public func workouts(day: DayKey) throws -> [HealthSample] {
    try samples(type: .workouts, fromDay: day, toDay: day)
  }

  /// Every stored workout starting in the half-open interval, with its stored day and totals. Same predicate as `sampleUUIDs`, so a workout whose recorded zone puts it on another date than the window's is still found.
  public func workoutTotals(startingIn interval: DateInterval) throws -> [UUID: StoredWorkout] {
    try dbQueue.read { db in
      let rows = try Row.fetchAll(
        db,
        sql: """
          \(Self.sampleWithTotalsSelect)
          WHERE sample.type = ? AND sample.startTime >= ? AND sample.startTime < ?
          """,
        arguments: [
          HealthType.workouts.rawValue, interval.start.timeIntervalSince1970, interval.end.timeIntervalSince1970,
        ])
      var found: [UUID: StoredWorkout] = [:]
      for row in rows {
        let sample = try Self.sample(from: row)
        let dayText: String = row["day"]
        guard let totals = sample.workout, let storedDay = DayKey(dayText) else {
          throw LocalStoreError.corruptRow("workout \(sample.uuid.uuidString)")
        }
        found[sample.uuid] = StoredWorkout(day: storedDay, totals: totals)
      }
      return found
    }
  }

  public func sampleUUIDs(type: HealthType, startingIn interval: DateInterval) throws -> Set<UUID> {
    try dbQueue.read { db in
      let texts = try String.fetchAll(
        db,
        sql: "SELECT uuid FROM sample WHERE type = ? AND startTime >= ? AND startTime < ?",
        arguments: [type.rawValue, interval.start.timeIntervalSince1970, interval.end.timeIntervalSince1970]
      )
      return Set(
        try texts.map { text in
          guard let uuid = UUID(uuidString: text) else { throw LocalStoreError.corruptRow("sample uuid \(text)") }
          return uuid
        })
    }
  }

  /// Start of the earliest stored sample of `types`; nil when the store has none.
  func earliestSampleStart(types: [HealthType]) throws -> Date? {
    let typeNames = types.map(\.rawValue)
    return try dbQueue.read { db in
      try Double.fetchOne(
        db,
        sql: "SELECT MIN(startTime) FROM sample WHERE type IN (\(databaseQuestionMarks(count: typeNames.count)))",
        arguments: StatementArguments(typeNames)
      ).map { Date(timeIntervalSince1970: $0) }
    }
  }

  static func sample(from row: Row) throws -> HealthSample {
    let uuidText: String = row["uuid"]
    let typeRaw: String = row["type"]
    guard let uuid = UUID(uuidString: uuidText), let type = HealthType(rawValue: typeRaw) else {
      throw LocalStoreError.corruptRow("sample \(uuidText)")
    }
    let valueNumber: Double? = row["valueNumber"]
    let valueText: String? = row["valueText"]
    let value: SampleValue
    if let valueNumber {
      value = .quantity(valueNumber)
    } else if let valueText {
      value = .category(valueText)
    } else {
      throw LocalStoreError.corruptRow("sample \(uuidText) has no value")
    }
    let metadataText: String = row["metadata"]
    let metadata = try JSONDecoder().decode([String: String].self, from: Data(metadataText.utf8))
    let startTime: Double = row["startTime"]
    let endTime: Double = row["endTime"]
    var workout: WorkoutTotals?
    // Only the workout reads join the totals columns; the plain reads carry none, so their workout stays nil.
    if row.hasColumn("durationSeconds") {
      let duration: Double? = row["durationSeconds"]
      if let duration {
        if type == .workouts {
          workout = WorkoutTotals(
            duration: duration, activeEnergy: row["activeEnergyJoules"], distance: row["distanceMetres"],
            heartRateAverage: row["heartRateAverage"], heartRateMaximum: row["heartRateMaximum"],
            effortScore: row["effortScore"], estimatedEffortScore: row["estimatedEffortScore"])
        }
      } else if type == .workouts {
        throw LocalStoreError.corruptRow("sample \(uuidText) has no workout totals")
      }
    }
    return HealthSample(
      uuid: uuid,
      type: type,
      start: Date(timeIntervalSince1970: startTime),
      end: Date(timeIntervalSince1970: endTime),
      value: value,
      source: row["source"],
      device: row["device"],
      metadata: metadata,
      timeZoneIdentifier: row["zone"],
      workout: workout
    )
  }
}
// swiftlint:enable type_body_length

/// A stored workout's day (the one its sample row was given on first import) and its totals.
public struct StoredWorkout: Equatable, Sendable {
  public let day: DayKey
  public let totals: WorkoutTotals

  public init(day: DayKey, totals: WorkoutTotals) {
    self.day = day
    self.totals = totals
  }
}
