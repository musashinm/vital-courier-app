import Foundation
import HealthKit
import Testing
import VitalCourierCore

@testable import VitalCourierHealthKit

@Suite struct HealthKitSourceTests {
  @Test func aLockedDatabaseIsARefusedRead() {
    let mapped = HealthKitSource.mapped(HKError(.errorDatabaseInaccessible))

    #expect(mapped as? HealthSourceError == .readRefused)
  }

  @Test func otherErrorsPassThroughUnchanged() {
    let mapped = HealthKitSource.mapped(HKError(.errorAuthorizationDenied))

    #expect((mapped as? HKError)?.code == .errorAuthorizationDenied)
  }

  @Test func aFullBatchMeansThereMayBeMore() {
    #expect(HealthKitSource.hasMore(addedCount: 2_000, deletedCount: 0))
    #expect(HealthKitSource.hasMore(addedCount: 1_500, deletedCount: 500))
    #expect(!HealthKitSource.hasMore(addedCount: 1_999, deletedCount: 0))
    #expect(!HealthKitSource.hasMore(addedCount: 0, deletedCount: 0))
  }

  @Test func aSumAggregationAsksForACumulativeSumAndAnAverageForADiscreteAverage() {
    #expect(HealthKitSource.statisticsOptions(for: .sum) == .cumulativeSum)
    #expect(HealthKitSource.statisticsOptions(for: .average) == .discreteAverage)
  }

