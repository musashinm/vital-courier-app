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
}
