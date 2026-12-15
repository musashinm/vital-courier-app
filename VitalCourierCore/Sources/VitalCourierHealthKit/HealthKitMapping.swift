import Foundation
import HealthKit
import VitalCourierCore

public enum HealthKitMappingError: Error, Equatable {
  case unexpectedSampleClass(String)
  case incompatibleUnit(String)
  case unreadableAnchor
}

/// Pure HealthKit ↔ core conversions. Nothing here touches `HKHealthStore`, so all of it is tested on the Mac.
public enum HealthKitMapping {
  // swiftlint:disable:next cyclomatic_complexity - one case per health type
  public static func sampleType(for type: HealthType) -> HKSampleType {
    switch type {
    case .steps: HKQuantityType(.stepCount)
    case .exerciseMinutes: HKQuantityType(.appleExerciseTime)
    case .activeEnergy: HKQuantityType(.activeEnergyBurned)
    case .walkingRunningDistance: HKQuantityType(.distanceWalkingRunning)
    case .cyclingDistance: HKQuantityType(.distanceCycling)
    case .swimmingDistance: HKQuantityType(.distanceSwimming)
    case .workouts: HKObjectType.workoutType()
    case .restingEnergy: HKQuantityType(.basalEnergyBurned)
    case .flightsClimbed: HKQuantityType(.flightsClimbed)
    case .standMinutes: HKQuantityType(.appleStandTime)
    case .physicalEffort: HKQuantityType(.physicalEffort)
    case .timeInDaylight: HKQuantityType(.timeInDaylight)
    case .walkingSpeed: HKQuantityType(.walkingSpeed)
    case .walkingStepLength: HKQuantityType(.walkingStepLength)
    case .walkingAsymmetry: HKQuantityType(.walkingAsymmetryPercentage)
    case .doubleSupportTime: HKQuantityType(.walkingDoubleSupportPercentage)
    case .restingHeartRate: HKQuantityType(.restingHeartRate)
    case .walkingHeartRateAverage: HKQuantityType(.walkingHeartRateAverage)
    case .heartRate: HKQuantityType(.heartRate)
    case .heartRateVariability: HKQuantityType(.heartRateVariabilitySDNN)
    case .heartRateRecovery: HKQuantityType(.heartRateRecoveryOneMinute)
    case .cardioFitness: HKQuantityType(.vo2Max)
    case .respiratoryRate: HKQuantityType(.respiratoryRate)
    case .breathingDisturbances: HKQuantityType(.appleSleepingBreathingDisturbances)
    case .bloodGlucose: HKQuantityType(.bloodGlucose)
    case .bloodOxygen: HKQuantityType(.oxygenSaturation)
    case .sleep: HKCategoryType(.sleepAnalysis)
    case .weight: HKQuantityType(.bodyMass)
    case .bodyFatPercentage: HKQuantityType(.bodyFatPercentage)
    case .leanBodyMass: HKQuantityType(.leanBodyMass)
    case .bodyMassIndex: HKQuantityType(.bodyMassIndex)
    case .wristTemperature: HKQuantityType(.appleSleepingWristTemperature)
    case .menstrualFlow: HKCategoryType(.menstrualFlow)
    case .spotting: HKCategoryType(.intermenstrualBleeding)
    }
  }

  /// The types Vital Courier asks to read: the base types, plus the cycle types while Cycle tracking is on. Nothing else (design §2; HIG HealthKit page).
  public static func readTypes(for types: [HealthType]) -> Set<HKObjectType> {
    var readTypes = Set<HKObjectType>(types.map { sampleType(for: $0) })
    if types.contains(.workouts) {
      readTypes.formUnion(workoutDistanceReadTypes)
      readTypes.formUnion(workoutEffortReadTypes)
    }
    return readTypes
  }

  /// The base types, asked for during onboarding.
  public static var readTypes: Set<HKObjectType> {
    readTypes(for: HealthType.baseTypes)
  }

