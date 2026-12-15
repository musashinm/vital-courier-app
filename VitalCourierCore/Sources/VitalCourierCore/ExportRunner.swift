import Foundation

/// One run (spec, Data flow): read, verify, daily values, write.
public final class ExportRunner: Sendable {
  static let verifyWindow: TimeInterval = 30 * 24 * 60 * 60

  let store: LocalStore
  let health: any HealthSource
  let destination: @Sendable () -> (any ExportDestination)?
  let now: @Sendable () -> Date
  let timeZone: @Sendable () -> TimeZone
  let enabledTypes: @Sendable () -> [HealthType]
  /// The enabled types HealthKit has already been asked about. Only these are queried; the rest wait in the store (Exercise Minutes Spec, Launch read).
  let readableTypes: @Sendable () -> [HealthType]
  /// The formats to write, read once at the top of a run.
  let exportFormats: @Sendable () -> Set<ExportFormat>
  let coveredExportFormats: @Sendable () -> Set<ExportFormat>
  let setCoveredExportFormats: @Sendable (Set<ExportFormat>) -> Void
  let workoutEffortBackfillAllowed: @Sendable () -> Bool

  public init(
    store: LocalStore,
    health: any HealthSource,
    destination: @escaping @Sendable () -> (any ExportDestination)?,
    now: @escaping @Sendable () -> Date = { Date() },
    timeZone: @escaping @Sendable () -> TimeZone = { TimeZone.current },
    enabledTypes: @escaping @Sendable () -> [HealthType] = { HealthType.baseTypes },
    readableTypes: (@Sendable () -> [HealthType])? = nil,
    exportFormats: @escaping @Sendable () -> Set<ExportFormat> = { ExportFormat.defaultSelection },
    coveredExportFormats: @escaping @Sendable () -> Set<ExportFormat> = { ExportFormat.defaultSelection },
    setCoveredExportFormats: @escaping @Sendable (Set<ExportFormat>) -> Void = { _ in },
    workoutEffortBackfillAllowed: @escaping @Sendable () -> Bool = { false }
  ) {
    self.store = store
    self.health = health
    self.destination = destination
    self.now = now
    self.timeZone = timeZone
    self.enabledTypes = enabledTypes
    self.readableTypes = readableTypes ?? enabledTypes
    self.exportFormats = exportFormats
    self.coveredExportFormats = coveredExportFormats
    self.setCoveredExportFormats = setCoveredExportFormats
    self.workoutEffortBackfillAllowed = workoutEffortBackfillAllowed
  }

