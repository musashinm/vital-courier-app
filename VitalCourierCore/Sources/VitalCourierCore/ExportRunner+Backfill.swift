import Foundation

extension ExportRunner {
  /// Catches deletions HealthKit dropped before the app saw them, within the scope only.
  @discardableResult
  func verifyStep(
    scope: VerifyScope, types: [HealthType], zone: TimeZone, changedTypes: inout Set<HealthType>,
    errors: inout [String]
  ) async -> Bool {
    let end = now()
    let start: Date
    do {
      switch scope {
      case .none: return true
      case .last30Days: start = end.addingTimeInterval(-Self.verifyWindow)
      case .allDates:
        // Also reach back to the earliest local sample, so samples older than HealthKit's earliest (or all of them, when HealthKit is empty) are compared.
        let earliest = [try await health.earliestSampleDate(types: types), try store.earliestSampleStart(types: types)]
          .compactMap { $0 }.min()
        guard let earliest else { return true }
        start = earliest
      }
    } catch {
      errors.append("verify: \(error)")
      return false
    }
    let windows = Self.verifyWindows(from: start, to: end, splitByMonth: scope == .allDates, zone: zone)
    var completed = true
    for type in types {
      for window in windows {
        // Between windows, so a cancelled run stops without loading another month.
        if Task.isCancelled { return false }
        do {
          let remote = try await health.samples(for: type, in: window)
          // A cancel during the fetch must not still commit this window's diff.
          if Task.isCancelled { return false }
          let remoteUUIDs = Set(remote.map(\.uuid))
          let localUUIDs = try store.sampleUUIDs(type: type, startingIn: window)
          let missing = remote.filter { !localUUIDs.contains($0.uuid) }
          let removed = localUUIDs.subtracting(remoteUUIDs)
          // Totals can arrive after the workout, so a stored workout whose totals differ from the fresh read is updated too (Workouts Spec, Verify and changed totals).
          var changed: [HealthSample] = []
          if type == .workouts {
            let stored = try store.workoutTotals(startingIn: window)
            changed = remote.filter { stored[$0.uuid]?.totals.isChanged(by: $0.workout) ?? false }
          }
          if missing.isEmpty && removed.isEmpty && changed.isEmpty { continue }
          try store.applyChanges(
            HealthChanges(added: missing + changed, deletedUUIDs: Array(removed)), for: type, fallbackTimeZone: zone)
          changedTypes.insert(type)
        } catch {
          errors.append("verify \(type.rawValue): \(error)")
          completed = false
        }
      }
    }
    return completed && !Task.isCancelled
  }

  /// One window, or one per local calendar month for a years-long history, so no query loads it all at once. Windows are half-open on the start time and contiguous, so each sample is compared once. Boundaries come from the calendar, never from adding a month to `start`.
  private static func verifyWindows(from start: Date, to end: Date, splitByMonth: Bool, zone: TimeZone)
    -> [DateInterval]
  {
    guard splitByMonth else { return [DateInterval(start: start, end: end)] }
    let calendar = DayKey.calendar(in: zone)
    var windows: [DateInterval] = []
    var windowStart = start
    while windowStart < end {
      guard let monthStart = calendar.dateInterval(of: .month, for: windowStart)?.start,
        let nextMonthStart = calendar.date(byAdding: .month, value: 1, to: monthStart),
        nextMonthStart < end
      else {
        windows.append(DateInterval(start: windowStart, end: end))
        break
      }
      windows.append(DateInterval(start: windowStart, end: nextMonthStart))
      windowStart = nextMonthStart
    }
    return windows
  }

  /// The one-time effort backfill (Workout Effort Scores Spec, Backfill and file rewrite): an all-dates Verify of workouts alone, then the rewrite marks and the done row in one transaction. Any failure leaves the row unset, so the next app-open repeats it.
  func workoutEffortBackfillStep(zone: TimeZone, changedTypes: inout Set<HealthType>, errors: inout [String]) async {
    do {
      // Reread here, never trusted from the options: a queued request keeps the options it was created with.
      if try store.workoutEffortBackfillDone() { return }
    } catch {
      errors.append("effort backfill: \(error)")
      return
    }
    let completed = await verifyStep(
      scope: .allDates, types: [.workouts], zone: zone, changedTypes: &changedTypes, errors: &errors)
    guard completed, !Task.isCancelled else { return }
    do {
      try store.completeWorkoutEffortBackfill()
    } catch is CancellationError {
      // A cancelled run stops quietly, like every other cancel point in the runner; the row stays unset.
    } catch {
      errors.append("effort backfill: \(error)")
    }
  }
}
