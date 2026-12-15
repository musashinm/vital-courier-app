import Testing

@testable import VitalCourierCore

@Suite struct StatisticsTypesTests {
  @Test func statisticsAggregationClassifiesEveryType() {
    #expect(HealthType.steps.statisticsAggregation == .sum)
    #expect(HealthType.exerciseMinutes.statisticsAggregation == .sum)
    #expect(HealthType.activeEnergy.statisticsAggregation == .sum)
    #expect(HealthType.walkingRunningDistance.statisticsAggregation == .sum)
    #expect(HealthType.cyclingDistance.statisticsAggregation == .sum)
    #expect(HealthType.swimmingDistance.statisticsAggregation == .sum)
    #expect(HealthType.workouts.statisticsAggregation == nil)
    #expect(HealthType.restingEnergy.statisticsAggregation == .sum)
    #expect(HealthType.flightsClimbed.statisticsAggregation == .sum)
    #expect(HealthType.standMinutes.statisticsAggregation == .sum)
    #expect(HealthType.physicalEffort.statisticsAggregation == .averageMinMax)
    #expect(HealthType.timeInDaylight.statisticsAggregation == .sum)
    #expect(HealthType.walkingSpeed.statisticsAggregation == .average)
    #expect(HealthType.walkingStepLength.statisticsAggregation == .average)
    #expect(HealthType.walkingAsymmetry.statisticsAggregation == .average)
    #expect(HealthType.doubleSupportTime.statisticsAggregation == .average)
    #expect(HealthType.heartRateRecovery.statisticsAggregation == .average)
    #expect(HealthType.cardioFitness.statisticsAggregation == .average)
    #expect(HealthType.restingHeartRate.statisticsAggregation == .average)
    #expect(HealthType.walkingHeartRateAverage.statisticsAggregation == .average)
    #expect(HealthType.heartRate.statisticsAggregation == .averageMinMax)
    #expect(HealthType.heartRateVariability.statisticsAggregation == .averageMinMax)
    #expect(HealthType.respiratoryRate.statisticsAggregation == .averageMinMax)
    #expect(HealthType.bloodGlucose.statisticsAggregation == .averageMinMax)
    #expect(HealthType.bloodOxygen.statisticsAggregation == .averageMinMax)
    #expect(HealthType.sleep.statisticsAggregation == nil)
    #expect(HealthType.weight.statisticsAggregation == nil)
    #expect(HealthType.bodyFatPercentage.statisticsAggregation == nil)
    #expect(HealthType.leanBodyMass.statisticsAggregation == nil)
    #expect(HealthType.bodyMassIndex.statisticsAggregation == nil)
    #expect(HealthType.wristTemperature.statisticsAggregation == nil)
    #expect(HealthType.breathingDisturbances.statisticsAggregation == nil)
    #expect(HealthType.menstrualFlow.statisticsAggregation == nil)
    #expect(HealthType.spotting.statisticsAggregation == nil)
  }

  @Test func walkingHeartRateAverageIsStoredPerSecond() {
    #expect(HealthType.walkingHeartRateAverage.folderName == "walking-heart-rate-average")
    #expect(HealthType.walkingHeartRateAverage.siUnit == "count/s")
  }

