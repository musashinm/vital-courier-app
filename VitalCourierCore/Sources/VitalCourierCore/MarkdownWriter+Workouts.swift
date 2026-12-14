import Foundation

/// One kept workout as the note lists it. `activity` is the exported name (`running`, `unknown(9999)`).
public struct WorkoutNoteEntry: Equatable, Sendable {
  public var start: Date
  /// The zone the start time is printed in: the sample's own, or the run's when it has none.
  public var timeZone: TimeZone
  public var activity: String
  public var totals: WorkoutTotals

  public init(start: Date, timeZone: TimeZone, activity: String, totals: WorkoutTotals) {
    self.start = start
    self.timeZone = timeZone
    self.activity = activity
    self.totals = totals
  }

  /// Nil unless `sample` is a workout with a category value and totals.
  public init?(sample: HealthSample, fallbackTimeZone: TimeZone) {
    guard sample.type == .workouts, case .category(let activity) = sample.value, let totals = sample.workout else {
      return nil
    }
    self.init(
      start: sample.start, timeZone: DayAssigner.zone(for: sample, fallback: fallbackTimeZone), activity: activity,
      totals: totals)
  }
}

extension MarkdownWriter {
  /// Joules per kilocalorie.
  private static let joulesPerKilocalorie = 4184.0

  /// Count, minutes and kilocalories of the kept workouts, right after the distance lines. Kept out of `note(for:)` so its body stays within SwiftLint's length limit (Workouts Spec, Output).
  static func appendWorkoutLines(for summary: DailySummary, to lines: inout [String]) {
    guard !summary.workouts.isEmpty else { return }
    lines.append("vc_workouts: \(summary.workouts.count)")
    // Truncated after the sum, so the total can be one more than the sum of the body's whole-minute lines.
    let totalSeconds = summary.workouts.reduce(0) { $0 + $1.totals.duration }
    lines.append("vc_workout_minutes: \(Int((totalSeconds / 60).rounded(.towardZero)))")
    let energies = summary.workouts.compactMap(\.totals.activeEnergy)
    if !energies.isEmpty {
      lines.append("vc_workout_kcal: \(noDecimals(energies.reduce(0, +) / joulesPerKilocalorie))")
    }
  }

  /// The `## Workouts` list after the closing `---`. For reading only: the frontmatter and the JSON stay the contract.
  static func appendWorkoutBody(for summary: DailySummary, to lines: inout [String]) {
    guard !summary.workouts.isEmpty else { return }
    lines.append(contentsOf: ["", "## Workouts", ""])
    for entry in summary.workouts { lines.append(workoutLine(for: entry)) }
  }

  private static func workoutLine(for entry: WorkoutNoteEntry) -> String {
    let totals = entry.totals
    var line = "- \(clockText(entry.start, in: entry.timeZone)) \(WorkoutActivityName.displayName(for: entry.activity))"
    line += ", \(Int((totals.duration / 60).rounded(.towardZero))) min"
    if let metres = totals.distance {
      line += entry.activity == "swimming" ? ", \(noDecimals(metres)) m" : ", \(twoDecimals(metres / 1000)) km"
    }
    if let joules = totals.activeEnergy { line += ", \(noDecimals(joules / joulesPerKilocalorie)) kcal" }
    if let perSecond = totals.heartRateAverage { line += ", avg \(noDecimals(perSecond * 60)) bpm" }
    if let perSecond = totals.heartRateMaximum { line += ", max \(noDecimals(perSecond * 60)) bpm" }
    if let rating = totals.effortScore {
      line += ", effort \(noDecimals(rating))"
    } else if let estimate = totals.estimatedEffortScore {
      line += ", effort \(noDecimals(estimate)) (estimated)"
    }
    return line
  }

  private static func clockText(_ date: Date, in timeZone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = posixLocale
    formatter.timeZone = timeZone
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
  }
}
