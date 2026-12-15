import Foundation

public enum HealthType: String, CaseIterable, Sendable, Codable {
  case steps
  case exerciseMinutes
  case activeEnergy
  case walkingRunningDistance
  case cyclingDistance
  case swimmingDistance
  case workouts
  case restingEnergy
  case flightsClimbed
  case standMinutes
  case physicalEffort
  case timeInDaylight
  case walkingSpeed
  case walkingStepLength
  case walkingAsymmetry
  case doubleSupportTime
  case restingHeartRate
  case walkingHeartRateAverage
  case heartRate
  case heartRateVariability
  case heartRateRecovery
  case cardioFitness
  case respiratoryRate
  case breathingDisturbances
  case bloodGlucose
  case bloodOxygen
  case sleep
  case weight
  case bodyFatPercentage
  case leanBodyMass
  case bodyMassIndex
  case wristTemperature
  case menstrualFlow
  case spotting

  /// Whether Home warns when the type's stored days stop arriving. The types the person adds by hand, and the two cycle types, never warn. No `default`, so a new type has to be classified.
  public var warnsWhenSilent: Bool {
    switch self {
    case .weight, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex, .bloodGlucose, .menstrualFlow, .spotting,
      .workouts:
      false
    case .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
      .restingEnergy, .flightsClimbed, .standMinutes, .physicalEffort, .timeInDaylight, .walkingSpeed,
      .walkingStepLength, .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage,
      .heartRate,
      .heartRateVariability, .heartRateRecovery, .cardioFitness, .respiratoryRate, .breathingDisturbances,
      .bloodOxygen, .sleep, .wristTemperature:
      true
    }
  }

  /// The types every install exports.
  public static let baseTypes: [HealthType] = [
    .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance, .workouts,
    .restingEnergy, .flightsClimbed, .standMinutes, .physicalEffort, .timeInDaylight, .walkingSpeed,
    .walkingStepLength, .walkingAsymmetry, .doubleSupportTime, .restingHeartRate, .walkingHeartRateAverage, .heartRate,
    .heartRateVariability, .heartRateRecovery, .cardioFitness, .respiratoryRate, .breathingDisturbances, .bloodGlucose,
    .bloodOxygen, .sleep, .weight, .bodyFatPercentage, .leanBodyMass,
    .bodyMassIndex, .wristTemperature,
  ]
  /// Exported only while Cycle tracking is on (Cycle Tracking Spec).
  public static let cycleTypes: [HealthType] = [.menstrualFlow, .spotting]

  /// One sample a night that counts on its wake day, the day its `end` falls on in the sample's zone, like sleep (VO2 Max, Walking Speed and Wrist Temperature Spec and Time in Daylight and Breathing Disturbances Spec, Day assignment).
  public static let nightlySampleTypes: [HealthType] = [.wristTemperature, .breathingDisturbances]

  /// The types the app reads, observes, exports and lists.
  public static func enabledTypes(cycleTrackingEnabled: Bool) -> [HealthType] {
    cycleTrackingEnabled ? baseTypes + cycleTypes : baseTypes
  }

  /// The enabled types Health has been asked about, in enabled order: the ones the observer may watch.
  public static func observedTypes(enabled: [HealthType], askedAbout: Set<HealthType>) -> [HealthType] {
    enabled.filter(askedAbout.contains)
  }

