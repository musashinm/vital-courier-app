import Foundation
import HealthKit
import Testing
import VitalCourierCore

@testable import VitalCourierHealthKit

private func date(_ iso: String) -> Date {
  try! Date(iso, strategy: .iso8601)
}

@Suite struct HealthKitMappingTests {
  @Test func theBaseTypesMapToTheirHealthKitTypes() {
    #expect(HealthKitMapping.sampleType(for: .steps) == HKQuantityType(.stepCount))
    #expect(HealthKitMapping.sampleType(for: .restingHeartRate) == HKQuantityType(.restingHeartRate))
    #expect(HealthKitMapping.sampleType(for: .sleep) == HKCategoryType(.sleepAnalysis))
    #expect(HealthKitMapping.sampleType(for: .weight) == HKQuantityType(.bodyMass))
    #expect(HealthKitMapping.readTypes.count == 40)
    #expect(HealthKitMapping.readTypes.contains(HKObjectType.workoutType()))
    #expect(HealthKitMapping.workoutDistanceReadTypes.count == 6)
    #expect(HealthKitMapping.workoutDistanceReadTypes.isSubset(of: HealthKitMapping.readTypes))
  }

  @Test func samplesAreStoredInSIUnits() throws {
    let perMinute = HKUnit.count().unitDivided(by: .minute())
    #expect(try HealthKitMapping.storedValue(HKQuantity(unit: perMinute, doubleValue: 60), for: .restingHeartRate) == 1)
    #expect(try HealthKitMapping.storedValue(HKQuantity(unit: .count(), doubleValue: 812), for: .steps) == 812)
    let kilograms = try HealthKitMapping.storedValue(HKQuantity(unit: .pound(), doubleValue: 154.324), for: .weight)
    #expect(abs(kilograms - 70) < 0.001)
  }