  // swiftlint:disable function_body_length - the run's steps share one once-read context; splitting it is a separate refactor
  /// `onReadCommitted` is called exactly once, right after the read step, whether it read, was skipped or failed. The HealthKit observer completion handler goes here, never after file writes.
  public func run(trigger: Trigger, options: RunOptions, onReadCommitted: @escaping @Sendable () -> Void) async
    -> RunOutcome
  {
    let startedAt = now()
    let zone = timeZone()
    // Read once, so the switch can't change mid-run between steps.
    let types = enabledTypes()
    let readable = readableTypes().filter(types.contains)
    // Read once, so a format turned on mid-run can't have marks cleared without its files.
    let formats = exportFormats().intersection(ExportFormat.writable)
    var errors: [String] = []
    // Types whose batch was committed by the read or Verify step; outer scope so both steps add to it.
    var committedTypes: Set<HealthType> = []
    var readStepRan = false
    var readOutcome = ReadOutcome.notRequested
    let formatsReconciled = reconcileCoveredFormats(formats, types: types, errors: &errors)
    // Rebuild all marks every stored day dirty first, so it works even while HealthKit is locked.
    if formatsReconciled && options.markAllDirty { markAllDirty(statisticsZone: zone, types: types, errors: &errors) }
    if formatsReconciled && options.read {
      if await health.isReadable() {
        readStepRan = true
        readOutcome = await readStep(types: readable, zone: zone, changedTypes: &committedTypes, errors: &errors)
      } else {
        readOutcome = .skippedLocked
      }
    }
    onReadCommitted()
    // HealthKit was readable for this run, even when one type's read failed part way.
    let healthWasReadable = readOutcome == .read || readOutcome == .failed
    if healthWasReadable {
      await verifyStep(
        scope: options.verify, types: readable, zone: zone, changedTypes: &committedTypes, errors: &errors)
      if readOutcome == .read && options.workoutEffortBackfill && readable.contains(.workouts)
        && workoutEffortBackfillAllowed() && !Task.isCancelled
      {
        await workoutEffortBackfillStep(zone: zone, changedTypes: &committedTypes, errors: &errors)
      }
    }
    // A run cancelled before committing anything never checked most types, so it can't claim "nothing new".
    let changedTypes = readStepRan && !(Task.isCancelled && committedTypes.isEmpty) ? Array(committedTypes) : nil
    var counts = DayCounts()
    if formatsReconciled {
      counts = await exportStep(
        types: types, readable: readable, zone: zone, queriesHealth: healthWasReadable,
        writesStaleJSON: options.markAllDirty, formats: formats, errors: &errors)
    }
    do {
      // Snapshot, history row and discard of the pending protection failures happen as one serialized drain.
      try store.drainPendingProtectionFailures { pendingFailures in
        errors.append(contentsOf: pendingFailures.map { RunRecord.fileProtectionErrorPrefix + $0 })
        return RunRecord(
          startedAt: startedAt,
          trigger: trigger.rawValue,
          readOutcome: readOutcome.rawValue,
          daysWritten: counts.written,
          daysFailed: counts.failed,
          daysPending: counts.pending,
          errors: errors,
          changedTypes: changedTypes
        )
      }
    } catch {
      errors.append("run history: \(error)")
    }
    return RunOutcome(
      readOutcome: readOutcome, daysWritten: counts.written, daysFailed: counts.failed, daysPending: counts.pending,
      errors: errors)
  }
  // swiftlint:enable function_body_length

  /// Entries of a type that isn't enabled are left alone, and so are entries outside `month` when one is given. Stored values never lag behind samples Verify added or removed. Returns false when HealthKit refused a statistics query, so the caller stops querying.
  func dailyValuesStep(
    types: [HealthType], readable: [HealthType], zone: TimeZone, month: String? = nil,
    preferredWorkoutSource: String?, errors: inout [String]
  ) async -> Bool {
    let dirtyEntries: [DirtyEntry]
    let preferredSleepSource: String?
    do {
      dirtyEntries = try self.dirtyEntries(of: types, month: month)
      preferredSleepSource = try store.sleepSourcePreference()
    } catch {
      errors.append("daily values: \(error)")
      return true
    }
    for entry in dirtyEntries {
      if Task.isCancelled { return true }
      // A statistics type HealthKit hasn't been asked about can't be queried yet; its day stays dirty for a later run.
      if entry.type.usesStatisticsQuery && !readable.contains(entry.type) {
        // An earlier run may have left this mark fresh after a failed write. Without this, writeStep would write the old stored value and clear the day's marks.
        do {
          try store.markNotFresh(type: entry.type, day: entry.day)
        } catch {
          errors.append("daily values \(entry.type.rawValue) \(entry.day) invalidate: \(error)")
        }
        continue
      }
      // Nothing relevant changed since this value was computed. A cut-short run resumes after the entries it finished.
      if entry.fresh { continue }
      do {
        if HealthType.cycleTypes.contains(entry.type) {
          try store.saveCycleDay(try cycleDayUpdate(for: entry), day: entry.day)
        } else {
          let value = try await dailyValue(
            for: entry, zone: zone, preferredSleepSource: preferredSleepSource,
            preferredWorkoutSource: preferredWorkoutSource)
          if Task.isCancelled { return true }
          try store.saveDailyValue(value, type: entry.type, day: entry.day)
        }
      } catch HealthSourceError.readRefused {
        return false
      } catch {
        errors.append("daily values \(entry.type.rawValue) \(entry.day): \(error)")
      }
    }
    return true
  }

