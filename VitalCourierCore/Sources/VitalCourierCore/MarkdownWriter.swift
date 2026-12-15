import Foundation

public struct DailySummary: Equatable, Sendable {
  public var day: DayKey
  public var steps: Double?
  public var exerciseMinutes: Double?
  /// Kilocalories.
  public var activeEnergyKcal: Double?
  /// Kilometres.
  public var walkingRunningDistanceKm: Double?
  /// Kilometres: the day's sum.
  public var cyclingDistanceKm: Double?
  /// Metres: the day's sum.
  public var swimmingDistanceMetres: Double?
  /// Kilocalories.
  public var restingEnergyKcal: Double?
  public var flightsClimbed: Double?
  /// Minutes.
  public var standMinutes: Double?
  /// METs (`kcal/(kg*hr)`): the day's average, lowest and highest reading.
  public var physicalEffortMETs: Double?
  public var physicalEffortMETsMin: Double?
  public var physicalEffortMETsMax: Double?
  /// Minutes: the day's sum.
  public var timeInDaylightMinutes: Double?
  /// Kilometres per hour: the day's average.
  public var walkingSpeedKmh: Double?
  /// Centimetres: the day's average.
  public var walkingStepLengthCm: Double?
  /// Percent (0–100): the day's average.
  public var walkingAsymmetryPercent: Double?
  /// Percent (0–100): the day's average.
  public var doubleSupportPercent: Double?
  public var restingHeartRateBPM: Double?
  public var walkingHeartRateAverageBPM: Double?
  /// Beats per minute: the day's average, lowest and highest reading.
  public var heartRateBPM: Double?
  public var heartRateBPMMin: Double?
  public var heartRateBPMMax: Double?
  /// Milliseconds: the day's average, lowest and highest SDNN reading.
  public var heartRateVariabilityMs: Double?
  public var heartRateVariabilityMsMin: Double?
  public var heartRateVariabilityMsMax: Double?
  /// Beats per minute: how far the heart rate drops in the minute after exercise, the day's average.
  public var heartRateRecoveryBPM: Double?
  /// ml/(kg·min): the day's average.
  public var vo2Max: Double?
  /// Breaths per minute: the day's average, lowest and highest reading.
  public var respiratoryRate: Double?
  public var respiratoryRateMin: Double?
  public var respiratoryRateMax: Double?
  /// Breathing disturbances: HealthKit's count, an estimated rate per hour of sleep. The night's sample, on its wake day.
  public var breathingDisturbances: Double?
  /// mg/dL: the day's average, lowest and highest reading.
  public var bloodGlucoseMgDl: Double?
  public var bloodGlucoseMgDlMin: Double?
  public var bloodGlucoseMgDlMax: Double?
  /// Percent (0–100): the day's lowest and highest reading. No average: Health shows the day as a range (Blood Oxygen Spec, Decisions).
  public var bloodOxygenPercentMin: Double?
  public var bloodOxygenPercentMax: Double?
  public var sleepHours: Double?
  public var sleepDeepHours: Double?
  public var sleepREMHours: Double?
  public var sleepSource: String?
  public var weightKg: Double?
  /// Percent (0–100); the stored value is HealthKit's 0–1 fraction.
  public var bodyFatPercent: Double?
  public var leanBodyMassKg: Double?
  /// Body mass index (kg/m²), as stored by a scale, another app or a manual entry;
  /// never computed (Body Fat, Lean Body Mass and BMI Spec).
  public var bodyMassIndex: Double?
  /// °C, absolute (the Health app shows it against a baseline HealthKit doesn't expose).
  public var wristTemperatureCelsius: Double?
  public var menstrualFlow: String?
  public var periodStart = false
  public var spotting = false
  /// The day's kept workouts, in start order (Workouts Spec, Duplicates). The note's three workout keys and its body come from this list.
  public var workouts: [WorkoutNoteEntry] = []

  public init(day: DayKey) {
    self.day = day
  }

