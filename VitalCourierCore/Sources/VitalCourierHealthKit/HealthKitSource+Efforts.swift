import Foundation
import HealthKit
import VitalCourierCore

/// One effort sample found through a workout's effort relationship, before the pick (Workout Effort Scores Spec, Reading).
struct WorkoutEffortReading: Equatable, Sendable {
  var workoutUUID: UUID
  /// True when the relationship names the workout itself, false when it names one of its activities.
  var activityIsNil: Bool
  var identifier: HKQuantityTypeIdentifier
  var value: Double
  var endDate: Date
  var sampleUUID: UUID
}

/// The two scores picked for one workout.
struct WorkoutEfforts: Equatable, Sendable {
  var effortScore: Double?
  var estimatedEffortScore: Double?
}

/// What the two effort queries returned for a batch: the `.mostRelevant` readings and the `.default` ones.
struct WorkoutEffortLookup: Equatable, Sendable {
  var mostRelevant: [WorkoutEffortReading]
  var all: [WorkoutEffortReading]
}

extension HealthKitSource {
  /// Picks each workout's rating and estimate. Only workout-level readings count. The rating is the pick over `mostRelevant`'s ratings (what HealthKit reports after a re-rating in Fitness), or over `all`'s ratings when `mostRelevant` has none. The estimate is the pick over `all`'s estimates. Of several readings for one identifier the latest `endDate` wins; the sample UUID step only keeps the choice stable between runs, so Verify never flips the stored value.
  static func workoutEfforts(mostRelevant: [WorkoutEffortReading], all: [WorkoutEffortReading]) -> [UUID:
    WorkoutEfforts]
  {
    func pick(_ readings: [WorkoutEffortReading], _ identifier: HKQuantityTypeIdentifier) -> [UUID: Double] {
      var picked: [UUID: Double] = [:]
      let workoutLevel = readings.filter { $0.activityIsNil && $0.identifier == identifier }
      for (workout, group) in Dictionary(grouping: workoutLevel, by: \.workoutUUID) {
        picked[workout] =
          group.max { ($0.endDate, $0.sampleUUID.uuidString) < ($1.endDate, $1.sampleUUID.uuidString) }?.value
      }
      return picked
    }
    let relevantRatings = pick(mostRelevant, .workoutEffortScore)
    let fallbackRatings = pick(all, .workoutEffortScore)
    let estimates = pick(all, .estimatedWorkoutEffortScore)
    var efforts: [UUID: WorkoutEfforts] = [:]
    for workout in Set(relevantRatings.keys).union(fallbackRatings.keys).union(estimates.keys) {
      efforts[workout] = WorkoutEfforts(
        effortScore: relevantRatings[workout] ?? fallbackRatings[workout], estimatedEffortScore: estimates[workout])
    }
    return efforts
  }

  /// The quantity's value in effort-score units, or nil for an identifier outside the two effort types or a quantity that isn't an effort score.
  static func effortValue(identifier: HKQuantityTypeIdentifier, quantity: HKQuantity) -> Double? {
    guard HealthKitMapping.workoutEffortIdentifiers.contains(identifier),
      quantity.is(compatibleWith: .appleEffortScore())
    else { return nil }
    return quantity.doubleValue(for: .appleEffortScore())
  }

  /// Turns one relationship's samples into readings, dropping anything that isn't an effort quantity sample.
  static func effortReadings(workoutUUID: UUID, activityIsNil: Bool, samples: [HKSample]?) -> [WorkoutEffortReading] {
    (samples ?? []).compactMap { $0 as? HKQuantitySample }.compactMap { sample in
      guard
        let value = effortValue(
          identifier: HKQuantityTypeIdentifier(rawValue: sample.quantityType.identifier), quantity: sample.quantity)
      else { return nil }
      return WorkoutEffortReading(
        workoutUUID: workoutUUID, activityIsNil: activityIsNil,
        identifier: HKQuantityTypeIdentifier(rawValue: sample.quantityType.identifier), value: value,
        endDate: sample.endDate, sampleUUID: sample.uuid)
    }
  }

  /// Fills each workout's two effort fields from one lookup for the whole batch. With the gate closed the workouts are marked `effortsRead == false` and nothing is looked up, so the store and Verify leave stored scores alone. A throwing lookup throws unchanged.
  static func attachingEfforts(
    to samples: [HealthSample], gateOpen: Bool, lookup: () async throws -> WorkoutEffortLookup
  ) async throws -> [HealthSample] {
    guard samples.contains(where: { $0.type == .workouts }) else { return samples }
    var result = samples
    guard gateOpen else {
      for index in result.indices where result[index].type == .workouts { result[index].workout?.effortsRead = false }
      return result
    }
    let found = try await lookup()
    let efforts = workoutEfforts(mostRelevant: found.mostRelevant, all: found.all)
    for index in result.indices where result[index].type == .workouts {
      let picked = efforts[result[index].uuid]
      result[index].workout?.effortScore = picked?.effortScore
      result[index].workout?.estimatedEffortScore = picked?.estimatedEffortScore
      result[index].workout?.effortsRead = true
    }
    return result
  }

  /// Both lookups for the workouts matching `predicate`. A throw from either query throws the whole lookup.
  func effortLookup(forWorkoutsMatching predicate: NSPredicate) async throws -> WorkoutEffortLookup {
    try await Self.combiningEffortQueries(
      mostRelevant: { try await effortReadings(forWorkoutsMatching: predicate, option: .mostRelevant) },
      all: { try await effortReadings(forWorkoutsMatching: predicate, option: .default) })
  }

  /// Runs the `.mostRelevant` query, then the `.default` one. A throw from either throws the whole lookup, so a failed second query is never read as "no estimate".
  static func combiningEffortQueries(
    mostRelevant: () async throws -> [WorkoutEffortReading], all: () async throws -> [WorkoutEffortReading]
  ) async throws -> WorkoutEffortLookup {
    let relevant = try await mostRelevant()
    return WorkoutEffortLookup(mostRelevant: relevant, all: try await all())
  }

  /// Every effort reading tied to the workouts matching `predicate`, through one `HKWorkoutEffortRelationshipQueryDescriptor` with the given option.
  private func effortReadings(
    forWorkoutsMatching predicate: NSPredicate, option: HKWorkoutEffortRelationshipQueryOptions
  ) async throws -> [WorkoutEffortReading] {
    let descriptor = HKWorkoutEffortRelationshipQueryDescriptor(predicate: predicate, anchor: nil, option: option)
    let result: HKWorkoutEffortRelationshipQueryDescriptor.Result
    do {
      result = try await descriptor.result(for: healthStore)
    } catch {
      throw Self.mapped(error)
    }
    return result.relationships.flatMap { relationship in
      Self.effortReadings(
        workoutUUID: relationship.workout.uuid, activityIsNil: relationship.activity == nil,
        samples: relationship.samples)
    }
  }
}