  // The export unit samples are stored in (`HealthType.siUnit`). Categories have none.
  // swiftlint:disable:next cyclomatic_complexity - one case per stored unit
  public static func storedUnit(for type: HealthType) -> HKUnit? {
    switch type {
    case .steps, .flightsClimbed, .breathingDisturbances, .bodyMassIndex: .count()
    case .exerciseMinutes, .standMinutes, .timeInDaylight, .heartRateVariability: .second()
    case .activeEnergy, .restingEnergy: .joule()
    case .walkingRunningDistance, .cyclingDistance, .swimmingDistance, .walkingStepLength: .meter()
    case .walkingSpeed: .meter().unitDivided(by: .second())
    case .cardioFitness:
      .literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .minute()))
    case .physicalEffort:
      .kilocalorie().unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .hour()))
    case .wristTemperature: .degreeCelsius()
    case .restingHeartRate, .walkingHeartRateAverage, .heartRate, .heartRateRecovery, .respiratoryRate:
      .count().unitDivided(by: .second())
    case .bloodGlucose: .gram().unitDivided(by: .liter())
    case .bloodOxygen, .walkingAsymmetry, .doubleSupportTime, .bodyFatPercentage: .percent()
    case .weight, .leanBodyMass: .gramUnit(with: .kilo)
    case .sleep, .menstrualFlow, .spotting, .workouts: nil
    }
  }

  // Daily values (spec, Daily values): steps as a count, exercise in minutes, active energy in kilocalories (sum), walking and running distance in kilometres (sum), cycling distance in kilometres (sum), swimming distance in metres (sum), resting energy in kilocalories (sum), flights climbed as a count (sum), stand time in minutes (sum), time in daylight in minutes (sum), walking speed in kilometres per hour (average), walking step length in centimetres (average), walking asymmetry and double support time as 0–1 fractions (average; the note scales them to percent), cardio fitness (VO2 max) in ml/(kg·min) (average), heart rate variability (SDNN) in milliseconds (average, minimum and maximum), heart rate recovery in beats per minute (average), resting heart rate and walking heart rate average in beats per minute, heart rate in beats per minute (average, minimum and maximum), respiratory rate in breaths per minute (average, minimum and maximum), blood glucose in mg/dL (average, minimum and maximum), physical effort in METs, kcal/(kg·hr) (average, minimum and maximum), blood oxygen as a 0–1 fraction (average, minimum and maximum; the note scales it to percent).
  // swiftlint:disable:next cyclomatic_complexity - one case per statistic unit
  public static func statisticUnit(for type: HealthType) -> HKUnit? {
    switch type {
    case .steps, .flightsClimbed: .count()
    case .exerciseMinutes, .standMinutes, .timeInDaylight: .minute()
    case .activeEnergy, .restingEnergy: .kilocalorie()
    case .walkingRunningDistance, .cyclingDistance: .meterUnit(with: .kilo)
    case .swimmingDistance: .meter()
    case .walkingSpeed: .meterUnit(with: .kilo).unitDivided(by: .hour())
    case .walkingStepLength: .meterUnit(with: .centi)
    case .cardioFitness:
      .literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .minute()))
    case .physicalEffort:
      .kilocalorie().unitDivided(by: .gramUnit(with: .kilo).unitMultiplied(by: .hour()))
    case .heartRateVariability: .secondUnit(with: .milli)
    case .restingHeartRate, .walkingHeartRateAverage, .heartRate, .heartRateRecovery, .respiratoryRate:
      .count().unitDivided(by: .minute())
    case .bloodGlucose: .gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
    case .bloodOxygen, .walkingAsymmetry, .doubleSupportTime: .percent()
    case .weight, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex, .wristTemperature, .breathingDisturbances, .sleep,
      .menstrualFlow, .spotting, .workouts:
      nil
    }
  }

  /// `doubleValue(for:)` raises an Objective-C exception on an incompatible unit, so the check comes first.
  public static func storedValue(_ quantity: HKQuantity, for type: HealthType) throws -> Double {
    guard let unit = storedUnit(for: type), quantity.is(compatibleWith: unit) else {
      throw HealthKitMappingError.incompatibleUnit("\(type.rawValue): \(quantity)")
    }
    return quantity.doubleValue(for: unit)
  }

  /// Every named category value the app exports, with HealthKit's raw integer. A raw value missing here comes out as `unknown(<n>)`. Documented in `SCHEMA.md` §6.
  public static let categoryValueCatalog: [HealthType: [(rawValue: Int, name: String)]] = [
    .sleep: [
      (HKCategoryValueSleepAnalysis.inBed.rawValue, "inBed"),
      (HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, "asleepUnspecified"),
      (HKCategoryValueSleepAnalysis.awake.rawValue, "awake"),
      (HKCategoryValueSleepAnalysis.asleepCore.rawValue, "asleepCore"),
      (HKCategoryValueSleepAnalysis.asleepDeep.rawValue, "asleepDeep"),
      (HKCategoryValueSleepAnalysis.asleepREM.rawValue, "asleepREM"),
    ],
    .menstrualFlow: [
      (HKCategoryValueVaginalBleeding.unspecified.rawValue, "unspecified"),
      (HKCategoryValueVaginalBleeding.light.rawValue, "light"),
      (HKCategoryValueVaginalBleeding.medium.rawValue, "medium"),
      (HKCategoryValueVaginalBleeding.heavy.rawValue, "heavy"),
      (HKCategoryValueVaginalBleeding.none.rawValue, "none"),
    ],
    .spotting: [
      (HKCategoryValue.notApplicable.rawValue, "notApplicable")
    ],
  ]

  private static func categoryValueName(rawValue: Int, catalogType: HealthType) -> String {
    let match = categoryValueCatalog[catalogType]?.first { $0.rawValue == rawValue }
    return match?.name ?? "unknown(\(rawValue))"
  }

  /// The strings `SleepAggregator` and the JSON use.
  public static func sleepValueName(rawValue: Int) -> String {
    categoryValueName(rawValue: rawValue, catalogType: .sleep)
  }

  /// The string a category sample is stored and exported as. Only category types reach this.
  public static func categoryValueName(rawValue: Int, for type: HealthType) -> String {
    switch type {
    case .menstrualFlow: menstrualFlowValueName(rawValue: rawValue)
    case .spotting: categoryValueName(rawValue: rawValue, catalogType: .spotting)
    case .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
      .workouts, .restingEnergy, .flightsClimbed, .standMinutes, .physicalEffort, .timeInDaylight, .walkingSpeed,
      .walkingStepLength,
      .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage, .heartRate,
      .heartRateVariability, .heartRateRecovery,
      .cardioFitness, .respiratoryRate, .breathingDisturbances, .bloodGlucose, .bloodOxygen, .sleep, .weight,
      .bodyFatPercentage, .leanBodyMass, .bodyMassIndex, .wristTemperature:
      sleepValueName(rawValue: rawValue)
    }
  }

  /// The strings the cycle daily rule and the JSON use (Cycle Tracking Spec, Types).
  public static func menstrualFlowValueName(rawValue: Int) -> String {
    categoryValueName(rawValue: rawValue, catalogType: .menstrualFlow)
  }

  public static func stringMetadata(_ metadata: [String: Any]?) -> [String: String] {
    guard let metadata else { return [:] }
    var strings: [String: String] = [:]
    for (key, value) in metadata {
      strings[key] = string(from: value)
    }
    return strings
  }

  static func string(from value: Any) -> String {
    switch value {
    case let text as String: text
    case let date as Date: date.formatted(.iso8601)
    case let quantity as HKQuantity: quantity.description
    case let number as NSNumber: number.stringValue
    default: String(describing: value)
    }
  }

  /// `HKMetadataKeyTimeZone`, when present and a real zone (spec, Day assignment).
  public static func timeZoneIdentifier(in metadata: [String: Any]?) -> String? {
    guard let identifier = metadata?[HKMetadataKeyTimeZone] as? String, TimeZone(identifier: identifier) != nil else {
      return nil
    }
    return identifier
  }

  // swiftlint:disable:next function_parameter_count - explicit parameters; bundling them is a separate refactor
  public static func makeSample(
    uuid: UUID,
    type: HealthType,
    start: Date,
    end: Date,
    value: SampleValue,
    sourceName: String,
    deviceName: String?,
    metadata: [String: Any]?
  ) -> HealthSample {
    HealthSample(
      uuid: uuid,
      type: type,
      start: start,
      end: end,
      value: value,
      source: sourceName,
      device: deviceName,
      metadata: stringMetadata(metadata),
      timeZoneIdentifier: timeZoneIdentifier(in: metadata)
    )
  }

  public static func anchorData(_ anchor: HKQueryAnchor) throws -> Data {
    try NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true)
  }

  public static func queryAnchor(from data: Data) throws -> HKQueryAnchor {
    guard let anchor = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data) else {
      throw HealthKitMappingError.unreadableAnchor
    }
    return anchor
  }
}