  /// A cycle sample counts on its stored start day only (Cycle Tracking Spec, Day assignment).
  func cycleDayUpdate(for entry: DirtyEntry) throws -> CycleDayUpdate {
    let samples = try store.samples(type: entry.type, fromDay: entry.day, toDay: entry.day)
    return entry.type == .menstrualFlow
      ? CycleDayRule.flowUpdate(from: samples) : CycleDayRule.spottingUpdate(from: samples)
  }

  func dailyValue(
    for entry: DirtyEntry, zone: TimeZone, preferredSleepSource: String?, preferredWorkoutSource: String?
  ) async throws -> DailyValue? {
    switch entry.type {
    case .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
      .restingEnergy, .flightsClimbed, .standMinutes, .physicalEffort, .timeInDaylight, .walkingSpeed,
      .walkingStepLength, .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage,
      .heartRate,
      .heartRateVariability, .heartRateRecovery, .cardioFitness, .respiratoryRate, .bloodGlucose,
      .bloodOxygen:
      return try await health.dailyStatistic(for: entry.type, day: entry.day, timeZone: zone).map {
        DailyValue(value: $0.value, minimum: $0.minimum, maximum: $0.maximum)
      }
    case .weight, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex:
      // One sample per weigh-in: latest end wins (Body Fat, Lean Body Mass and BMI Spec).
      let latest = try store.samples(type: entry.type, fromDay: entry.day, toDay: entry.day).max { $0.end < $1.end }
      guard let latest, case .quantity(let value) = latest.value else { return nil }
      return DailyValue(value: value)
    case .wristTemperature, .breathingDisturbances:
      // A night's sample counts on the day it ends, like sleep, so it may be stored on the day before (VO2 Max, Walking Speed and Wrist Temperature Spec and Time in Daylight and Breathing Disturbances Spec, Day assignment).
      let latest = try store.samples(type: entry.type, fromDay: entry.day.adding(days: -1), toDay: entry.day)
        .filter { DayAssigner.wakeDay(for: $0, fallback: zone) == entry.day }
        .max { $0.end < $1.end }
      guard let latest, case .quantity(let value) = latest.value else { return nil }
      return DailyValue(value: value)
    case .sleep:
      // The day before through the day after, widened to whole nights: the night that wakes on this day may start the evening before, and a later segment may bridge into it.
      let samples = try store.sleepSamples(
        from: entry.day.adding(days: -1).interval(in: zone).start, to: entry.day.adding(days: 1).interval(in: zone).end)
      let nights = SleepAggregator.nights(from: samples, preferredSource: preferredSleepSource, fallback: zone)
      guard let night = nights[entry.day] else { return nil }
      return DailyValue(
        value: night.asleepHours, deepHours: night.deepHours, remHours: night.remHours, source: night.source)
    case .menstrualFlow, .spotting:
      // Never reached: cycle days go through cycleDayUpdate.
      return nil
    case .workouts:
      // The count of kept workouts, the same selection the note lists (Workouts Spec, Daily value).
      let kept = WorkoutDeduplicator.kept(
        from: try store.workouts(day: entry.day), preferredSource: preferredWorkoutSource)
      return kept.isEmpty ? nil : DailyValue(value: Double(kept.count))
    }
  }

  static let readmePath = "Vital Courier/README.md"

  static func jsonPath(type: HealthType, monthKey: String) -> String {
    "Vital Courier/json/\(type.folderName)/\(monthKey).json"
  }

  static func csvPath(type: HealthType, monthKey: String) -> String {
    "Vital Courier/csv/\(type.folderName)/\(monthKey).csv"
  }

  static func notePath(day: DayKey) -> String {
    "Vital Courier/daily/\(day).md"
  }
}