  public init(day: DayKey, values: [HealthType: DailyValue], cycle: CycleDay? = nil, workouts: [WorkoutNoteEntry] = [])
  {
    self.day = day
    self.workouts = workouts
    steps = values[.steps]?.value
    exerciseMinutes = values[.exerciseMinutes]?.value
    activeEnergyKcal = values[.activeEnergy]?.value
    walkingRunningDistanceKm = values[.walkingRunningDistance]?.value
    cyclingDistanceKm = values[.cyclingDistance]?.value
    swimmingDistanceMetres = values[.swimmingDistance]?.value
    restingEnergyKcal = values[.restingEnergy]?.value
    flightsClimbed = values[.flightsClimbed]?.value
    standMinutes = values[.standMinutes]?.value
    physicalEffortMETs = values[.physicalEffort]?.value
    physicalEffortMETsMin = values[.physicalEffort]?.minimum
    physicalEffortMETsMax = values[.physicalEffort]?.maximum
    timeInDaylightMinutes = values[.timeInDaylight]?.value
    walkingSpeedKmh = values[.walkingSpeed]?.value
    walkingStepLengthCm = values[.walkingStepLength]?.value
    // The stored values are HealthKit's 0–1 fractions; the note reads in percent.
    walkingAsymmetryPercent = values[.walkingAsymmetry].map { $0.value * 100 }
    doubleSupportPercent = values[.doubleSupportTime].map { $0.value * 100 }
    restingHeartRateBPM = values[.restingHeartRate]?.value
    walkingHeartRateAverageBPM = values[.walkingHeartRateAverage]?.value
    heartRateBPM = values[.heartRate]?.value
    heartRateBPMMin = values[.heartRate]?.minimum
    heartRateBPMMax = values[.heartRate]?.maximum
    heartRateVariabilityMs = values[.heartRateVariability]?.value
    heartRateVariabilityMsMin = values[.heartRateVariability]?.minimum
    heartRateVariabilityMsMax = values[.heartRateVariability]?.maximum
    heartRateRecoveryBPM = values[.heartRateRecovery]?.value
    vo2Max = values[.cardioFitness]?.value
    respiratoryRate = values[.respiratoryRate]?.value
    respiratoryRateMin = values[.respiratoryRate]?.minimum
    respiratoryRateMax = values[.respiratoryRate]?.maximum
    breathingDisturbances = values[.breathingDisturbances]?.value
    bloodGlucoseMgDl = values[.bloodGlucose]?.value
    bloodGlucoseMgDlMin = values[.bloodGlucose]?.minimum
    bloodGlucoseMgDlMax = values[.bloodGlucose]?.maximum
    // The stored value is HealthKit's 0–1 fraction; the note reads in percent.
    bloodOxygenPercentMin = values[.bloodOxygen]?.minimum.map { $0 * 100 }
    bloodOxygenPercentMax = values[.bloodOxygen]?.maximum.map { $0 * 100 }
    sleepHours = values[.sleep]?.value
    sleepDeepHours = values[.sleep]?.deepHours
    sleepREMHours = values[.sleep]?.remHours
    sleepSource = values[.sleep]?.source
    weightKg = values[.weight]?.value
    // The stored value is HealthKit's 0–1 fraction; the note reads in percent.
    bodyFatPercent = values[.bodyFatPercentage].map { $0.value * 100 }
    leanBodyMassKg = values[.leanBodyMass]?.value
    bodyMassIndex = values[.bodyMassIndex]?.value
    wristTemperatureCelsius = values[.wristTemperature]?.value
    menstrualFlow = cycle?.flow
    periodStart = cycle?.periodStart ?? false
    spotting = cycle?.spotting ?? false
  }
}

public enum MarkdownWriter {
  /// The folder README. It lists only the formats the app writes now.
  public static func readme(formats: Set<ExportFormat>) -> String {
    var lines = [
      "# Vital Courier",
      "",
      "Vital Courier writes and owns everything in this folder. Any edit made here gets overwritten the next time the app exports, so keep your own notes somewhere else.",
      "",
    ]
    if formats.contains(.json) {
      lines.append("- `json/<type>/<YYYY-MM>.json` holds every raw sample of one type for one month.")
    }
    if formats.contains(.markdown) {
      lines.append("- `daily/<YYYY-MM-DD>.md` holds one note per day with that day's values as properties.")
    }
    if formats.contains(.csv) {
      lines.append(
        "- `csv/<type>/<YYYY-MM>.csv` holds the same samples as the JSON file, one row each, with a header row. Excel in some languages, Brazilian Portuguese among them, may put everything in one column or garble accents; Numbers, Google Sheets and pandas read it fine."
      )
    }
    lines.append("")
    lines.append(
      "Every file name, property and field is described in https://github.com/musashinm/vital-courier-app/blob/main/SCHEMA.md."
    )
    return lines.joined(separator: "\n") + "\n"
  }

