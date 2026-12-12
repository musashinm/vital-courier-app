import Foundation

/// Picks the workouts the daily note keeps (spec, Duplicates). JSON and CSV keep every workout; the note keeps one source per group of overlapping workouts.
public enum WorkoutDeduplicator {
  /// Two workouts from different sources overlap when they intersect for at least this share of the shorter one.
  public static let minimumOverlapOfShorter = 0.5

  /// `workouts` is one start day's workouts. Returns the kept ones sorted by `(start, uuid.uuidString)`.
  public static func kept(from workouts: [HealthSample], preferredSource: String?) -> [HealthSample] {
    var keptWorkouts: [HealthSample] = []
    for group in overlapGroups(in: workouts) {
      if group.count == 1 {
        keptWorkouts.append(contentsOf: group)
      } else {
        keptWorkouts.append(contentsOf: winningWorkouts(in: group, preferredSource: preferredSource))
      }
    }
    return keptWorkouts.sorted { lhs, rhs in
      lhs.start != rhs.start ? lhs.start < rhs.start : lhs.uuid.uuidString < rhs.uuid.uuidString
    }
  }

  private static func overlap(_ lhs: HealthSample, _ rhs: HealthSample) -> Bool {
    guard lhs.source != rhs.source, lhs.end > lhs.start, rhs.end > rhs.start else { return false }
    let shared = min(lhs.end, rhs.end).timeIntervalSince(max(lhs.start, rhs.start))
    let shorter = min(lhs.end.timeIntervalSince(lhs.start), rhs.end.timeIntervalSince(rhs.start))
    return shared > 0 && shared >= minimumOverlapOfShorter * shorter
  }

  /// Connected components of the overlap relation, found with a breadth-first walk over the input indices.
  private static func overlapGroups(in workouts: [HealthSample]) -> [[HealthSample]] {
    var visited = Set<Int>()
    var groups: [[HealthSample]] = []
    for startIndex in workouts.indices where !visited.contains(startIndex) {
      visited.insert(startIndex)
      var queue = [startIndex]
      var members: [HealthSample] = []
      while let index = queue.popLast() {
        members.append(workouts[index])
        for other in workouts.indices where !visited.contains(other) && overlap(workouts[index], workouts[other]) {
          visited.insert(other)
          queue.append(other)
        }
      }
      groups.append(members)
    }
    return groups
  }

  private static func winningWorkouts(in group: [HealthSample], preferredSource: String?) -> [HealthSample] {
    let sources = Set(group.map(\.source))
    let winner: String
    if let preferredSource, sources.contains(preferredSource) {
      winner = preferredSource
    } else {
      let watchSources = Set(group.filter { $0.device?.contains("Watch") == true }.map(\.source))
      let candidates = watchSources.isEmpty ? sources : watchSources
      var totals: [String: Double] = [:]
      for workout in group where candidates.contains(workout.source) {
        totals[workout.source, default: 0] += workout.workout?.duration ?? 0
      }
      // The longest total duration wins; a tie goes to the alphabetically first source.
      winner =
        candidates.min { lhs, rhs in
          let lhsTotal = totals[lhs] ?? 0
          let rhsTotal = totals[rhs] ?? 0
          return lhsTotal != rhsTotal ? lhsTotal > rhsTotal : lhs < rhs
        } ?? ""
    }
    return group.filter { $0.source == winner }
  }
}
