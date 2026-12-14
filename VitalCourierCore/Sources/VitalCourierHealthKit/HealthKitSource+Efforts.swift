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

extension HealthKitSource {
  /// Picks each workout's rating and estimate from its readings: only workout-level readings count, and of several for the same identifier the latest `endDate` wins. The sample UUID step only keeps the choice stable between runs, so Verify never flips the stored value.
  static func workoutEfforts(from readings: [WorkoutEffortReading]) -> [UUID: WorkoutEfforts] {
    var efforts: [UUID: WorkoutEfforts] = [:]
    for (workout, group) in Dictionary(grouping: readings.filter(\.activityIsNil), by: \.workoutUUID) {
      func latest(_ identifier: HKQuantityTypeIdentifier) -> Double? {
        group.filter { $0.identifier == identifier }
          .max { ($0.endDate, $0.sampleUUID.uuidString) < ($1.endDate, $1.sampleUUID.uuidString) }?.value
      }
      let picked = WorkoutEfforts(
        effortScore: latest(.workoutEffortScore), estimatedEffortScore: latest(.estimatedWorkoutEffortScore))
      if picked.effortScore != nil || picked.estimatedEffortScore != nil { efforts[workout] = picked }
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
    to samples: [HealthSample], gateOpen: Bool, lookup: () async throws -> [WorkoutEffortReading]
  ) async throws -> [HealthSample] {
    guard samples.contains(where: { $0.type == .workouts }) else { return samples }
    var result = samples
    guard gateOpen else {
      for index in result.indices where result[index].type == .workouts { result[index].workout?.effortsRead = false }
      return result
    }
    let efforts = workoutEfforts(from: try await lookup())
    for index in result.indices where result[index].type == .workouts {
      let found = efforts[result[index].uuid]
      result[index].workout?.effortScore = found?.effortScore
      result[index].workout?.estimatedEffortScore = found?.estimatedEffortScore
      result[index].workout?.effortsRead = true
    }
    return result
  }

  /// Every effort reading tied to the workouts matching `predicate`, through one `HKWorkoutEffortRelationshipQueryDescriptor`.
  func effortReadings(forWorkoutsMatching predicate: NSPredicate) async throws -> [WorkoutEffortReading] {
    let descriptor = HKWorkoutEffortRelationshipQueryDescriptor(predicate: predicate, anchor: nil, option: .default)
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