  /// Every key a daily note can emit, in file order. Adding a key to `note(for:)` means adding it here and to `SCHEMA.md`.
  public static let frontmatterKeys: [String] = [
    "date",
    "vc_steps",
    "vc_exercise_minutes",
    "vc_active_energy_kcal",
    "vc_distance_km",
    "vc_cycling_km",
    "vc_swimming_m",
    "vc_workouts",
    "vc_workout_minutes",
    "vc_workout_kcal",
    "vc_resting_energy_kcal",
    "vc_flights_climbed",
    "vc_stand_minutes",
    "vc_physical_effort",
    "vc_physical_effort_min",
    "vc_physical_effort_max",
    "vc_daylight_minutes",
    "vc_walking_speed_kmh",
    "vc_step_length_cm",
    "vc_walking_asymmetry_pct",
    "vc_double_support_pct",
    "vc_resting_hr_bpm",
    "vc_walking_hr_avg",
    "vc_hr_avg",
    "vc_hr_min",
    "vc_hr_max",
    "vc_hrv_ms",
    "vc_hrv_ms_min",
    "vc_hrv_ms_max",
    "vc_hr_recovery_bpm",
    "vc_vo2_max",
    "vc_respiratory_rate",
    "vc_respiratory_rate_min",
    "vc_respiratory_rate_max",
    "vc_breathing_disturbances",
    "vc_glucose_mg_dl",
    "vc_glucose_mg_dl_min",
    "vc_glucose_mg_dl_max",
    "vc_blood_oxygen_pct_min",
    "vc_blood_oxygen_pct_max",
    "vc_sleep_hours",
    "vc_sleep_deep_hours",
    "vc_sleep_rem_hours",
    "vc_sleep_source",
    "vc_weight_kg",
    "vc_body_fat_pct",
    "vc_lean_body_mass_kg",
    "vc_bmi",
    "vc_wrist_temp_c",
    "vc_menstrual_flow",
    "vc_period_start",
    "vc_spotting",
    "vc_schema",
  ]