  @Test func aQuantityInTheWrongUnitIsAnErrorNotACrash() {
    #expect(throws: HealthKitMappingError.self) {
      try HealthKitMapping.storedValue(HKQuantity(unit: .count(), doubleValue: 1), for: .weight)
    }
    #expect(throws: HealthKitMappingError.self) {
      try HealthKitMapping.storedValue(HKQuantity(unit: .count(), doubleValue: 1), for: .sleep)
    }
  }

  @Test func dailyStatisticsUseCountAndBeatsPerMinute() {
    let perSecond = HKQuantity(unit: .count().unitDivided(by: .second()), doubleValue: 1)
    #expect(HealthKitMapping.statisticUnit(for: .restingHeartRate).map { perSecond.doubleValue(for: $0) } == 60)
    #expect(HealthKitMapping.statisticUnit(for: .steps) == .count())
    #expect(HealthKitMapping.statisticUnit(for: .weight) == nil)
    #expect(HealthKitMapping.statisticUnit(for: .sleep) == nil)
  }

  @Test func sleepValuesUseTheCoreNames() {
    #expect(HealthKitMapping.sleepValueName(rawValue: HKCategoryValueSleepAnalysis.inBed.rawValue) == "inBed")
    #expect(
      HealthKitMapping.sleepValueName(rawValue: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue)
        == "asleepUnspecified")
    #expect(HealthKitMapping.sleepValueName(rawValue: HKCategoryValueSleepAnalysis.awake.rawValue) == "awake")
    #expect(HealthKitMapping.sleepValueName(rawValue: HKCategoryValueSleepAnalysis.asleepCore.rawValue) == "asleepCore")
    #expect(HealthKitMapping.sleepValueName(rawValue: HKCategoryValueSleepAnalysis.asleepDeep.rawValue) == "asleepDeep")
    #expect(HealthKitMapping.sleepValueName(rawValue: HKCategoryValueSleepAnalysis.asleepREM.rawValue) == "asleepREM")
    #expect(HealthKitMapping.sleepValueName(rawValue: 99) == "unknown(99)")
    #expect(SleepAggregator.asleepValues == ["asleepUnspecified", "asleepCore", "asleepDeep", "asleepREM"])
  }

  @Test func metadataBecomesStrings() {
    let metadata: [String: Any] = [
      HKMetadataKeyTimeZone: "America/Sao_Paulo",
      HKMetadataKeyWasUserEntered: NSNumber(value: true),
      "VCDate": date("2026-10-03T11:16:00Z"),
      "VCQuantity": HKQuantity(unit: .count(), doubleValue: 5),
    ]

    let strings = HealthKitMapping.stringMetadata(metadata)

    #expect(strings[HKMetadataKeyTimeZone] == "America/Sao_Paulo")
    #expect(strings[HKMetadataKeyWasUserEntered] == "1")
    #expect(strings["VCDate"] == "2026-10-03T11:16:00Z")
    #expect(strings["VCQuantity"]?.contains("5") == true)
    #expect(HealthKitMapping.stringMetadata(nil) == [:])
  }

  @Test func theEffortEstimationTypeIsExportedAsItsRawNumber() {
    let strings = HealthKitMapping.stringMetadata([
      HKMetadataKeyPhysicalEffortEstimationType: NSNumber(value: HKPhysicalEffortEstimationType.deviceSensed.rawValue)
    ])
    #expect(strings[HKMetadataKeyPhysicalEffortEstimationType] == "2")
  }

  @Test func onlyAValidTimeZoneKeyIsKept() {
    #expect(HealthKitMapping.timeZoneIdentifier(in: [HKMetadataKeyTimeZone: "Europe/Lisbon"]) == "Europe/Lisbon")
    #expect(HealthKitMapping.timeZoneIdentifier(in: [HKMetadataKeyTimeZone: "Mars/Base"]) == nil)
    #expect(HealthKitMapping.timeZoneIdentifier(in: [:]) == nil)
    #expect(HealthKitMapping.timeZoneIdentifier(in: nil) == nil)
  }

  @Test func makeSampleCarriesSourceDeviceMetadataAndZone() {
    let uuid = UUID()
    let sample = HealthKitMapping.makeSample(
      uuid: uuid, type: .sleep,
      start: date("2026-10-03T02:00:00Z"), end: date("2026-10-03T03:00:00Z"),
      value: .category("asleepREM"), sourceName: "Apple Watch", deviceName: "Watch",
      metadata: [HKMetadataKeyTimeZone: "America/Sao_Paulo"]
    )

    #expect(
      sample
        == HealthSample(
          uuid: uuid, type: .sleep,
          start: date("2026-10-03T02:00:00Z"), end: date("2026-10-03T03:00:00Z"),
          value: .category("asleepREM"), source: "Apple Watch", device: "Watch",
          metadata: [HKMetadataKeyTimeZone: "America/Sao_Paulo"], timeZoneIdentifier: "America/Sao_Paulo"
        ))
  }

  @Test func anchorsRoundTripThroughData() throws {
    let data = try HealthKitMapping.anchorData(HKQueryAnchor(fromValue: 42))

    let decoded = try HealthKitMapping.queryAnchor(from: data)

    #expect(try HealthKitMapping.anchorData(decoded) == data)
    #expect(throws: (any Error).self) { try HealthKitMapping.queryAnchor(from: Data([1, 2, 3])) }
  }

  @Test func cycleTypesMapToTheirHealthKitTypes() {
    #expect(HealthKitMapping.sampleType(for: .menstrualFlow) == HKCategoryType(.menstrualFlow))
    #expect(HealthKitMapping.sampleType(for: .spotting) == HKCategoryType(.intermenstrualBleeding))
    #expect(HealthKitMapping.readTypes.count == 40)
    #expect(HealthKitMapping.readTypes(for: HealthType.enabledTypes(cycleTrackingEnabled: true)).count == 42)
    #expect(HealthKitMapping.storedUnit(for: .menstrualFlow) == nil)
    #expect(HealthKitMapping.statisticUnit(for: .spotting) == nil)
  }

  @Test func exerciseMinutesMapsToAppleExerciseTime() {
    #expect(HealthKitMapping.sampleType(for: .exerciseMinutes) == HKQuantityType(.appleExerciseTime))
    #expect(HealthKitMapping.storedUnit(for: .exerciseMinutes) == .second())
    #expect(HealthKitMapping.statisticUnit(for: .exerciseMinutes) == .minute())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.appleExerciseTime)))
  }

  @Test func anExerciseQuantityIsStoredInSeconds() throws {
    let halfHour = HKQuantity(unit: .minute(), doubleValue: 30)
    #expect(try HealthKitMapping.storedValue(halfHour, for: .exerciseMinutes) == 1800)
  }

  @Test func respiratoryRateMapsToItsHealthKitType() {
    let perSecond = HKUnit.count().unitDivided(by: .second())
    let perMinute = HKUnit.count().unitDivided(by: .minute())
    #expect(HealthKitMapping.sampleType(for: .respiratoryRate) == HKQuantityType(.respiratoryRate))
    #expect(HealthKitMapping.storedUnit(for: .respiratoryRate) == perSecond)
    #expect(HealthKitMapping.statisticUnit(for: .respiratoryRate) == perMinute)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.respiratoryRate)))
  }

  @Test func aRespiratoryQuantityIsStoredPerSecond() throws {
    let fifteenBreathsPerMinute = HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 15)
    #expect(try HealthKitMapping.storedValue(fifteenBreathsPerMinute, for: .respiratoryRate) == 0.25)
  }

  @Test func walkingHeartRateAverageMapsToItsHealthKitType() {
    let perSecond = HKUnit.count().unitDivided(by: .second())
    let perMinute = HKUnit.count().unitDivided(by: .minute())
    #expect(HealthKitMapping.sampleType(for: .walkingHeartRateAverage) == HKQuantityType(.walkingHeartRateAverage))
    #expect(HealthKitMapping.storedUnit(for: .walkingHeartRateAverage) == perSecond)
    #expect(HealthKitMapping.statisticUnit(for: .walkingHeartRateAverage) == perMinute)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.walkingHeartRateAverage)))
  }

  @Test func aWalkingHeartRateQuantityIsStoredPerSecond() throws {
    let ninetyBeatsPerMinute = HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 90)
    #expect(try HealthKitMapping.storedValue(ninetyBeatsPerMinute, for: .walkingHeartRateAverage) == 1.5)
  }

  @Test func heartRateMapsToItsHealthKitType() {
    let perSecond = HKUnit.count().unitDivided(by: .second())
    let perMinute = HKUnit.count().unitDivided(by: .minute())
    #expect(HealthKitMapping.sampleType(for: .heartRate) == HKQuantityType(.heartRate))
    #expect(HealthKitMapping.storedUnit(for: .heartRate) == perSecond)
    #expect(HealthKitMapping.statisticUnit(for: .heartRate) == perMinute)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.heartRate)))
  }

  @Test func activeEnergyMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .activeEnergy) == HKQuantityType(.activeEnergyBurned))
    #expect(HealthKitMapping.storedUnit(for: .activeEnergy) == .joule())
    #expect(HealthKitMapping.statisticUnit(for: .activeEnergy) == .kilocalorie())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.activeEnergyBurned)))
  }

  @Test func walkingRunningDistanceMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .walkingRunningDistance) == HKQuantityType(.distanceWalkingRunning))
    #expect(HealthKitMapping.storedUnit(for: .walkingRunningDistance) == .meter())
    #expect(HealthKitMapping.statisticUnit(for: .walkingRunningDistance) == .meterUnit(with: .kilo))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.distanceWalkingRunning)))
  }

  @Test func cyclingDistanceMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .cyclingDistance) == HKQuantityType(.distanceCycling))
    #expect(HealthKitMapping.storedUnit(for: .cyclingDistance) == .meter())
    #expect(HealthKitMapping.statisticUnit(for: .cyclingDistance) == .meterUnit(with: .kilo))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.distanceCycling)))
  }

  @Test func swimmingDistanceMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .swimmingDistance) == HKQuantityType(.distanceSwimming))
    #expect(HealthKitMapping.storedUnit(for: .swimmingDistance) == .meter())
    #expect(HealthKitMapping.statisticUnit(for: .swimmingDistance) == .meter())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.distanceSwimming)))
  }

  @Test func heartRateRecoveryMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .heartRateRecovery) == HKQuantityType(.heartRateRecoveryOneMinute))
    #expect(HealthKitMapping.storedUnit(for: .heartRateRecovery) == .count().unitDivided(by: .second()))
    #expect(HealthKitMapping.statisticUnit(for: .heartRateRecovery) == .count().unitDivided(by: .minute()))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.heartRateRecoveryOneMinute)))
  }

  @Test func restingEnergyMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .restingEnergy) == HKQuantityType(.basalEnergyBurned))
    #expect(HealthKitMapping.storedUnit(for: .restingEnergy) == .joule())
    #expect(HealthKitMapping.statisticUnit(for: .restingEnergy) == .kilocalorie())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.basalEnergyBurned)))
  }

  @Test func flightsClimbedMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .flightsClimbed) == HKQuantityType(.flightsClimbed))
    #expect(HealthKitMapping.storedUnit(for: .flightsClimbed) == .count())
    #expect(HealthKitMapping.statisticUnit(for: .flightsClimbed) == .count())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.flightsClimbed)))
  }

  @Test func standMinutesMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .standMinutes) == HKQuantityType(.appleStandTime))
    #expect(HealthKitMapping.storedUnit(for: .standMinutes) == .second())
    #expect(HealthKitMapping.statisticUnit(for: .standMinutes) == .minute())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.appleStandTime)))
  }

  @Test func physicalEffortMapsToItsHealthKitType() {
    let kilocaloriesPerKilogramHour = HKUnit.kilocalorie()
      .unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
    #expect(HealthKitMapping.sampleType(for: .physicalEffort) == HKQuantityType(.physicalEffort))
    #expect(HealthKitMapping.storedUnit(for: .physicalEffort) == kilocaloriesPerKilogramHour)
    #expect(HealthKitMapping.statisticUnit(for: .physicalEffort) == kilocaloriesPerKilogramHour)
    #expect(HKQuantityType(.physicalEffort).is(compatibleWith: kilocaloriesPerKilogramHour))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.physicalEffort)))
  }

  @Test func cardioFitnessMapsToItsHealthKitType() {
    let millilitresPerKilogramMinute = HKUnit.literUnit(with: .milli)
      .unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
    #expect(HealthKitMapping.sampleType(for: .cardioFitness) == HKQuantityType(.vo2Max))
    #expect(HealthKitMapping.storedUnit(for: .cardioFitness) == millilitresPerKilogramMinute)
    #expect(HealthKitMapping.statisticUnit(for: .cardioFitness) == millilitresPerKilogramMinute)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.vo2Max)))
  }

  @Test func timeInDaylightMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .timeInDaylight) == HKQuantityType(.timeInDaylight))
    #expect(HealthKitMapping.storedUnit(for: .timeInDaylight) == .second())
    #expect(HealthKitMapping.statisticUnit(for: .timeInDaylight) == .minute())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.timeInDaylight)))
  }

  @Test func walkingSpeedMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .walkingSpeed) == HKQuantityType(.walkingSpeed))
    #expect(HealthKitMapping.storedUnit(for: .walkingSpeed) == HKUnit.meter().unitDivided(by: .second()))
    #expect(
      HealthKitMapping.statisticUnit(for: .walkingSpeed) == HKUnit.meterUnit(with: .kilo).unitDivided(by: .hour()))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.walkingSpeed)))
  }

  @Test func walkingStepLengthMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .walkingStepLength) == HKQuantityType(.walkingStepLength))
    #expect(HealthKitMapping.storedUnit(for: .walkingStepLength) == .meter())
    #expect(HealthKitMapping.statisticUnit(for: .walkingStepLength) == .meterUnit(with: .centi))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.walkingStepLength)))
  }

  @Test func walkingAsymmetryMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .walkingAsymmetry) == HKQuantityType(.walkingAsymmetryPercentage))
    #expect(HealthKitMapping.storedUnit(for: .walkingAsymmetry) == .percent())
    #expect(HealthKitMapping.statisticUnit(for: .walkingAsymmetry) == .percent())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.walkingAsymmetryPercentage)))
  }

  @Test func doubleSupportTimeMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .doubleSupportTime) == HKQuantityType(.walkingDoubleSupportPercentage))
    #expect(HealthKitMapping.storedUnit(for: .doubleSupportTime) == .percent())
    #expect(HealthKitMapping.statisticUnit(for: .doubleSupportTime) == .percent())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.walkingDoubleSupportPercentage)))
  }

  @Test func wristTemperatureMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .wristTemperature) == HKQuantityType(.appleSleepingWristTemperature))
    #expect(HealthKitMapping.storedUnit(for: .wristTemperature) == .degreeCelsius())
    #expect(HealthKitMapping.statisticUnit(for: .wristTemperature) == nil)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.appleSleepingWristTemperature)))
  }

  @Test func breathingDisturbancesMapsToItsHealthKitType() {
    #expect(
      HealthKitMapping.sampleType(for: .breathingDisturbances) == HKQuantityType(.appleSleepingBreathingDisturbances))
    #expect(HealthKitMapping.storedUnit(for: .breathingDisturbances) == .count())
    #expect(HealthKitMapping.statisticUnit(for: .breathingDisturbances) == nil)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.appleSleepingBreathingDisturbances)))
  }

  @Test func bodyCompositionTypesMapToTheirHealthKitTypes() {
    #expect(HealthKitMapping.sampleType(for: .bodyFatPercentage) == HKQuantityType(.bodyFatPercentage))
    #expect(HealthKitMapping.sampleType(for: .leanBodyMass) == HKQuantityType(.leanBodyMass))
    #expect(HealthKitMapping.sampleType(for: .bodyMassIndex) == HKQuantityType(.bodyMassIndex))
    #expect(HealthKitMapping.storedUnit(for: .bodyFatPercentage) == .percent())
    #expect(HealthKitMapping.storedUnit(for: .leanBodyMass) == .gramUnit(with: .kilo))
    #expect(HealthKitMapping.storedUnit(for: .bodyMassIndex) == .count())
    for type in [HealthType.bodyFatPercentage, .leanBodyMass, .bodyMassIndex] {
      #expect(HealthKitMapping.statisticUnit(for: type) == nil)
      #expect(HealthKitMapping.readTypes.contains(HealthKitMapping.sampleType(for: type)))
    }
  }

  @Test func heartRateVariabilityMapsToItsHealthKitType() {
    #expect(HealthKitMapping.sampleType(for: .heartRateVariability) == HKQuantityType(.heartRateVariabilitySDNN))
    #expect(HealthKitMapping.storedUnit(for: .heartRateVariability) == .second())
    #expect(HealthKitMapping.statisticUnit(for: .heartRateVariability) == .secondUnit(with: .milli))
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.heartRateVariabilitySDNN)))
  }

  @Test func aKilocalorieEnergyQuantityIsStoredInJoules() throws {
    let oneKilocalorie = HKQuantity(unit: .kilocalorie(), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneKilocalorie, for: .activeEnergy) == 4184)
  }

  @Test func aKilojouleEnergyQuantityIsStoredInJoules() throws {
    let twoKilojoules = HKQuantity(unit: .jouleUnit(with: .kilo), doubleValue: 2)
    #expect(try HealthKitMapping.storedValue(twoKilojoules, for: .activeEnergy) == 2000)
  }

  @Test func aKilocalorieRestingEnergyQuantityIsStoredInJoules() throws {
    let oneKilocalorie = HKQuantity(unit: .kilocalorie(), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneKilocalorie, for: .restingEnergy) == 4184)
  }

  @Test func aKilojouleRestingEnergyQuantityIsStoredInJoules() throws {
    let twoKilojoules = HKQuantity(unit: .jouleUnit(with: .kilo), doubleValue: 2)
    #expect(try HealthKitMapping.storedValue(twoKilojoules, for: .restingEnergy) == 2000)
  }

  @Test func aFlightsQuantityIsStoredAsACount() throws {
    let threeFlights = HKQuantity(unit: .count(), doubleValue: 3)
    #expect(try HealthKitMapping.storedValue(threeFlights, for: .flightsClimbed) == 3)
  }

  @Test func aMinuteStandQuantityIsStoredInSeconds() throws {
    let oneMinute = HKQuantity(unit: .minute(), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneMinute, for: .standMinutes) == 60)
  }

  @Test func aMinuteOfDaylightIsStoredInSeconds() throws {
    let oneMinute = HKQuantity(unit: .minute(), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneMinute, for: .timeInDaylight) == 60)
  }

  @Test func sixtySecondsOfDaylightReadAsOneMinute() throws {
    let sixtySeconds = HKQuantity(unit: .second(), doubleValue: 60)
    let minutes = try #require(HealthKitMapping.statisticUnit(for: .timeInDaylight))
    #expect(abs(sixtySeconds.doubleValue(for: minutes) - 1) < 1e-9)
  }

  @Test func aBreathingDisturbancesQuantityIsStoredAsIs() throws {
    let quantity = HKQuantity(unit: .count(), doubleValue: 2.4)
    #expect(try HealthKitMapping.storedValue(quantity, for: .breathingDisturbances) == 2.4)
  }

  @Test func theElevatedBreathingDisturbancesMinimumIsTheDocumentedThreshold() {
    // SCHEMA.md documents this number. Measured against the SDK on macOS: 11.0 classifies as elevated and 10.99 does not, so the rule is "at or above" (Time in Daylight and Breathing Disturbances Spec, Code touch points).
    let minimum = HKAppleSleepingBreathingDisturbancesClassification.elevated.minimum
    #expect(minimum.doubleValue(for: .count()) == 11.0)
    #expect(HKAppleSleepingBreathingDisturbancesClassification(classifying: minimum) == .elevated)
    let justBelow = HKQuantity(unit: .count(), doubleValue: 10.99)
    #expect(HKAppleSleepingBreathingDisturbancesClassification(classifying: justBelow) == .notElevated)
  }

  @Test func aVO2MaxQuantityIsStoredAsIs() throws {
    let unit = HKUnit.literUnit(with: .milli).unitDivided(
      by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
    let vo2Max = HKQuantity(unit: unit, doubleValue: 38.7)
    #expect(try HealthKitMapping.storedValue(vo2Max, for: .cardioFitness) == 38.7)
  }

  @Test func aMETsQuantityIsStoredAsIs() throws {
    let unit = HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
    #expect(try HealthKitMapping.storedValue(HKQuantity(unit: unit, doubleValue: 13.5), for: .physicalEffort) == 13.5)
  }

  @Test func aKilojoulePerKilogramHourEffortIsStoredInKilocalories() throws {
    let unit = HKUnit.jouleUnit(with: .kilo).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
    let stored = try HealthKitMapping.storedValue(HKQuantity(unit: unit, doubleValue: 4.184), for: .physicalEffort)
    #expect(abs(stored - 1) < 0.000_1)
  }

  @Test func physicalEffortInAnIncompatibleUnitIsAnErrorNotACrash() {
    #expect(throws: HealthKitMappingError.self) {
      try HealthKitMapping.storedValue(HKQuantity(unit: .count(), doubleValue: 1), for: .physicalEffort)
    }
  }

  @Test func oneMetrePerSecondReadsAsThreePointSixKilometresPerHour() throws {
    let oneMetrePerSecond = HKQuantity(unit: HKUnit.meter().unitDivided(by: .second()), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneMetrePerSecond, for: .walkingSpeed) == 1)
    let kilometresPerHour = try #require(HealthKitMapping.statisticUnit(for: .walkingSpeed))
    #expect(abs(oneMetrePerSecond.doubleValue(for: kilometresPerHour) - 3.6) < 1e-9)
  }

  @Test func oneMetreStepLengthReadsAsOneHundredCentimetres() throws {
    let oneMetre = HKQuantity(unit: .meter(), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneMetre, for: .walkingStepLength) == 1)
    let centimetres = try #require(HealthKitMapping.statisticUnit(for: .walkingStepLength))
    #expect(abs(oneMetre.doubleValue(for: centimetres) - 100) < 1e-9)
  }

  @Test func aFootStepLengthIsStoredInMetres() throws {
    let foot = HKQuantity(unit: .foot(), doubleValue: 1)
    let stored = try HealthKitMapping.storedValue(foot, for: .walkingStepLength)
    #expect(abs(stored - 0.3048) < 1e-9)
  }

  @Test func aFahrenheitWristTemperatureIsStoredInCelsius() throws {
    let fahrenheit = HKQuantity(unit: .degreeFahrenheit(), doubleValue: 95)
    let stored = try HealthKitMapping.storedValue(fahrenheit, for: .wristTemperature)
    #expect(abs(stored - 35) < 1e-9)
  }

  @Test func aKilometreDistanceQuantityIsStoredInMetres() throws {
    let oneKilometre = HKQuantity(unit: .meterUnit(with: .kilo), doubleValue: 1)
    #expect(try HealthKitMapping.storedValue(oneKilometre, for: .walkingRunningDistance) == 1000)
  }

  @Test func aMileDistanceQuantityIsStoredInMetres() throws {
    let oneMile = HKQuantity(unit: .mile(), doubleValue: 1)
    let metres = try HealthKitMapping.storedValue(oneMile, for: .walkingRunningDistance)
    #expect(abs(metres - 1609.344) < 0.001)
  }

  @Test func aYardSwimIsStoredInMetres() throws {
    let poolSwim = HKQuantity(unit: .yard(), doubleValue: 1650)
    let metres = try HealthKitMapping.storedValue(poolSwim, for: .swimmingDistance)
    #expect(abs(metres - 1508.76) < 0.001)
  }

  @Test func aHeartRateRecoveryQuantityIsStoredPerSecond() throws {
    let thirtyBeatsPerMinute = HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 30)
    #expect(try HealthKitMapping.storedValue(thirtyBeatsPerMinute, for: .heartRateRecovery) == 0.5)
  }

  @Test func sportTypesInAnIncompatibleUnitAreErrorsNotCrashes() {
    for type in [HealthType.cyclingDistance, .swimmingDistance, .heartRateRecovery] {
      #expect(throws: HealthKitMappingError.self) {
        try HealthKitMapping.storedValue(HKQuantity(unit: .count(), doubleValue: 1), for: type)
      }
    }
  }

  @Test func aMillisecondHRVQuantityIsStoredInSeconds() throws {
    let fortyTwoMilliseconds = HKQuantity(unit: .secondUnit(with: .milli), doubleValue: 42)
    let seconds = try HealthKitMapping.storedValue(fortyTwoMilliseconds, for: .heartRateVariability)
    #expect(abs(seconds - 0.042) < 1e-9)
  }

  @Test func aHeartRateQuantityIsStoredPerSecond() throws {
    let sixtyBeatsPerMinute = HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: 60)
    #expect(try HealthKitMapping.storedValue(sixtyBeatsPerMinute, for: .heartRate) == 1.0)
  }

  @Test func bloodGlucoseMapsToItsHealthKitType() {
    let gramsPerLiter = HKUnit.gram().unitDivided(by: .liter())
    let milligramsPerDeciliter = HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
    #expect(HealthKitMapping.sampleType(for: .bloodGlucose) == HKQuantityType(.bloodGlucose))
    #expect(HealthKitMapping.storedUnit(for: .bloodGlucose) == gramsPerLiter)
    #expect(HealthKitMapping.statisticUnit(for: .bloodGlucose) == milligramsPerDeciliter)
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.bloodGlucose)))
  }

  @Test func aMilligramPerDeciliterGlucoseQuantityIsStoredInGramsPerLiter() throws {
    let oneHundredFourMilligramsPerDeciliter = HKQuantity(
      unit: .gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci)), doubleValue: 104)
    let gramsPerLiter = try HealthKitMapping.storedValue(oneHundredFourMilligramsPerDeciliter, for: .bloodGlucose)
    #expect(abs(gramsPerLiter - 1.04) < 0.000001)
  }

  @Test func aMillimolarGlucoseQuantityIsStoredInGramsPerLiter() throws {
    // CGM apps may write mmol/L; HealthKit converts it through the glucose molar mass (180.15588 g/mol).
    let millimolesPerLiter = HKUnit.moleUnit(with: .milli, molarMass: HKUnitMolarMassBloodGlucose).unitDivided(
      by: .liter())
    let fiveMillimolesPerLiter = HKQuantity(unit: millimolesPerLiter, doubleValue: 5)
    let gramsPerLiter = try HealthKitMapping.storedValue(fiveMillimolesPerLiter, for: .bloodGlucose)
    #expect(abs(gramsPerLiter - 0.9007794) < 0.0001)
  }

  @Test func bloodOxygenMapsToOxygenSaturation() {
    #expect(HealthKitMapping.sampleType(for: .bloodOxygen) == HKQuantityType(.oxygenSaturation))
    #expect(HealthKitMapping.storedUnit(for: .bloodOxygen) == .percent())
    #expect(HealthKitMapping.statisticUnit(for: .bloodOxygen) == .percent())
    #expect(HealthKitMapping.readTypes.contains(HKQuantityType(.oxygenSaturation)))
  }

  @Test func aPercentQuantityIsStoredAsAFraction() throws {
    let ninetySevenPercent = HKQuantity(unit: .percent(), doubleValue: 0.97)
    #expect(try HealthKitMapping.storedValue(ninetySevenPercent, for: .bloodOxygen) == 0.97)
    #expect(HKUnit.percent().unitString == HealthType.bloodOxygen.siUnit)
  }

  @Test func walkingAsymmetryAndDoubleSupportQuantitiesAreStoredAsFractions() throws {
    let percentage = HKQuantity(unit: .percent(), doubleValue: 0.284)
    #expect(try HealthKitMapping.storedValue(percentage, for: .walkingAsymmetry) == 0.284)
    #expect(try HealthKitMapping.storedValue(percentage, for: .doubleSupportTime) == 0.284)
    #expect(HKUnit.percent().unitString == HealthType.walkingAsymmetry.siUnit)
    #expect(HKUnit.percent().unitString == HealthType.doubleSupportTime.siUnit)
  }

  @Test func aBodyFatQuantityIsStoredAsAFraction() throws {
    let percentage = HKQuantity(unit: .percent(), doubleValue: 0.224)
    #expect(try HealthKitMapping.storedValue(percentage, for: .bodyFatPercentage) == 0.224)
    #expect(HKUnit.percent().unitString == HealthType.bodyFatPercentage.siUnit)
  }

  @Test func aLeanBodyMassInPoundsIsStoredInKilograms() throws {
    let pounds = HKQuantity(unit: .pound(), doubleValue: 154.324)
    let kilograms = try HealthKitMapping.storedValue(pounds, for: .leanBodyMass)
    #expect(abs(kilograms - 70) < 0.001)
    let native = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: 55.9)
    #expect(try HealthKitMapping.storedValue(native, for: .leanBodyMass) == 55.9)
    #expect(HKUnit.gramUnit(with: .kilo).unitString == HealthType.leanBodyMass.siUnit)
  }

  @Test func aBodyMassIndexQuantityIsStoredAsACount() throws {
    let index = HKQuantity(unit: .count(), doubleValue: 23.5)
    #expect(try HealthKitMapping.storedValue(index, for: .bodyMassIndex) == 23.5)
    #expect(HKUnit.count().unitString == HealthType.bodyMassIndex.siUnit)
  }

  @Test func bodyCompositionInAnIncompatibleUnitIsAnErrorNotACrash() {
    // Percent against count isn't tested: both are dimensionless, so HealthKit may treat them as compatible.
    let kilograms = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: 55.9)
    let count = HKQuantity(unit: .count(), doubleValue: 23.5)
    #expect(throws: HealthKitMappingError.self) { try HealthKitMapping.storedValue(kilograms, for: .bodyFatPercentage) }
    #expect(throws: HealthKitMappingError.self) { try HealthKitMapping.storedValue(count, for: .leanBodyMass) }
    #expect(throws: HealthKitMappingError.self) { try HealthKitMapping.storedValue(kilograms, for: .bodyMassIndex) }
  }

  @Test func flowValuesBecomeTheirNames() {
    // HKCategoryValueVaginalBleeding raw values (iOS 18), the same as the deprecated HKCategoryValueMenstrualFlow.
    #expect(HealthKitMapping.categoryValueName(rawValue: 1, for: .menstrualFlow) == "unspecified")
    #expect(HealthKitMapping.categoryValueName(rawValue: 2, for: .menstrualFlow) == "light")
    #expect(HealthKitMapping.categoryValueName(rawValue: 3, for: .menstrualFlow) == "medium")
    #expect(HealthKitMapping.categoryValueName(rawValue: 4, for: .menstrualFlow) == "heavy")
    #expect(HealthKitMapping.categoryValueName(rawValue: 5, for: .menstrualFlow) == "none")
    #expect(HealthKitMapping.categoryValueName(rawValue: 99, for: .menstrualFlow) == "unknown(99)")
    #expect(HKCategoryValueVaginalBleeding.heavy.rawValue == 4)
  }

  @Test func spottingAndSleepKeepTheirOwnNames() {
    #expect(
      HealthKitMapping.categoryValueName(rawValue: HKCategoryValue.notApplicable.rawValue, for: .spotting)
        == "notApplicable")
    #expect(
      HealthKitMapping.categoryValueName(rawValue: HKCategoryValueSleepAnalysis.asleepREM.rawValue, for: .sleep)
        == "asleepREM")
  }

  @Test func theCycleStartFlagIsStoredAsOne() {
    #expect(CycleDayRule.menstrualCycleStartMetadataKey == HKMetadataKeyMenstrualCycleStart)
    #expect(
      HealthKitMapping.stringMetadata([HKMetadataKeyMenstrualCycleStart: NSNumber(value: true)])[
        HKMetadataKeyMenstrualCycleStart] == "1")
  }

  @Test func everyActivityRawValueHasTheExpectedName() {
    #expect(workoutActivityFixture.count == 86)
    for entry in workoutActivityFixture {
      #expect(
        HealthKitMapping.workoutActivityName(rawValue: entry.rawValue) == (entry.name ?? "unknown(\(entry.rawValue))"))
    }
    #expect(workoutActivityFixture.filter { $0.name != nil }.count == 84)
    #expect(HealthKitMapping.workoutActivityName(rawValue: 9999) == "unknown(9999)")
    #expect(HealthKitMapping.workoutActivityName(rawValue: 14) == "dance")
    #expect(HealthKitMapping.workoutActivityName(rawValue: 15) == "danceInspiredTraining")
    #expect(HealthKitMapping.workoutActivityName(rawValue: 30) == "mixedMetabolicCardioTraining")
    #expect(Set(HealthKitMapping.workoutActivityCatalog.map(\.name)).count == 84)
  }

  @Test func workoutsMapToTheWorkoutType() {
    #expect(HealthKitMapping.sampleType(for: .workouts) == HKObjectType.workoutType())
    #expect(HealthKitMapping.storedUnit(for: .workouts) == nil)
    #expect(HealthKitMapping.statisticUnit(for: .workouts) == nil)
  }

  @Test func workoutsBringTheSixDistanceTypes() {
    let readTypes = HealthKitMapping.readTypes(for: [.workouts])
    #expect(readTypes.count == 9)
    #expect(readTypes.contains(HKObjectType.workoutType()))
    for identifier: HKQuantityTypeIdentifier in [
      .distanceRowing, .distancePaddleSports, .distanceSkatingSports, .distanceDownhillSnowSports,
      .distanceCrossCountrySkiing, .distanceWheelchair,
    ] {
      #expect(readTypes.contains(HKQuantityType(identifier)))
    }
    #expect(HealthKitMapping.readTypes(for: [.steps]).count == 1)
    let expectedTotalsIdentifiers: Set<HKQuantityTypeIdentifier> = [
      .distanceWalkingRunning, .distanceCycling, .distanceSwimming,
      .distanceRowing, .distancePaddleSports, .distanceSkatingSports,
      .distanceDownhillSnowSports, .distanceCrossCountrySkiing, .distanceWheelchair,
    ]
    #expect(HealthKitMapping.workoutDistanceIdentifiers.count == 9)
    #expect(Set(HealthKitMapping.workoutDistanceIdentifiers) == expectedTotalsIdentifiers)
  }

  @Test func workoutsBringTheTwoEffortTypes() {
    let workoutTypes = HealthKitMapping.readTypes(for: [.workouts])
    #expect(workoutTypes.contains(HKQuantityType(.workoutEffortScore)))
    #expect(workoutTypes.contains(HKQuantityType(.estimatedWorkoutEffortScore)))
    let stepTypes = HealthKitMapping.readTypes(for: [.steps])
    #expect(!stepTypes.contains(HKQuantityType(.workoutEffortScore)))
    #expect(!stepTypes.contains(HKQuantityType(.estimatedWorkoutEffortScore)))
    #expect(HealthKitMapping.workoutEffortReadTypes.count == 2)
  }
}