  /// Folder name under `Vital Courier/json/`.
  public var folderName: String {
    switch self {
    case .steps: "steps"
    case .exerciseMinutes: "exercise-minutes"
    case .activeEnergy: "active-energy"
    case .walkingRunningDistance: "walking-running-distance"
    case .cyclingDistance: "cycling-distance"
    case .swimmingDistance: "swimming-distance"
    case .workouts: "workouts"
    case .restingEnergy: "resting-energy"
    case .flightsClimbed: "flights-climbed"
    case .standMinutes: "stand-minutes"
    case .physicalEffort: "physical-effort"
    case .timeInDaylight: "time-in-daylight"
    case .walkingSpeed: "walking-speed"
    case .walkingStepLength: "walking-step-length"
    case .walkingAsymmetry: "walking-asymmetry"
    case .doubleSupportTime: "double-support-time"
    case .restingHeartRate: "resting-heart-rate"
    case .walkingHeartRateAverage: "walking-heart-rate-average"
    case .heartRate: "heart-rate"
    case .heartRateVariability: "heart-rate-variability"
    case .heartRateRecovery: "heart-rate-recovery"
    case .cardioFitness: "cardio-fitness"
    case .respiratoryRate: "respiratory-rate"
    case .breathingDisturbances: "breathing-disturbances"
    case .bloodGlucose: "blood-glucose"
    case .bloodOxygen: "blood-oxygen"
    case .sleep: "sleep"
    case .weight: "weight"
    case .bodyFatPercentage: "body-fat-percentage"
    case .leanBodyMass: "lean-body-mass"
    case .bodyMassIndex: "body-mass-index"
    case .wristTemperature: "wrist-temperature"
    case .menstrualFlow: "menstrual-flow"
    case .spotting: "spotting"
    }
  }

  /// Export unit written to the JSON `unit` field (see SCHEMA.md). Sample values are stored in this unit.
  public var siUnit: String {
    switch self {
    case .steps, .flightsClimbed, .breathingDisturbances, .bodyMassIndex: "count"
    case .exerciseMinutes, .standMinutes, .timeInDaylight, .heartRateVariability: "s"
    case .activeEnergy, .restingEnergy: "J"
    case .walkingRunningDistance, .cyclingDistance, .swimmingDistance, .walkingStepLength: "m"
    case .walkingSpeed: "m/s"
    case .cardioFitness: "ml/(kg*min)"
    case .physicalEffort: "kcal/(kg*hr)"
    case .wristTemperature: "degC"
    case .restingHeartRate, .walkingHeartRateAverage, .heartRate, .heartRateRecovery, .respiratoryRate: "count/s"
    case .bloodGlucose: "g/L"
    case .bloodOxygen, .walkingAsymmetry, .doubleSupportTime, .bodyFatPercentage: "%"
    case .sleep, .menstrualFlow, .spotting, .workouts: "category"
    case .weight, .leanBodyMass: "kg"
    }
  }

  /// How the daily value is built from HealthKit's statistics query; nil for types that don't use it. One exhaustive switch, so a new type has to be classified to compile (Exercise Minutes Spec, Statistics query).
  public var statisticsAggregation: StatisticsAggregation? {
    switch self {
    case .steps, .exerciseMinutes, .activeEnergy, .walkingRunningDistance, .cyclingDistance, .swimmingDistance,
      .restingEnergy, .flightsClimbed, .standMinutes, .timeInDaylight:
      .sum
    case .walkingSpeed, .walkingStepLength, .walkingAsymmetry, .doubleSupportTime, .restingHeartRate,
      .walkingHeartRateAverage, .heartRateRecovery, .cardioFitness:
      .average
    case .heartRate, .heartRateVariability, .respiratoryRate, .bloodGlucose, .bloodOxygen, .physicalEffort:
      .averageMinMax
    case .sleep, .weight, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex, .wristTemperature,
      .breathingDisturbances, .menstrualFlow, .spotting, .workouts:
      nil
    }
  }

  /// The statistics query splits a sample across every day it overlaps, so these types dirty every overlapped day.
  public var usesStatisticsQuery: Bool { statisticsAggregation != nil }
}

public enum StatisticsAggregation: Sendable, Equatable {
  case sum
  case average
  /// The day's average plus its minimum and maximum, from one query (Respiratory Rate Spec, Statistics query).
  case averageMinMax
}

public enum SampleValue: Sendable, Equatable {
  case quantity(Double)
  case category(String)
}

extension SampleValue: Codable {
  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    do {
      self = .quantity(try container.decode(Double.self))
    } catch DecodingError.typeMismatch {
      self = .category(try container.decode(String.self))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .quantity(let number): try container.encode(number)
    case .category(let text): try container.encode(text)
    }
  }
}

