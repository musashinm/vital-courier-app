import Foundation
import Testing
import UIKit
import VitalCourierCore

@testable import VitalCourier

@Suite struct HealthRowTests {
  @Test func exerciseMinutesHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.exerciseMinutes.displayName == String(localized: "Exercise minutes"))
    #expect(HealthType.exerciseMinutes.symbolName == "figure.run")
  }

  @Test func activeEnergyHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.activeEnergy.displayName == String(localized: "Active energy"))
    #expect(HealthType.activeEnergy.symbolName == "flame.fill")
  }

  @Test func restingEnergySharesTheActiveEnergySymbol() {
    #expect(HealthType.restingEnergy.displayName == String(localized: "Resting energy"))
    #expect(HealthType.restingEnergy.symbolName == "flame.fill")
    #expect(HealthType.restingEnergy.symbolName == HealthType.activeEnergy.symbolName)
  }

  @Test func flightsClimbedHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.flightsClimbed.displayName == String(localized: "Flights climbed"))
    #expect(HealthType.flightsClimbed.symbolName == "figure.stairs")
  }

  @Test func standMinutesHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.standMinutes.displayName == String(localized: "Stand minutes"))
    #expect(HealthType.standMinutes.symbolName == "figure.stand")
  }

  @Test func walkingRunningDistanceSharesTheStepsSymbol() {
    #expect(HealthType.walkingRunningDistance.displayName == String(localized: "Walking + running distance"))
    #expect(HealthType.walkingRunningDistance.symbolName == "figure.walk")
    #expect(HealthType.walkingRunningDistance.symbolName == HealthType.steps.symbolName)
  }

  @Test func heartRateVariabilitySharesTheHeartSymbol() {
    #expect(HealthType.heartRateVariability.displayName == String(localized: "Heart rate variability"))
    #expect(HealthType.heartRateVariability.symbolName == "heart.fill")
  }

  @Test func cardioFitnessSharesTheHeartSymbol() {
    #expect(HealthType.cardioFitness.displayName == String(localized: "Cardio fitness"))
    #expect(HealthType.cardioFitness.symbolName == "heart.fill")
    #expect(HealthType.cardioFitness.symbolName == HealthType.restingHeartRate.symbolName)
  }

  @Test func walkingSpeedHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.walkingSpeed.displayName == String(localized: "Walking speed"))
    #expect(HealthType.walkingSpeed.symbolName == "figure.walk.motion")
  }

  @Test func wristTemperatureHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.wristTemperature.displayName == String(localized: "Wrist temperature"))
    #expect(HealthType.wristTemperature.symbolName == "thermometer.medium")
  }

  @Test func respiratoryRateHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.respiratoryRate.displayName == String(localized: "Respiratory rate"))
    #expect(HealthType.respiratoryRate.symbolName == "lungs.fill")
  }

  @Test func bloodGlucoseHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.bloodGlucose.displayName == String(localized: "Blood glucose"))
    #expect(HealthType.bloodGlucose.symbolName == "waveform.path.ecg.rectangle.fill")
  }

  @Test func bloodOxygenSharesTheLungsSymbol() {
    #expect(HealthType.bloodOxygen.displayName == String(localized: "Blood oxygen"))
    #expect(HealthType.bloodOxygen.symbolName == "lungs.fill")
    #expect(HealthType.bloodOxygen.symbolName == HealthType.respiratoryRate.symbolName)
  }

  @Test func walkingHeartRateAverageSharesTheRestingHeartRateSymbol() {
    #expect(HealthType.walkingHeartRateAverage.displayName == String(localized: "Walking heart rate average"))
    #expect(HealthType.walkingHeartRateAverage.symbolName == "heart.fill")
    #expect(HealthType.walkingHeartRateAverage.symbolName == HealthType.restingHeartRate.symbolName)
  }

  @Test func heartRateSharesTheHeartSymbol() {
    #expect(HealthType.heartRate.displayName == String(localized: "Heart rate"))
    #expect(HealthType.heartRate.symbolName == "heart.fill")
    #expect(HealthType.heartRate.symbolName == HealthType.restingHeartRate.symbolName)
  }

  @Test func mobilityTypesShareTheWalkingSpeedSymbol() {
    #expect(HealthType.walkingStepLength.displayName == String(localized: "Walking step length"))
    #expect(HealthType.walkingAsymmetry.displayName == String(localized: "Walking asymmetry"))
    #expect(HealthType.doubleSupportTime.displayName == String(localized: "Double support time"))
    let brazilian = Locale(identifier: "pt_BR")
    #expect(
      String(localized: LocalizedStringResource("Walking step length", locale: brazilian)) == "Comprimento do passo")
    #expect(
      String(localized: LocalizedStringResource("Walking asymmetry", locale: brazilian)) == "Assimetria ao caminhar")
    #expect(
      String(localized: LocalizedStringResource("Double support time", locale: brazilian)) == "Tempo de apoio duplo")
    for type in [HealthType.walkingStepLength, .walkingAsymmetry, .doubleSupportTime] {
      #expect(type.symbolName == "figure.walk.motion")
      #expect(type.symbolName == HealthType.walkingSpeed.symbolName)
    }
  }

  @Test func timeInDaylightHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.timeInDaylight.displayName == String(localized: "Time in daylight"))
    #expect(
      String(localized: LocalizedStringResource("Time in daylight", locale: Locale(identifier: "pt_BR")))
        == "Tempo de exposição à luz do sol")
    #expect(HealthType.timeInDaylight.symbolName == "sun.max.fill")
  }

  @Test func cyclingAndSwimmingDistanceHaveTheirOwnHomeRowNamesAndSymbols() {
    let brazilian = Locale(identifier: "pt_BR")
    #expect(HealthType.cyclingDistance.displayName == String(localized: "Cycling distance"))
    #expect(
      String(localized: LocalizedStringResource("Cycling distance", locale: brazilian)) == "Distância de ciclismo")
    #expect(HealthType.cyclingDistance.symbolName == "figure.outdoor.cycle")
    #expect(HealthType.swimmingDistance.displayName == String(localized: "Swimming distance"))
    #expect(
      String(localized: LocalizedStringResource("Swimming distance", locale: brazilian)) == "Distância a nado")
    #expect(HealthType.swimmingDistance.symbolName == "figure.pool.swim")
    for type in [HealthType.cyclingDistance, .swimmingDistance] {
      #expect(UIImage(systemName: type.symbolName) != nil)
    }
  }

  @Test func physicalEffortHasItsOwnHomeRowNameAndSymbol() {
    #expect(HealthType.physicalEffort.displayName == String(localized: "Physical effort"))
    #expect(
      String(localized: LocalizedStringResource("Physical effort", locale: Locale(identifier: "pt_BR")))
        == "Esforço físico")
    #expect(HealthType.physicalEffort.symbolName == "speedometer")
    #expect(UIImage(systemName: HealthType.physicalEffort.symbolName) != nil)
  }

  @Test func workoutsHaveTheirOwnHomeRowNameAndSymbol() {
    #expect(HealthType.workouts.displayName == String(localized: "Workouts"))
    #expect(String(localized: LocalizedStringResource("Workouts", locale: Locale(identifier: "pt_BR"))) == "Exercícios")
    #expect(HealthType.workouts.symbolName == "figure.mixed.cardio")
    #expect(UIImage(systemName: HealthType.workouts.symbolName) != nil)
  }

  @Test func heartRateRecoverySharesTheHeartSymbol() {
    #expect(HealthType.heartRateRecovery.displayName == String(localized: "Cardio recovery"))
    #expect(
      String(localized: LocalizedStringResource("Cardio recovery", locale: Locale(identifier: "pt_BR")))
        == "Recuperação cardiovascular")
    #expect(HealthType.heartRateRecovery.symbolName == "heart.fill")
    #expect(HealthType.heartRateRecovery.symbolName == HealthType.restingHeartRate.symbolName)
  }

  @Test func breathingDisturbancesSharesTheLungsSymbol() {
    #expect(HealthType.breathingDisturbances.displayName == String(localized: "Breathing disturbances"))
    #expect(
      String(localized: LocalizedStringResource("Breathing disturbances", locale: Locale(identifier: "pt_BR")))
        == "Distúrbios respiratórios")
    #expect(HealthType.breathingDisturbances.symbolName == "lungs.fill")
    #expect(HealthType.breathingDisturbances.symbolName == HealthType.respiratoryRate.symbolName)
  }

  @Test func bodyCompositionTypesShareTheWeightSymbol() {
    #expect(HealthType.bodyFatPercentage.displayName == String(localized: "Body fat percentage"))
    #expect(HealthType.leanBodyMass.displayName == String(localized: "Lean body mass"))
    #expect(HealthType.bodyMassIndex.displayName == String(localized: "Body mass index"))
    let brazilian = Locale(identifier: "pt_BR")
    #expect(
      String(localized: LocalizedStringResource("Body fat percentage", locale: brazilian))
        == "Percentual de gordura corporal")
    #expect(String(localized: LocalizedStringResource("Lean body mass", locale: brazilian)) == "Massa corporal magra")
    #expect(
      String(localized: LocalizedStringResource("Body mass index", locale: brazilian)) == "Índice de massa corporal")
    for type in [HealthType.bodyFatPercentage, .leanBodyMass, .bodyMassIndex] {
      #expect(type.symbolName == "scalemass.fill")
      #expect(type.symbolName == HealthType.weight.symbolName)
    }
  }

  @Test func everyOtherTypeHasItsOwnHomeRowSymbol() {
    // The heart types and cardio fitness share heart.fill, walking + running distance shares steps' figure.walk,
    // resting energy shares active energy's flame.fill, blood oxygen and breathing disturbances share respiratory
    // rate's lungs.fill, the mobility types share walking speed's figure.walk.motion and the body composition types
    // share weight's scalemass.fill, as in Apple's Health app; nothing else may.
    let typesWithTheirOwnSymbol = HealthType.allCases.filter {
      $0 != .walkingHeartRateAverage && $0 != .heartRate && $0 != .bloodOxygen && $0 != .walkingRunningDistance
        && $0 != .heartRateVariability && $0 != .restingEnergy && $0 != .cardioFitness && $0 != .walkingStepLength
        && $0 != .walkingAsymmetry && $0 != .doubleSupportTime && $0 != .breathingDisturbances
        && $0 != .bodyFatPercentage && $0 != .leanBodyMass && $0 != .bodyMassIndex && $0 != .heartRateRecovery
    }
    #expect(Set(typesWithTheirOwnSymbol.map(\.symbolName)).count == typesWithTheirOwnSymbol.count)
  }
}