  @Test func theAggregationPicksWhichQuantitiesAreRead() {
    let sum = HKQuantity(unit: .minute(), doubleValue: 34)
    let average = HKQuantity(unit: .minute(), doubleValue: 1)
    let minimum = HKQuantity(unit: .minute(), doubleValue: 0.5)
    let maximum = HKQuantity(unit: .minute(), doubleValue: 2)

    let exercise = HealthKitSource.chosenQuantities(
      for: HealthType.exerciseMinutes.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(exercise.value == sum)
    #expect(exercise.minimum == nil)
    #expect(exercise.maximum == nil)

    #expect(
      HealthKitSource.chosenQuantities(
        for: HealthType.steps.statisticsAggregation!, sum: sum, average: average, minimum: minimum, maximum: maximum
      ).value == sum)

    let activeEnergy = HealthKitSource.chosenQuantities(
      for: HealthType.activeEnergy.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(activeEnergy.value == sum)
    #expect(activeEnergy.minimum == nil)
    #expect(activeEnergy.maximum == nil)

    let distance = HealthKitSource.chosenQuantities(
      for: HealthType.walkingRunningDistance.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(distance.value == sum)
    #expect(distance.minimum == nil)
    #expect(distance.maximum == nil)

    let cycling = HealthKitSource.chosenQuantities(
      for: HealthType.cyclingDistance.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(cycling.value == sum)
    #expect(cycling.minimum == nil)
    #expect(cycling.maximum == nil)

    let swimming = HealthKitSource.chosenQuantities(
      for: HealthType.swimmingDistance.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(swimming.value == sum)
    #expect(swimming.minimum == nil)
    #expect(swimming.maximum == nil)

    let heartRateRecovery = HealthKitSource.chosenQuantities(
      for: HealthType.heartRateRecovery.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(heartRateRecovery.value == average)
    #expect(heartRateRecovery.minimum == nil)
    #expect(heartRateRecovery.maximum == nil)

    let restingEnergy = HealthKitSource.chosenQuantities(
      for: HealthType.restingEnergy.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(restingEnergy.value == sum)
    #expect(restingEnergy.minimum == nil)
    #expect(restingEnergy.maximum == nil)

    let flights = HealthKitSource.chosenQuantities(
      for: HealthType.flightsClimbed.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(flights.value == sum)
    #expect(flights.minimum == nil)
    #expect(flights.maximum == nil)

    let stand = HealthKitSource.chosenQuantities(
      for: HealthType.standMinutes.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(stand.value == sum)
    #expect(stand.minimum == nil)
    #expect(stand.maximum == nil)

    let daylight = HealthKitSource.chosenQuantities(
      for: HealthType.timeInDaylight.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(daylight.value == sum)
    #expect(daylight.minimum == nil)
    #expect(daylight.maximum == nil)

    let variability = HealthKitSource.chosenQuantities(
      for: HealthType.heartRateVariability.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(variability.value == average)
    #expect(variability.minimum == minimum)
    #expect(variability.maximum == maximum)

    let effort = HealthKitSource.chosenQuantities(
      for: HealthType.physicalEffort.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(effort.value == average)
    #expect(effort.minimum == minimum)
    #expect(effort.maximum == maximum)

    let restingHeartRate = HealthKitSource.chosenQuantities(
      for: HealthType.restingHeartRate.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(restingHeartRate.value == average)
    #expect(restingHeartRate.minimum == nil)
    #expect(restingHeartRate.maximum == nil)

    let cardioFitness = HealthKitSource.chosenQuantities(
      for: HealthType.cardioFitness.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(cardioFitness.value == average)
    #expect(cardioFitness.minimum == nil)
    #expect(cardioFitness.maximum == nil)

    let walkingSpeed = HealthKitSource.chosenQuantities(
      for: HealthType.walkingSpeed.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(walkingSpeed.value == average)
    #expect(walkingSpeed.minimum == nil)
    #expect(walkingSpeed.maximum == nil)

    let walkingStepLength = HealthKitSource.chosenQuantities(
      for: HealthType.walkingStepLength.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(walkingStepLength.value == average)
    #expect(walkingStepLength.minimum == nil)
    #expect(walkingStepLength.maximum == nil)

    let walkingAsymmetry = HealthKitSource.chosenQuantities(
      for: HealthType.walkingAsymmetry.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(walkingAsymmetry.value == average)
    #expect(walkingAsymmetry.minimum == nil)
    #expect(walkingAsymmetry.maximum == nil)

    let doubleSupportTime = HealthKitSource.chosenQuantities(
      for: HealthType.doubleSupportTime.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(doubleSupportTime.value == average)
    #expect(doubleSupportTime.minimum == nil)
    #expect(doubleSupportTime.maximum == nil)

    let walkingHeartRate = HealthKitSource.chosenQuantities(
      for: HealthType.walkingHeartRateAverage.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(walkingHeartRate.value == average)
    #expect(walkingHeartRate.minimum == nil)
    #expect(walkingHeartRate.maximum == nil)

    let heartRate = HealthKitSource.chosenQuantities(
      for: HealthType.heartRate.statisticsAggregation!, sum: sum, average: average, minimum: minimum, maximum: maximum)
    #expect(heartRate.value == average)
    #expect(heartRate.minimum == minimum)
    #expect(heartRate.maximum == maximum)

    let respiratory = HealthKitSource.chosenQuantities(
      for: HealthType.respiratoryRate.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(respiratory.value == average)
    #expect(respiratory.minimum == minimum)
    #expect(respiratory.maximum == maximum)

    let glucose = HealthKitSource.chosenQuantities(
      for: HealthType.bloodGlucose.statisticsAggregation!, sum: sum, average: average, minimum: minimum,
      maximum: maximum)
    #expect(glucose.value == average)
    #expect(glucose.minimum == minimum)
    #expect(glucose.maximum == maximum)

    let bloodOxygen = HealthKitSource.chosenQuantities(
      for: HealthType.bloodOxygen.statisticsAggregation!, sum: sum, average: average, minimum: minimum, maximum: maximum
    )
    #expect(bloodOxygen.value == average)
    #expect(bloodOxygen.minimum == minimum)
    #expect(bloodOxygen.maximum == maximum)

    let empty = HealthKitSource.chosenQuantities(
      for: .averageMinMax, sum: nil, average: nil, minimum: nil, maximum: nil)
    #expect(empty.value == nil)
    #expect(empty.minimum == nil)
    #expect(empty.maximum == nil)
  }

  @Test func anAverageMinMaxAggregationAsksForAllThreeDiscreteOptions() {
    #expect(HealthKitSource.statisticsOptions(for: .averageMinMax) == [.discreteAverage, .discreteMin, .discreteMax])
  }

  @Test func workoutTotalsSumEveryDistanceType() throws {
    let totals = HealthKitSource.workoutTotals(
      duration: 1800,
      sumQuantities: [
        .distanceSwimming: HKQuantity(unit: .meter(), doubleValue: 750),
        .distanceRowing: HKQuantity(unit: .meterUnit(with: .kilo), doubleValue: 2),
      ],
      activeEnergy: HKQuantity(unit: .kilocalorie(), doubleValue: 512),
      heartRateAverage: HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 152),
      heartRateMaximum: HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 171))

    #expect(totals.duration == 1800)
    #expect(totals.distance == 2750)
    let activeEnergy = try #require(totals.activeEnergy)
    let heartRateAverage = try #require(totals.heartRateAverage)
    let heartRateMaximum = try #require(totals.heartRateMaximum)
    #expect(abs(activeEnergy - 2_142_208) < 0.5)
    #expect(abs(heartRateAverage - 152.0 / 60) < 1e-9)
    #expect(abs(heartRateMaximum - 171.0 / 60) < 1e-9)
  }

  @Test func workoutTotalsIgnoreOtherLengthsAndWrongUnits() {
    let totals = HealthKitSource.workoutTotals(
      duration: 600,
      sumQuantities: [
        .sixMinuteWalkTestDistance: HKQuantity(unit: .meter(), doubleValue: 500),
        .distanceCycling: HKQuantity(unit: .count(), doubleValue: 3),
      ],
      activeEnergy: nil, heartRateAverage: nil, heartRateMaximum: nil)

    #expect(totals.distance == nil)
  }

  @Test func workoutTotalsAreNilWhenHealthHasNoStatistics() {
    let totals = HealthKitSource.workoutTotals(
      duration: 1800, sumQuantities: [:], activeEnergy: nil, heartRateAverage: nil, heartRateMaximum: nil)

    #expect(totals == WorkoutTotals(duration: 1800))
  }

  @Test func workoutTotalsDropIncompatibleEnergyAndHeartRateUnits() {
    let totals = HealthKitSource.workoutTotals(
      duration: 60,
      sumQuantities: [:],
      activeEnergy: HKQuantity(unit: .meter(), doubleValue: 1),
      heartRateAverage: HKQuantity(unit: .count(), doubleValue: 5),
      heartRateMaximum: HKQuantity(unit: .count(), doubleValue: 5))

    #expect(totals.activeEnergy == nil)
    #expect(totals.heartRateAverage == nil)
    #expect(totals.heartRateMaximum == nil)
  }

  // MARK: Workout efforts

  private static let effortType = HKQuantityTypeIdentifier.workoutEffortScore
  private static let estimateType = HKQuantityTypeIdentifier.estimatedWorkoutEffortScore

  private static func reading(
    _ workout: UUID, _ identifier: HKQuantityTypeIdentifier, _ value: Double, end: String,
    activityIsNil: Bool = true, sample: UUID = UUID()
  ) -> WorkoutEffortReading {
    WorkoutEffortReading(
      workoutUUID: workout, activityIsNil: activityIsNil, identifier: identifier, value: value,
      endDate: try! Date(end, strategy: .iso8601), sampleUUID: sample)
  }

  private static func efforts(all: [WorkoutEffortReading]) -> [UUID: WorkoutEfforts] {
    HealthKitSource.workoutEfforts(mostRelevant: [], all: all)
  }

  private static func workoutSample(_ uuid: UUID = UUID()) -> HealthSample {
    let start = try! Date("2026-09-27T10:00:00Z", strategy: .iso8601)
    return HealthSample(
      uuid: uuid, type: .workouts, start: start, end: start, value: .category("running"), source: "Watch",
      device: nil, metadata: [:], timeZoneIdentifier: nil, workout: WorkoutTotals(duration: 1800))
  }

  @Test func aRatingAndAnEstimateBothFillIn() {
    let workout = UUID()
    let efforts = Self.efforts(all: [
      Self.reading(workout, Self.effortType, 7, end: "2026-09-27T10:30:00Z"),
      Self.reading(workout, Self.estimateType, 5, end: "2026-09-27T10:30:00Z"),
    ])
    #expect(efforts[workout] == WorkoutEfforts(effortScore: 7, estimatedEffortScore: 5))
  }

  @Test func onlyAnEstimateFillsOnlyTheEstimate() {
    let workout = UUID()
    let efforts = Self.efforts(all: [
      Self.reading(workout, Self.estimateType, 5, end: "2026-09-27T10:30:00Z")
    ])
    #expect(efforts[workout] == WorkoutEfforts(effortScore: nil, estimatedEffortScore: 5))
  }

  @Test func anActivityLevelReadingIsIgnored() {
    let workout = UUID()
    let efforts = Self.efforts(all: [
      Self.reading(workout, Self.effortType, 7, end: "2026-09-27T10:30:00Z", activityIsNil: false)
    ])
    #expect(efforts[workout] == nil || efforts[workout] == WorkoutEfforts(effortScore: nil, estimatedEffortScore: nil))
  }

  @Test func readingsFromSeveralRelationshipEntriesForOneWorkoutAreAllConsidered() {
    let workout = UUID()
    let efforts = Self.efforts(all: [
      Self.reading(workout, Self.effortType, 4, end: "2026-09-27T10:30:00Z"),
      Self.reading(workout, Self.effortType, 8, end: "2026-09-27T11:30:00Z"),
    ])
    #expect(efforts[workout]?.effortScore == 8)
  }

  @Test func twoRatingsPickTheLatestEndThenTheLargerUUID() {
    let workout = UUID()
    let smaller = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let larger = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let different = [
      Self.reading(workout, Self.effortType, 4, end: "2026-09-27T10:30:00Z", sample: larger),
      Self.reading(workout, Self.effortType, 9, end: "2026-09-27T10:45:00Z", sample: smaller),
    ]
    #expect(Self.efforts(all: different)[workout]?.effortScore == 9)
    #expect(Self.efforts(all: different.reversed())[workout]?.effortScore == 9)

    let equal = [
      Self.reading(workout, Self.effortType, 3, end: "2026-09-27T10:30:00Z", sample: smaller),
      Self.reading(workout, Self.effortType, 6, end: "2026-09-27T10:30:00Z", sample: larger),
    ]
    #expect(Self.efforts(all: equal)[workout]?.effortScore == 6)
    #expect(Self.efforts(all: equal.reversed())[workout]?.effortScore == 6)
  }

  @Test func twoEstimatesPickTheSameWay() {
    let workout = UUID()
    let smaller = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let larger = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let readings = [
      Self.reading(workout, Self.estimateType, 2, end: "2026-09-27T10:30:00Z", sample: smaller),
      Self.reading(workout, Self.estimateType, 5, end: "2026-09-27T10:30:00Z", sample: larger),
      Self.reading(workout, Self.estimateType, 1, end: "2026-09-27T10:00:00Z"),
    ]
    #expect(Self.efforts(all: readings)[workout]?.estimatedEffortScore == 5)
    #expect(Self.efforts(all: readings.reversed())[workout]?.estimatedEffortScore == 5)
  }

  @Test func anUnknownIdentifierIsIgnored() {
    let workout = UUID()
    let efforts = Self.efforts(all: [
      Self.reading(workout, .heartRate, 120, end: "2026-09-27T10:30:00Z")
    ])
    #expect(efforts[workout] == nil || efforts[workout] == WorkoutEfforts(effortScore: nil, estimatedEffortScore: nil))
  }

  @Test func noReadingsGiveNoEntry() {
    #expect(Self.efforts(all: []).isEmpty)
  }

  @Test func aMostRelevantRatingBeatsAnAllRatingThatWinsTheOldTieBreak() {
    let workout = UUID()
    let smaller = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let larger = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let end = "2026-09-27T10:30:00Z"
    let mostRelevant = [Self.reading(workout, Self.effortType, 3, end: end, sample: smaller)]
    let all = [
      Self.reading(workout, Self.effortType, 3, end: end, sample: smaller),
      Self.reading(workout, Self.effortType, 6, end: end, sample: larger),
    ]
    let efforts = HealthKitSource.workoutEfforts(mostRelevant: mostRelevant, all: all)
    #expect(efforts[workout]?.effortScore == 3)
  }

  @Test func noMostRelevantRatingFallsBackToTheAllPick() {
    let workout = UUID()
    let smaller = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let larger = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let end = "2026-09-27T10:30:00Z"
    let all = [
      Self.reading(workout, Self.effortType, 3, end: end, sample: smaller),
      Self.reading(workout, Self.effortType, 6, end: end, sample: larger),
    ]
    #expect(HealthKitSource.workoutEfforts(mostRelevant: [], all: all)[workout]?.effortScore == 6)
    let estimateOnly = [Self.reading(workout, Self.estimateType, 5, end: end)]
    let withEstimateOnly = HealthKitSource.workoutEfforts(mostRelevant: estimateOnly, all: all)
    #expect(withEstimateOnly[workout]?.effortScore == 6)
  }

  @Test func theEstimateAlwaysComesFromTheAllList() {
    let workout = UUID()
    let end = "2026-09-27T10:30:00Z"
    let mostRelevant = [
      Self.reading(workout, Self.effortType, 3, end: end),
      Self.reading(workout, Self.estimateType, 9, end: end),
    ]
    let all = [Self.reading(workout, Self.estimateType, 5, end: end)]
    let efforts = HealthKitSource.workoutEfforts(mostRelevant: mostRelevant, all: all)
    #expect(efforts[workout] == WorkoutEfforts(effortScore: 3, estimatedEffortScore: 5))
    let noEstimateInAll = HealthKitSource.workoutEfforts(mostRelevant: mostRelevant, all: [])
    #expect(noEstimateInAll[workout] == WorkoutEfforts(effortScore: 3, estimatedEffortScore: nil))
  }

  @Test func severalMostRelevantRatingsPickTheLatestEndThenTheLargerUUID() {
    let workout = UUID()
    let smaller = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let larger = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let end = "2026-09-27T10:30:00Z"
    let mostRelevant = [
      Self.reading(workout, Self.effortType, 2, end: end, sample: smaller),
      Self.reading(workout, Self.effortType, 4, end: end, sample: larger),
      Self.reading(workout, Self.effortType, 8, end: "2026-09-27T10:00:00Z"),
    ]
    let all = [Self.reading(workout, Self.effortType, 9, end: "2026-09-27T12:00:00Z")]
    #expect(HealthKitSource.workoutEfforts(mostRelevant: mostRelevant, all: all)[workout]?.effortScore == 4)
    #expect(HealthKitSource.workoutEfforts(mostRelevant: mostRelevant.reversed(), all: all)[workout]?.effortScore == 4)
  }

  @Test func activityLevelReadingsAreIgnoredInBothLists() {
    let workout = UUID()
    let end = "2026-09-27T10:30:00Z"
    let activityLevel = [
      Self.reading(workout, Self.effortType, 7, end: end, activityIsNil: false),
      Self.reading(workout, Self.estimateType, 5, end: end, activityIsNil: false),
    ]
    let efforts = HealthKitSource.workoutEfforts(mostRelevant: activityLevel, all: activityLevel)
    #expect(efforts[workout] == nil || efforts[workout] == WorkoutEfforts(effortScore: nil, estimatedEffortScore: nil))
    let workoutLevel = [Self.reading(workout, Self.effortType, 4, end: end)]
    let mixed = HealthKitSource.workoutEfforts(mostRelevant: activityLevel, all: workoutLevel)
    #expect(mixed[workout]?.effortScore == 4)
  }

  @Test func noReadingsGiveNoEntryInEitherList() {
    #expect(HealthKitSource.workoutEfforts(mostRelevant: [], all: []).isEmpty)
  }

  @Test func aCompatibleQuantityGivesItsValue() {
    let quantity = HKQuantity(unit: .appleEffortScore(), doubleValue: 7)
    #expect(HealthKitSource.effortValue(identifier: Self.effortType, quantity: quantity) == 7)
    #expect(HealthKitSource.effortValue(identifier: Self.estimateType, quantity: quantity) == 7)
  }

  @Test func anIncompatibleQuantityForAnAllowedIdentifierIsDropped() {
    let quantity = HKQuantity(unit: .count(), doubleValue: 5)
    #expect(HealthKitSource.effortValue(identifier: Self.effortType, quantity: quantity) == nil)
  }

  @Test func aQuantityForAnIdentifierOutsideTheTwoIsDropped() {
    let quantity = HKQuantity(unit: .appleEffortScore(), doubleValue: 7)
    #expect(HealthKitSource.effortValue(identifier: .heartRate, quantity: quantity) == nil)
  }

  @Test func aCompatibleEffortSampleBecomesAReading() {
    let workout = UUID()
    let end = try! Date("2026-09-27T10:30:00Z", strategy: .iso8601)
    let sample = HKQuantitySample(
      type: HKQuantityType(Self.effortType), quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: 7),
      start: end.addingTimeInterval(-1800), end: end)

    let readings = HealthKitSource.effortReadings(workoutUUID: workout, activityIsNil: true, samples: [sample])

    #expect(
      readings == [
        WorkoutEffortReading(
          workoutUUID: workout, activityIsNil: true, identifier: Self.effortType, value: 7, endDate: end,
          sampleUUID: sample.uuid)
      ])
    let activityLevel = HealthKitSource.effortReadings(workoutUUID: workout, activityIsNil: false, samples: [sample])
    #expect(activityLevel.first?.activityIsNil == false)
  }

  @Test func aSampleThatIsNotAQuantitySampleIsDropped() {
    let now = Date()
    let category = HKCategorySample(
      type: HKCategoryType(.mindfulSession), value: HKCategoryValue.notApplicable.rawValue, start: now, end: now)
    #expect(HealthKitSource.effortReadings(workoutUUID: UUID(), activityIsNil: true, samples: [category]).isEmpty)
  }

  @Test func aQuantitySampleOfAnotherTypeIsDropped() {
    let now = Date()
    let perMinute = HKUnit.count().unitDivided(by: .minute())
    let heartRate = HKQuantitySample(
      type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: perMinute, doubleValue: 120), start: now, end: now)
    #expect(HealthKitSource.effortReadings(workoutUUID: UUID(), activityIsNil: true, samples: [heartRate]).isEmpty)
  }

  @Test func aNilSamplesArrayGivesNothing() {
    #expect(HealthKitSource.effortReadings(workoutUUID: UUID(), activityIsNil: true, samples: nil).isEmpty)
  }

  private final class LookupRecorder: @unchecked Sendable {
    var ran = false
  }

  private struct LookupFailure: Error, Equatable {}

  @Test func eachWorkoutInABatchGetsItsOwnEfforts() async throws {
    let first = Self.workoutSample()
    let second = Self.workoutSample()
    let third = Self.workoutSample()
    let readings = WorkoutEffortLookup(
      mostRelevant: [Self.reading(first.uuid, Self.effortType, 3, end: "2026-09-27T10:00:00Z")],
      all: [
        Self.reading(first.uuid, Self.effortType, 6, end: "2026-09-27T10:30:00Z"),
        Self.reading(second.uuid, Self.estimateType, 4, end: "2026-09-27T10:30:00Z"),
      ])

    let result = try await HealthKitSource.attachingEfforts(to: [first, second, third], gateOpen: true) { readings }

    #expect(result[0].workout?.effortScore == 3)
    #expect(result[0].workout?.estimatedEffortScore == nil)
    #expect(result[1].workout?.effortScore == nil)
    #expect(result[1].workout?.estimatedEffortScore == 4)
    #expect(result[2].workout?.effortScore == nil)
    #expect(result[2].workout?.estimatedEffortScore == nil)
    #expect(result.allSatisfy { $0.workout?.effortsRead == true })
  }

  @Test func anEmptyBatchRunsNoLookup() async throws {
    let recorder = LookupRecorder()
    let result = try await HealthKitSource.attachingEfforts(to: [], gateOpen: true) {
      recorder.ran = true
      return WorkoutEffortLookup(mostRelevant: [], all: [])
    }
    #expect(result.isEmpty)
    #expect(!recorder.ran)
  }

  @Test func aClosedGateMarksWorkoutsUnreadAndRunsNoLookup() async throws {
    let recorder = LookupRecorder()
    let samples = [Self.workoutSample(), Self.workoutSample()]
    let result = try await HealthKitSource.attachingEfforts(to: samples, gateOpen: false) {
      recorder.ran = true
      return WorkoutEffortLookup(mostRelevant: [], all: [])
    }
    #expect(result.map(\.uuid) == samples.map(\.uuid))
    #expect(result.allSatisfy { $0.workout?.effortsRead == false })
    #expect(!recorder.ran)
  }

  @Test func aLookupErrorPropagatesUnchanged() async {
    await #expect(throws: LookupFailure()) {
      _ = try await HealthKitSource.attachingEfforts(to: [Self.workoutSample()], gateOpen: true) {
        throw LookupFailure()
      }
    }
  }

  @Test func aFailureAfterTheFirstQueryPropagatesInsteadOfReadingAnEmptyEstimate() async {
    let recorder = LookupRecorder()
    await #expect(throws: LookupFailure()) {
      _ = try await HealthKitSource.attachingEfforts(to: [Self.workoutSample()], gateOpen: true) {
        try await HealthKitSource.combiningEffortQueries(
          mostRelevant: {
            recorder.ran = true
            return [Self.reading(UUID(), Self.effortType, 3, end: "2026-09-27T10:30:00Z")]
          },
          all: { throw LookupFailure() })
      }
    }
    #expect(recorder.ran)
  }

  @Test func nonWorkoutSamplesPassThroughUntouched() async throws {
    let start = try Date("2026-09-27T10:00:00Z", strategy: .iso8601)
    let steps = HealthSample(
      uuid: UUID(), type: .steps, start: start, end: start, value: .quantity(10), source: "iPhone", device: nil,
      metadata: [:], timeZoneIdentifier: nil)
    let recorder = LookupRecorder()
    let result = try await HealthKitSource.attachingEfforts(to: [steps], gateOpen: true) {
      recorder.ran = true
      return WorkoutEffortLookup(mostRelevant: [], all: [])
    }
    #expect(result == [steps])
    #expect(!recorder.ran)
  }
}
