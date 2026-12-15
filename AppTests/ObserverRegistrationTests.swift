import HealthKit
import Testing
import VitalCourierCore
import VitalCourierHealthKit

@testable import VitalCourier

@Suite @MainActor struct ObserverRegistrationTests {
  @Test func heartRateEnergyDistanceAndPhysicalEffortWakeTheAppAtMostHourlyAndEveryOtherTypeImmediately() {
    let hourly: Set<HealthType> = [
      .heartRate, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .restingEnergy,
      .physicalEffort,
    ]
    for type in HealthType.allCases {
      let expected: HKUpdateFrequency = hourly.contains(type) ? .hourly : .immediate
      #expect(ObserverRegistration.backgroundDeliveryFrequency(for: type) == expected)
    }
  }

  @Test func theQueryWatchesTheEnabledTypes() {
    let off = ObserverRegistration.descriptors(for: HealthType.enabledTypes(cycleTrackingEnabled: false)).map(
      \.sampleType)
    let on = ObserverRegistration.descriptors(for: HealthType.enabledTypes(cycleTrackingEnabled: true)).map(
      \.sampleType)
    #expect(off.count == 32)
    #expect(off.contains(HKObjectType.workoutType()))
    #expect(off.allSatisfy { !HealthKitMapping.workoutDistanceReadTypes.contains($0) })
    #expect(off.contains(HKQuantityType(.appleExerciseTime)))
    #expect(off.contains(HKQuantityType(.walkingHeartRateAverage)))
    #expect(off.contains(HKQuantityType(.heartRate)))
    #expect(off.contains(HKQuantityType(.respiratoryRate)))
    #expect(off.contains(HKQuantityType(.bloodGlucose)))
    #expect(off.contains(HKQuantityType(.oxygenSaturation)))
    #expect(off.contains(HKQuantityType(.activeEnergyBurned)))
    #expect(off.contains(HKQuantityType(.distanceWalkingRunning)))
    #expect(off.contains(HKQuantityType(.heartRateVariabilitySDNN)))
    #expect(off.contains(HKQuantityType(.basalEnergyBurned)))
    #expect(off.contains(HKQuantityType(.flightsClimbed)))
    #expect(off.contains(HKQuantityType(.appleStandTime)))
    #expect(off.contains(HKQuantityType(.vo2Max)))
    #expect(off.contains(HKQuantityType(.walkingSpeed)))
    #expect(off.contains(HKQuantityType(.appleSleepingWristTemperature)))
    #expect(off.contains(HKQuantityType(.walkingStepLength)))
    #expect(off.contains(HKQuantityType(.walkingAsymmetryPercentage)))
    #expect(off.contains(HKQuantityType(.walkingDoubleSupportPercentage)))
    #expect(off.contains(HKQuantityType(.timeInDaylight)))
    #expect(off.contains(HKQuantityType(.appleSleepingBreathingDisturbances)))
    #expect(off.contains(HKQuantityType(.bodyFatPercentage)))
    #expect(off.contains(HKQuantityType(.leanBodyMass)))
    #expect(off.contains(HKQuantityType(.bodyMassIndex)))
    #expect(off.contains(HKQuantityType(.distanceCycling)))
    #expect(off.contains(HKQuantityType(.distanceSwimming)))
    #expect(off.contains(HKQuantityType(.heartRateRecoveryOneMinute)))
    #expect(off.contains(HKQuantityType(.physicalEffort)))
    #expect(!off.contains(HKCategoryType(.menstrualFlow)))
    #expect(on.count == 34)
    #expect(on.contains(HKCategoryType(.menstrualFlow)))
    #expect(on.contains(HKCategoryType(.intermenstrualBleeding)))
  }

  @Test func turningTrackingOnEnablesOnlyTheCycleTypesAndOffDisablesThem() {
    let off = HealthType.enabledTypes(cycleTrackingEnabled: false)
    let on = HealthType.enabledTypes(cycleTrackingEnabled: true)

    let turningOn = ObserverRegistration.deliveryChanges(from: off, to: on)
    #expect(turningOn.enable == [.menstrualFlow, .spotting])
    #expect(turningOn.disable.isEmpty)

    let turningOff = ObserverRegistration.deliveryChanges(from: on, to: off)
    #expect(turningOff.enable.isEmpty)
    #expect(turningOff.disable == [.menstrualFlow, .spotting])
  }

  @Test func theObserverWatchesOnlyTheTypesHealthHasBeenAskedAbout() {
    let settings = AppSettings(storage: InMemoryStorage())
    settings.cycleTrackingEnabled = true

    // Switch on, but nothing beyond the four original types was asked: no exercise, no cycle types.
    #expect(ObserverRegistration.typesToObserve(settings: settings) == [.steps, .restingHeartRate, .sleep, .weight])

    settings.recordHealthTypesAskedAbout(HealthType.enabledTypes(cycleTrackingEnabled: true))

    #expect(
      ObserverRegistration.typesToObserve(settings: settings) == HealthType.enabledTypes(cycleTrackingEnabled: true))
  }

  @Test func recordingANewTypeAddsOnlyThatTypeToTheObserver() {
    let settings = AppSettings(storage: InMemoryStorage())
    let beforeAsking = ObserverRegistration.typesToObserve(settings: settings)
    #expect(
      !ObserverRegistration.descriptors(for: beforeAsking).map(\.sampleType).contains(
        HKQuantityType(.appleExerciseTime)))

    settings.recordHealthTypesAskedAbout([.exerciseMinutes])
    let afterAsking = ObserverRegistration.typesToObserve(settings: settings)

    // A changed set is what lets `update` past its unchanged-types guard.
    #expect(afterAsking != beforeAsking)
    let changes = ObserverRegistration.deliveryChanges(from: beforeAsking, to: afterAsking)
    #expect(changes.enable == [.exerciseMinutes])
    #expect(changes.disable.isEmpty)
  }
}
