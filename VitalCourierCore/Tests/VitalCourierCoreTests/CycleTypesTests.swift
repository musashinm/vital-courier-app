import Foundation
import Testing

@testable import VitalCourierCore

@Suite struct CycleTypesTests {
  @Test func cycleTypesJoinTheEnabledSetOnlyWhenSwitchedOn() {
    #expect(
      HealthType.enabledTypes(cycleTrackingEnabled: false) == [
        .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
        .restingEnergy, .flightsClimbed, .standMinutes, .timeInDaylight, .walkingSpeed, .walkingStepLength,
        .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage, .heartRate,
        .heartRateVariability, .heartRateRecovery, .cardioFitness, .respiratoryRate, .breathingDisturbances,
        .bloodGlucose, .bloodOxygen, .sleep, .weight, .bodyFatPercentage,
        .leanBodyMass, .bodyMassIndex,
        .wristTemperature,
      ])
    #expect(
      HealthType.enabledTypes(cycleTrackingEnabled: true) == [
        .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
        .restingEnergy, .flightsClimbed, .standMinutes, .timeInDaylight, .walkingSpeed, .walkingStepLength,
        .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage, .heartRate,
        .heartRateVariability, .heartRateRecovery, .cardioFitness, .respiratoryRate, .breathingDisturbances,
        .bloodGlucose, .bloodOxygen, .sleep, .weight, .bodyFatPercentage,
        .leanBodyMass, .bodyMassIndex,
        .wristTemperature,
        .menstrualFlow, .spotting,
      ])
    // Task 4 of the Workouts Plan restores full equality, when workouts join baseTypes.
    #expect(HealthType.baseTypes + HealthType.cycleTypes == HealthType.allCases.filter { $0 != .workouts })
  }

  @Test func cycleTypesAreCategoriesInTheirOwnFolders() {
    #expect(HealthType.menstrualFlow.folderName == "menstrual-flow")
    #expect(HealthType.spotting.folderName == "spotting")
    #expect(HealthType.menstrualFlow.siUnit == "category")
    #expect(HealthType.spotting.siUnit == "category")
  }
}