/// What HealthKit knows about one workout, in SI units: seconds, joules, metres and count/s. Every field but `duration` is nil when Health has no statistic for it.
public struct WorkoutTotals: Sendable, Equatable, Encodable {
  public var duration: Double
  public var activeEnergy: Double?
  public var distance: Double?
  public var heartRateAverage: Double?
  public var heartRateMaximum: Double?
  /// The user's own effort rating, nil when there is none.
  public var effortScore: Double?
  /// Apple's estimate of the effort, nil when there is none.
  public var estimatedEffortScore: Double?
  /// False when HealthKit wasn't asked for the efforts, so the two effort fields mean nothing. Never stored or encoded (Workout Effort Scores Spec, Pre-sheet gate).
  public var effortsRead: Bool

  public init(
    duration: Double,
    activeEnergy: Double? = nil,
    distance: Double? = nil,
    heartRateAverage: Double? = nil,
    heartRateMaximum: Double? = nil,
    effortScore: Double? = nil,
    estimatedEffortScore: Double? = nil,
    effortsRead: Bool = true
  ) {
    self.duration = duration
    self.activeEnergy = activeEnergy
    self.distance = distance
    self.heartRateAverage = heartRateAverage
    self.heartRateMaximum = heartRateMaximum
    self.effortScore = effortScore
    self.estimatedEffortScore = estimatedEffortScore
    self.effortsRead = effortsRead
  }

  private enum CodingKeys: String, CodingKey {
    case duration, activeEnergy, distance, heartRateAverage, heartRateMaximum, effortScore, estimatedEffortScore
  }

  /// Whether a fresh HealthKit read of this workout differs from these stored totals. The efforts count only when the fresh read looked them up (Workout Effort Scores Spec, Pre-sheet gate).
  public func isChanged(by fresh: WorkoutTotals?) -> Bool {
    guard var comparable = fresh else { return true }
    if !comparable.effortsRead {
      comparable.effortScore = effortScore
      comparable.estimatedEffortScore = estimatedEffortScore
    }
    comparable.effortsRead = effortsRead
    return comparable != self
  }

  /// Writes all seven keys, `null` for a missing total.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(duration, forKey: .duration)
    try container.encode(activeEnergy, forKey: .activeEnergy)
    try container.encode(distance, forKey: .distance)
    try container.encode(heartRateAverage, forKey: .heartRateAverage)
    try container.encode(heartRateMaximum, forKey: .heartRateMaximum)
    try container.encode(effortScore, forKey: .effortScore)
    try container.encode(estimatedEffortScore, forKey: .estimatedEffortScore)
  }
}

public struct HealthSample: Sendable, Equatable {
  public var uuid: UUID
  public var type: HealthType
  public var start: Date
  public var end: Date
  public var value: SampleValue
  public var source: String
  public var device: String?
  public var metadata: [String: String]
  /// From `HKMetadataKeyTimeZone` when HealthKit has it. Samples read back from `LocalStore` carry the zone their day was computed in.
  public var timeZoneIdentifier: String?
  /// The totals of a `workouts` sample; nil for every other type.
  public var workout: WorkoutTotals?

  public init(
    uuid: UUID,
    type: HealthType,
    start: Date,
    end: Date,
    value: SampleValue,
    source: String,
    device: String?,
    metadata: [String: String],
    timeZoneIdentifier: String?,
    workout: WorkoutTotals? = nil
  ) {
    self.uuid = uuid
    self.type = type
    self.start = start
    self.end = end
    self.value = value
    self.source = source
    self.device = device
    self.metadata = metadata
    self.timeZoneIdentifier = timeZoneIdentifier
    self.workout = workout
  }
}

public struct HealthChanges: Sendable, Equatable {
  public var added: [HealthSample]
  public var deletedUUIDs: [UUID]
  /// Nil when there is no anchor to save (Verify batches).
  public var newAnchor: Data?
  /// True when the source stopped at its batch limit: call `changes(for:since:)` again with `newAnchor`.
  public var hasMore: Bool

  public init(added: [HealthSample] = [], deletedUUIDs: [UUID] = [], newAnchor: Data? = nil, hasMore: Bool = false) {
    self.added = added
    self.deletedUUIDs = deletedUUIDs
    self.newAnchor = newAnchor
    self.hasMore = hasMore
  }
}
