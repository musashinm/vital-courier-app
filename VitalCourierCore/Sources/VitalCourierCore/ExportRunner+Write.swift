import Foundation

/// How many days a run wrote, failed to write, and left pending.
struct DayCounts {
  var written = 0
  var failed = 0
  var pending = 0
}

extension ExportRunner {

  /// Marks every stored day for rewrite when a selected format hasn't been covered yet, then saves the selection as covered. Returns false when the marking failed: the run stops there and covered stays, so the next run retries. A format with no writer yet isn't in `formats`, so it is never recorded as covered.
  func reconcileCoveredFormats(_ formats: Set<ExportFormat>, types: [HealthType], errors: inout [String]) -> Bool {
    guard !formats.isEmpty else { return true }
    let covered = coveredExportFormats()
    if !formats.isSubset(of: covered) {
      do {
        try store.markAllForRewrite(types: types)
      } catch {
        errors.append("export formats: \(error)")
        return false
      }
    }
    if formats != covered { setCoveredExportFormats(formats) }
    return true
  }

  /// Rebuild all: marks every stored day of `types` dirty and stale.
  func markAllDirty(statisticsZone: TimeZone, types: [HealthType], errors: inout [String]) {
    do {
      try store.markAllDirty(statisticsZone: statisticsZone, types: types)
    } catch {
      errors.append("rebuild: \(error)")
    }
  }

  // swiftlint:disable function_body_length function_parameter_count - long by design; the run passes its once-read settings down
  /// Runs after Verify. A run that can query Health goes month by month, newest first: daily values for the month, then its files, so a cut-short run leaves whole months written (spec, Write as it goes). A run that can't query Health writes everything in one pass.
  func exportStep(
    types: [HealthType], readable: [HealthType], zone: TimeZone, queriesHealth: Bool, writesStaleJSON: Bool,
    formats: Set<ExportFormat>, errors: inout [String]
  ) async -> DayCounts {
    let entries: [DirtyEntry]
    do {
      entries = try dirtyEntries(of: types, month: nil)
    } catch {
      errors.append("write: \(error)")
      return DayCounts()
    }
    if entries.isEmpty { return DayCounts() }
    let daysByMonth = Dictionary(grouping: entries, by: { $0.day.monthKey }).mapValues { Set($0.map(\.day)).count }
    let allDaysCount = Set(entries.map(\.day)).count
    // Nothing to write (only a format without a writer is selected): the days stay dirty rather than clear with no files.
    if formats.isEmpty { return DayCounts(pending: allDaysCount) }
    // Read once, so the count, the keys and the list of one run come from one selection. Falling back to Automatic could export the wrong workouts, so a failed read fails the days and leaves every mark for the next run.
    let preferredWorkoutSource: String?
    do {
      preferredWorkoutSource = try store.workoutSourcePreference()
    } catch {
      errors.append("write: \(error)")
      return DayCounts(failed: allDaysCount)
    }
    let destination = destination()
    var readmeWritten = true
    if let destination {
      // README first, so a failure can't leave it missing with no dirty state to retry it: on failure the days are still written but no mark clears.
      do {
        try destination.write(Data(MarkdownWriter.readme(formats: formats).utf8), to: Self.readmePath)
      } catch {
        readmeWritten = false
        errors.append("readme: \(error)")
      }
    } else {
      errors.append("no folder picked")
    }
    let months: [String?] = queriesHealth ? daysByMonth.keys.sorted(by: >) : [nil]
    func dayCount(of month: String?) -> Int { month.flatMap { daysByMonth[$0] } ?? allDaysCount }
    var counts = DayCounts()
    var healthRefusedStatistics = false
    for (index, month) in months.enumerated() {
      if Task.isCancelled {
        counts.pending += months[index...].reduce(0) { $0 + dayCount(of: $1) }
        break
      }
      if queriesHealth && !healthRefusedStatistics {
        let finished = await dailyValuesStep(
          types: types, readable: readable, zone: zone, month: month,
          preferredWorkoutSource: preferredWorkoutSource, errors: &errors)
        healthRefusedStatistics = !finished
      }
      guard let destination else {
        counts.pending += dayCount(of: month)
        continue
      }
      let monthCounts = writeStep(
        types: types, zone: zone, month: month, writesStaleJSON: writesStaleJSON, formats: formats,
        readmeWritten: readmeWritten, preferredWorkoutSource: preferredWorkoutSource, destination: destination,
        errors: &errors)
      counts.written += monthCounts.written
      counts.failed += monthCounts.failed
      counts.pending += monthCounts.pending
    }
    return counts
  }