  // swiftlint:disable:next cyclomatic_complexity - many simple branches; splitting it is a separate refactor
  public static func note(for summary: DailySummary) -> Data {
    var lines = ["---", "date: \(summary.day)"]
    // Truncated, not rounded: the Health app shows a fractional de-duplicated step sum without its fraction.
    if let steps = summary.steps { lines.append("vc_steps: \(Int(steps.rounded(.towardZero)))") }
    if let minutes = summary.exerciseMinutes {
      lines.append("vc_exercise_minutes: \(Int(minutes.rounded(.towardZero)))")
    }
    if let kilocalories = summary.activeEnergyKcal {
      lines.append("vc_active_energy_kcal: \(noDecimals(kilocalories))")
    }
    appendDistanceLines(for: summary, to: &lines)
    appendWorkoutLines(for: summary, to: &lines)
    if let kilocalories = summary.restingEnergyKcal {
      lines.append("vc_resting_energy_kcal: \(noDecimals(kilocalories))")
    }
    appendFlightsStandEffortAndDaylightLines(for: summary, to: &lines)
    if let speed = summary.walkingSpeedKmh { lines.append("vc_walking_speed_kmh: \(oneDecimal(speed))") }
    appendMobilityLines(for: summary, to: &lines)
    if let bpm = summary.restingHeartRateBPM { lines.append("vc_resting_hr_bpm: \(oneDecimal(bpm))") }
    if let bpm = summary.walkingHeartRateAverageBPM { lines.append("vc_walking_hr_avg: \(oneDecimal(bpm))") }
    if let bpm = summary.heartRateBPM { lines.append("vc_hr_avg: \(noDecimals(bpm))") }
    if let bpm = summary.heartRateBPMMin { lines.append("vc_hr_min: \(noDecimals(bpm))") }
    if let bpm = summary.heartRateBPMMax { lines.append("vc_hr_max: \(noDecimals(bpm))") }
    if let milliseconds = summary.heartRateVariabilityMs { lines.append("vc_hrv_ms: \(noDecimals(milliseconds))") }
    if let milliseconds = summary.heartRateVariabilityMsMin {
      lines.append("vc_hrv_ms_min: \(noDecimals(milliseconds))")
    }
    if let milliseconds = summary.heartRateVariabilityMsMax {
      lines.append("vc_hrv_ms_max: \(noDecimals(milliseconds))")
    }
    if let bpm = summary.heartRateRecoveryBPM { lines.append("vc_hr_recovery_bpm: \(noDecimals(bpm))") }
    if let vo2Max = summary.vo2Max { lines.append("vc_vo2_max: \(oneDecimal(vo2Max))") }
    appendRespiratoryLines(for: summary, to: &lines)
    // Whole numbers, rounded: mg/dL is read without decimals.
    if let milligrams = summary.bloodGlucoseMgDl { lines.append("vc_glucose_mg_dl: \(noDecimals(milligrams))") }
    if let milligrams = summary.bloodGlucoseMgDlMin { lines.append("vc_glucose_mg_dl_min: \(noDecimals(milligrams))") }
    if let milligrams = summary.bloodGlucoseMgDlMax { lines.append("vc_glucose_mg_dl_max: \(noDecimals(milligrams))") }
    if let percent = summary.bloodOxygenPercentMin { lines.append("vc_blood_oxygen_pct_min: \(noDecimals(percent))") }
    if let percent = summary.bloodOxygenPercentMax { lines.append("vc_blood_oxygen_pct_max: \(noDecimals(percent))") }
    if let hours = summary.sleepHours { lines.append("vc_sleep_hours: \(twoDecimals(hours))") }
    if let hours = summary.sleepDeepHours { lines.append("vc_sleep_deep_hours: \(twoDecimals(hours))") }
    if let hours = summary.sleepREMHours { lines.append("vc_sleep_rem_hours: \(twoDecimals(hours))") }
    if let source = summary.sleepSource { lines.append("vc_sleep_source: \(quoted(source))") }
    appendBodyMeasurementLines(for: summary, to: &lines)
    if let celsius = summary.wristTemperatureCelsius { lines.append("vc_wrist_temp_c: \(twoDecimals(celsius))") }
    // Flags are written only when true (Cycle Tracking Spec, Output).
    if let flow = summary.menstrualFlow { lines.append("vc_menstrual_flow: \(flow)") }
    if summary.periodStart { lines.append("vc_period_start: true") }
    if summary.spotting { lines.append("vc_spotting: true") }
    lines.append("vc_schema: \(ExportSchema.version)")
    lines.append("---")
    appendWorkoutBody(for: summary, to: &lines)
    return Data((lines.joined(separator: "\n") + "\n").utf8)
  }

  /// Walking + running, cycling and swimming distance, right after active energy. Kept out of `note(for:)` so its body stays within SwiftLint's length limit (Cycling, Swimming and Heart Rate Recovery Spec, Code touch points).
  private static func appendDistanceLines(for summary: DailySummary, to lines: inout [String]) {
    if let kilometres = summary.walkingRunningDistanceKm { lines.append("vc_distance_km: \(twoDecimals(kilometres))") }
    if let kilometres = summary.cyclingDistanceKm { lines.append("vc_cycling_km: \(twoDecimals(kilometres))") }
    if let metres = summary.swimmingDistanceMetres { lines.append("vc_swimming_m: \(noDecimals(metres))") }
  }

  /// Step length, walking asymmetry and double support time, right after walking speed. Kept out of `note(for:)` so its body stays within SwiftLint's length limit (Walking Step Length, Asymmetry and Double Support Spec, Code touch points).
  private static func appendMobilityLines(for summary: DailySummary, to lines: inout [String]) {
    if let centimetres = summary.walkingStepLengthCm { lines.append("vc_step_length_cm: \(noDecimals(centimetres))") }
    if let percent = summary.walkingAsymmetryPercent {
      lines.append("vc_walking_asymmetry_pct: \(oneDecimal(percent))")
    }
    if let percent = summary.doubleSupportPercent { lines.append("vc_double_support_pct: \(oneDecimal(percent))") }
  }