  @Test func exactlyTheTwentyFourStatisticsTypesUseTheStatisticsQuery() {
    #expect(
      HealthType.allCases.filter(\.usesStatisticsQuery) == [
        .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
        .restingEnergy, .flightsClimbed, .standMinutes, .physicalEffort, .timeInDaylight, .walkingSpeed,
        .walkingStepLength, .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage,
        .heartRate, .heartRateVariability, .heartRateRecovery, .cardioFitness, .respiratoryRate, .bloodGlucose,
        .bloodOxygen,
      ])
  }

  @Test func cyclingAndSwimmingDistanceAreStoredInMetres() {
    #expect(HealthType.cyclingDistance.folderName == "cycling-distance")
    #expect(HealthType.cyclingDistance.siUnit == "m")
    #expect(HealthType.swimmingDistance.folderName == "swimming-distance")
    #expect(HealthType.swimmingDistance.siUnit == "m")
  }

  @Test func heartRateRecoveryIsStoredPerSecond() {
    #expect(HealthType.heartRateRecovery.folderName == "heart-rate-recovery")
    #expect(HealthType.heartRateRecovery.siUnit == "count/s")
  }

  @Test func exerciseMinutesIsStoredInSeconds() {
    #expect(HealthType.exerciseMinutes.folderName == "exercise-minutes")
    #expect(HealthType.exerciseMinutes.siUnit == "s")
  }

  @Test func activeEnergyIsStoredInJoules() {
    #expect(HealthType.activeEnergy.folderName == "active-energy")
    #expect(HealthType.activeEnergy.siUnit == "J")
  }

  @Test func restingEnergyIsStoredInJoules() {
    #expect(HealthType.restingEnergy.folderName == "resting-energy")
    #expect(HealthType.restingEnergy.siUnit == "J")
  }

  @Test func flightsClimbedIsStoredAsACount() {
    #expect(HealthType.flightsClimbed.folderName == "flights-climbed")
    #expect(HealthType.flightsClimbed.siUnit == "count")
  }

  @Test func standMinutesIsStoredInSeconds() {
    #expect(HealthType.standMinutes.folderName == "stand-minutes")
    #expect(HealthType.standMinutes.siUnit == "s")
  }

  @Test func physicalEffortIsStoredInMETsAndWarnsWhenSilent() {
    #expect(HealthType.physicalEffort.folderName == "physical-effort")
    #expect(HealthType.physicalEffort.siUnit == "kcal/(kg*hr)")
    #expect(HealthType.physicalEffort.warnsWhenSilent)
  }

  @Test func timeInDaylightIsStoredInSeconds() {
    #expect(HealthType.timeInDaylight.folderName == "time-in-daylight")
    #expect(HealthType.timeInDaylight.siUnit == "s")
  }

  @Test func cardioFitnessIsStoredInMillilitresPerKilogramMinute() {
    #expect(HealthType.cardioFitness.folderName == "cardio-fitness")
    #expect(HealthType.cardioFitness.siUnit == "ml/(kg*min)")
  }

  @Test func walkingSpeedIsStoredInMetresPerSecond() {
    #expect(HealthType.walkingSpeed.folderName == "walking-speed")
    #expect(HealthType.walkingSpeed.siUnit == "m/s")
  }

  @Test func walkingStepLengthIsStoredInMetres() {
    #expect(HealthType.walkingStepLength.folderName == "walking-step-length")
    #expect(HealthType.walkingStepLength.siUnit == "m")
  }

  @Test func walkingAsymmetryIsStoredAsAFraction() {
    #expect(HealthType.walkingAsymmetry.folderName == "walking-asymmetry")
    #expect(HealthType.walkingAsymmetry.siUnit == "%")
  }

  @Test func doubleSupportTimeIsStoredAsAFraction() {
    #expect(HealthType.doubleSupportTime.folderName == "double-support-time")
    #expect(HealthType.doubleSupportTime.siUnit == "%")
  }

  @Test func wristTemperatureIsStoredInCelsius() {
    #expect(HealthType.wristTemperature.folderName == "wrist-temperature")
    #expect(HealthType.wristTemperature.siUnit == "degC")
    #expect(!HealthType.wristTemperature.usesStatisticsQuery)
  }

  @Test func breathingDisturbancesIsStoredAsACountAndSkipsTheStatisticsQuery() {
    #expect(HealthType.breathingDisturbances.folderName == "breathing-disturbances")
    #expect(HealthType.breathingDisturbances.siUnit == "count")
    #expect(!HealthType.breathingDisturbances.usesStatisticsQuery)
  }

  @Test func bodyCompositionTypesKeepHealthKitUnitsAndSkipTheStatisticsQuery() {
    #expect(HealthType.bodyFatPercentage.folderName == "body-fat-percentage")
    #expect(HealthType.leanBodyMass.folderName == "lean-body-mass")
    #expect(HealthType.bodyMassIndex.folderName == "body-mass-index")
    #expect(HealthType.bodyFatPercentage.siUnit == "%")
    #expect(HealthType.leanBodyMass.siUnit == "kg")
    #expect(HealthType.bodyMassIndex.siUnit == "count")
    for type in [HealthType.bodyFatPercentage, .leanBodyMass, .bodyMassIndex] {
      #expect(!type.usesStatisticsQuery)
      #expect(!HealthType.nightlySampleTypes.contains(type))
    }
  }

  @Test func nightlySampleTypesAreWristTemperatureAndBreathingDisturbances() {
    // One sample a night on its wake day; a statistics type would be split across midnight instead (Time in Daylight and Breathing Disturbances Spec, Day assignment).
    #expect(HealthType.nightlySampleTypes == [.wristTemperature, .breathingDisturbances])
    #expect(HealthType.nightlySampleTypes.allSatisfy { !$0.usesStatisticsQuery })
  }

  @Test func walkingRunningDistanceIsStoredInMetres() {
    #expect(HealthType.walkingRunningDistance.folderName == "walking-running-distance")
    #expect(HealthType.walkingRunningDistance.siUnit == "m")
  }

  @Test func heartRateVariabilityIsStoredInSeconds() {
    #expect(HealthType.heartRateVariability.folderName == "heart-rate-variability")
    #expect(HealthType.heartRateVariability.siUnit == "s")
  }

  @Test func heartRateIsStoredPerSecond() {
    #expect(HealthType.heartRate.folderName == "heart-rate")
    #expect(HealthType.heartRate.siUnit == "count/s")
  }

  @Test func respiratoryRateIsStoredPerSecond() {
    #expect(HealthType.respiratoryRate.folderName == "respiratory-rate")
    #expect(HealthType.respiratoryRate.siUnit == "count/s")
  }

  @Test func bloodOxygenIsStoredAsAFractionLabelledPercent() {
    #expect(HealthType.bloodOxygen.folderName == "blood-oxygen")
    #expect(HealthType.bloodOxygen.siUnit == "%")
  }

  @Test func bloodGlucoseIsStoredInGramsPerLiter() {
    #expect(HealthType.bloodGlucose.folderName == "blood-glucose")
    #expect(HealthType.bloodGlucose.siUnit == "g/L")
  }
}