  // swiftlint:enable function_body_length function_parameter_count

  /// The dirty entries of the enabled types, optionally of one month (`YYYY-MM`) only.
  func dirtyEntries(of types: [HealthType], month: String?) throws -> [DirtyEntry] {
    let enabled = Set(types)
    return try store.dirtyEntries().filter { entry in
      enabled.contains(entry.type) && (month == nil || entry.day.monthKey == month)
    }
  }

  // swiftlint:disable cyclomatic_complexity function_body_length function_parameter_count - long by design; splitting it is a separate refactor
  /// Writes the files of the days in `month` (all days when nil) in the selected `formats` and clears the marks of the days it finished. A stale entry's month files (JSON and CSV) are written only when `writesStaleJSON` is set (Rebuild all). A format that is off writes nothing and counts as done.
  func writeStep(
    types: [HealthType], zone: TimeZone, month: String?, writesStaleJSON: Bool, formats: Set<ExportFormat>,
    readmeWritten: Bool, preferredWorkoutSource: String?, destination: any ExportDestination,
    errors: inout [String]
  ) -> DayCounts {
    let entries: [DirtyEntry]
    do {
      entries = try dirtyEntries(of: types, month: month)
    } catch {
      errors.append("write: \(error)")
      return DayCounts()
    }
    let entriesByDay = Dictionary(grouping: entries, by: \.day)
    let generatedAt = now()
    var progress = MonthFileProgress()
    var written = 0
    var failed = 0
    var pending = 0
    let days = entriesByDay.keys.sorted()
    for (index, day) in days.enumerated() {
      if Task.isCancelled {
        pending += days.count - index
        break
      }
      guard let dayEntries = entriesByDay[day] else {
        preconditionFailure("days holds only keys of entriesByDay")
      }
      var everyFileWritten = true
      for entry in dayEntries {
        writeMonthFiles(
          for: entry, monthKey: day.monthKey, formats: formats, writesStaleFiles: writesStaleJSON, zone: zone,
          generatedAt: generatedAt, destination: destination, progress: &progress, errors: &errors)
        let paths = [
          formats.contains(.json) ? Self.jsonPath(type: entry.type, monthKey: day.monthKey) : nil,
          formats.contains(.csv) ? Self.csvPath(type: entry.type, monthKey: day.monthKey) : nil,
        ]
        if (entry.fresh || writesStaleJSON) && paths.contains(where: { $0.map(progress.failed) ?? false }) {
          everyFileWritten = false
        }
      }
      guard dayEntries.allSatisfy(\.fresh) else {
        if everyFileWritten { pending += 1 } else { failed += 1 }
        continue
      }
      if formats.contains(.markdown) {
        do {
          // Stored cycle keys are kept whatever the switch says, so a note doesn't change with when it was last rewritten.
          let keptWorkouts = WorkoutDeduplicator.kept(
            from: try store.workouts(day: day), preferredSource: preferredWorkoutSource)
          let summary = DailySummary(
            day: day, values: try store.dailyValues(day: day), cycle: try store.cycleDay(day: day),
            workouts: keptWorkouts.compactMap { WorkoutNoteEntry(sample: $0, fallbackTimeZone: zone) })
          try destination.write(MarkdownWriter.note(for: summary), to: Self.notePath(day: day))
        } catch {
          everyFileWritten = false
          errors.append("note \(day): \(error)")
        }
      }
      guard everyFileWritten, readmeWritten else {
        failed += 1
        continue
      }
      do {
        // A mark that went stale again mid-run stays dirty: the day is pending, not written.
        if try store.clearDirty(day: day, types: dayEntries.map(\.type)) {
          written += 1
        } else {
          pending += 1
        }
      } catch {
        failed += 1
        errors.append("clear \(day): \(error)")
      }
    }
    return DayCounts(written: written, failed: failed, pending: pending)
  }
  // swiftlint:enable cyclomatic_complexity function_body_length function_parameter_count
}
