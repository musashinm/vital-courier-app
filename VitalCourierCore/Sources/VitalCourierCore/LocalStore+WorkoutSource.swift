import Foundation
import GRDB

extension LocalStore {
  static let workoutSourceSettingKey = "workoutSourcePreference"
  static let workoutEffortBackfillSettingKey = "workoutEffortBackfillDone"

  public func workoutEffortBackfillDone() throws -> Bool {
    try dbQueue.read { db in
      try String.fetchOne(
        db, sql: "SELECT settingValue FROM setting WHERE settingKey = ?",
        arguments: [Self.workoutEffortBackfillSettingKey]) != nil
    }
  }

  /// Dirties every stored workout day and records the backfill as done, in one transaction, so the marks are durable before the row exists. Throws `CancellationError` (and writes nothing) when the calling task is cancelled.
  public func completeWorkoutEffortBackfill() throws {
    try write { db in
      try Self.markEveryWorkoutDayDirty(db)
      // A run cancelled while this transaction waited or wrote must not leave the row: throwing rolls the marks back too, so the next app-open repeats the pass.
      try Task.checkCancellation()
      try db.execute(
        sql: "INSERT INTO setting (settingKey, settingValue) VALUES (?, '1') ON CONFLICT(settingKey) DO NOTHING",
        arguments: [Self.workoutEffortBackfillSettingKey])
    }
  }

  /// Dirties the stored day of every stored workout, whichever source the note keeps for it.
  static func markEveryWorkoutDayDirty(_ db: Database) throws {
    try db.execute(
      sql: """
        INSERT INTO dirty (type, day, fresh) SELECT DISTINCT type, day, 0 FROM sample WHERE type = ?
        ON CONFLICT(type, day) DO UPDATE SET fresh = 0
        """,
      arguments: [HealthType.workouts.rawValue])
  }

  public func workoutSourcePreference() throws -> String? {
    try dbQueue.read { db in
      try String.fetchOne(
        db, sql: "SELECT settingValue FROM setting WHERE settingKey = ?", arguments: [Self.workoutSourceSettingKey])
    }
  }

  public func setWorkoutSourcePreference(_ source: String?) throws {
    try write { db in
      let current = try String.fetchOne(
        db, sql: "SELECT settingValue FROM setting WHERE settingKey = ?", arguments: [Self.workoutSourceSettingKey])
      guard current != source else { return }
      if let source {
        try db.execute(
          sql:
            "INSERT INTO setting (settingKey, settingValue) VALUES (?, ?) ON CONFLICT(settingKey) DO UPDATE SET settingValue = excluded.settingValue",
          arguments: [Self.workoutSourceSettingKey, source]
        )
      } else {
        try db.execute(sql: "DELETE FROM setting WHERE settingKey = ?", arguments: [Self.workoutSourceSettingKey])
      }
      // The choice decides which source's workouts each day's note lists.
      try Self.markEveryWorkoutDayDirty(db)
    }
  }
}