  /// Flights climbed, stand minutes, physical effort and time in daylight, right after resting energy. Kept out of `note(for:)` so its body stays within SwiftLint's length limit (Time in Daylight and Breathing Disturbances Spec and Physical Effort Spec, Code touch points).
  private static func appendFlightsStandEffortAndDaylightLines(for summary: DailySummary, to lines: inout [String]) {
    // Truncated, not rounded, like steps: a half-climbed flight or a partial minute isn't counted.
    if let flights = summary.flightsClimbed { lines.append("vc_flights_climbed: \(Int(flights.rounded(.towardZero)))") }
    if let minutes = summary.standMinutes { lines.append("vc_stand_minutes: \(Int(minutes.rounded(.towardZero)))") }
    // Each written on its own: a missing minimum or maximum never hides the average (Respiratory Rate Spec, Edge cases).
    if let mets = summary.physicalEffortMETs { lines.append("vc_physical_effort: \(oneDecimal(mets))") }
    if let mets = summary.physicalEffortMETsMin { lines.append("vc_physical_effort_min: \(oneDecimal(mets))") }
    if let mets = summary.physicalEffortMETsMax { lines.append("vc_physical_effort_max: \(oneDecimal(mets))") }
    if let minutes = summary.timeInDaylightMinutes {
      lines.append("vc_daylight_minutes: \(Int(minutes.rounded(.towardZero)))")
    }
  }

  /// The respiratory rate lines and breathing disturbances, right after VO2 max. Kept out of `note(for:)` so its body stays within SwiftLint's length limit (Time in Daylight and Breathing Disturbances Spec, Code touch points).
  private static func appendRespiratoryLines(for summary: DailySummary, to lines: inout [String]) {
    // Each written on its own: a missing minimum or maximum never hides the average (Respiratory Rate Spec, Edge cases).
    if let breaths = summary.respiratoryRate { lines.append("vc_respiratory_rate: \(oneDecimal(breaths))") }
    if let breaths = summary.respiratoryRateMin { lines.append("vc_respiratory_rate_min: \(oneDecimal(breaths))") }
    if let breaths = summary.respiratoryRateMax { lines.append("vc_respiratory_rate_max: \(oneDecimal(breaths))") }
    if let disturbances = summary.breathingDisturbances {
      lines.append("vc_breathing_disturbances: \(oneDecimal(disturbances))")
    }
  }

  /// Weight, body fat, lean body mass and BMI, right after the sleep lines. Kept out of `note(for:)` so its
  /// body stays within SwiftLint's length limit (Body Fat, Lean Body Mass and BMI Spec).
  private static func appendBodyMeasurementLines(for summary: DailySummary, to lines: inout [String]) {
    if let kilograms = summary.weightKg { lines.append("vc_weight_kg: \(oneDecimal(kilograms))") }
    if let percent = summary.bodyFatPercent { lines.append("vc_body_fat_pct: \(oneDecimal(percent))") }
    if let kilograms = summary.leanBodyMassKg { lines.append("vc_lean_body_mass_kg: \(oneDecimal(kilograms))") }
    if let index = summary.bodyMassIndex { lines.append("vc_bmi: \(oneDecimal(index))") }
  }

  /// Fixed locale so the decimal separator is always `.`, whatever the device language.
  static let posixLocale = Locale(identifier: "en_US_POSIX")

  static func noDecimals(_ number: Double) -> String { String(format: "%.0f", locale: posixLocale, number) }

  static func oneDecimal(_ number: Double) -> String { String(format: "%.1f", locale: posixLocale, number) }

  static func twoDecimals(_ number: Double) -> String { String(format: "%.2f", locale: posixLocale, number) }

  /// A double-quoted YAML scalar. Control characters are escaped so the line always parses and round-trips.
  static func quoted(_ text: String) -> String {
    var escaped = ""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\\": escaped += "\\\\"
      case "\"": escaped += "\\\""
      case "\n": escaped += "\\n"
      case "\r": escaped += "\\r"
      case "\t": escaped += "\\t"
      case "\u{0}"..."\u{1F}", "\u{7F}"..."\u{9F}":
        escaped += "\\x" + String(format: "%02X", locale: posixLocale, scalar.value)
      case "\u{FEFF}", "\u{FFFE}", "\u{FFFF}":
        escaped += "\\u" + String(format: "%04X", locale: posixLocale, scalar.value)
      default: escaped.unicodeScalars.append(scalar)
      }
    }
    return "\"\(escaped)\""
  }
}
