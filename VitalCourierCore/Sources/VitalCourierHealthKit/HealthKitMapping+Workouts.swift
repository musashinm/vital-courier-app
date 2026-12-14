import HealthKit

extension HealthKitMapping {
  /// Every `HKWorkoutActivityType` the app names, keyed by the Swift case name, which is also the exported string. `rest` (2998) and `group` (2999) are `API_UNAVAILABLE(ios)`, so they have no case and come out as `unknown(<n>)`. Documented in `SCHEMA.md` §6.
  public static let workoutActivityCatalog: [(rawValue: UInt, name: String)] = [
    (HKWorkoutActivityType.americanFootball.rawValue, "americanFootball"),
    (HKWorkoutActivityType.archery.rawValue, "archery"),
    (HKWorkoutActivityType.australianFootball.rawValue, "australianFootball"),
    (HKWorkoutActivityType.badminton.rawValue, "badminton"),
    (HKWorkoutActivityType.baseball.rawValue, "baseball"),
    (HKWorkoutActivityType.basketball.rawValue, "basketball"),
    (HKWorkoutActivityType.bowling.rawValue, "bowling"),
    (HKWorkoutActivityType.boxing.rawValue, "boxing"),
    (HKWorkoutActivityType.climbing.rawValue, "climbing"),
    (HKWorkoutActivityType.cricket.rawValue, "cricket"),
    (HKWorkoutActivityType.crossTraining.rawValue, "crossTraining"),
    (HKWorkoutActivityType.curling.rawValue, "curling"),
    (HKWorkoutActivityType.cycling.rawValue, "cycling"),
    (HKWorkoutActivityType.elliptical.rawValue, "elliptical"),
    (HKWorkoutActivityType.equestrianSports.rawValue, "equestrianSports"),
    (HKWorkoutActivityType.fencing.rawValue, "fencing"),
    (HKWorkoutActivityType.fishing.rawValue, "fishing"),
    (HKWorkoutActivityType.functionalStrengthTraining.rawValue, "functionalStrengthTraining"),
    (HKWorkoutActivityType.golf.rawValue, "golf"),
    (HKWorkoutActivityType.gymnastics.rawValue, "gymnastics"),
    (HKWorkoutActivityType.handball.rawValue, "handball"),
    (HKWorkoutActivityType.hiking.rawValue, "hiking"),
    (HKWorkoutActivityType.hockey.rawValue, "hockey"),
    (HKWorkoutActivityType.hunting.rawValue, "hunting"),
    (HKWorkoutActivityType.lacrosse.rawValue, "lacrosse"),
    (HKWorkoutActivityType.martialArts.rawValue, "martialArts"),
    (HKWorkoutActivityType.mindAndBody.rawValue, "mindAndBody"),
    (HKWorkoutActivityType.paddleSports.rawValue, "paddleSports"),
    (HKWorkoutActivityType.play.rawValue, "play"),
    (HKWorkoutActivityType.preparationAndRecovery.rawValue, "preparationAndRecovery"),
    (HKWorkoutActivityType.racquetball.rawValue, "racquetball"),
    (HKWorkoutActivityType.rowing.rawValue, "rowing"),
    (HKWorkoutActivityType.rugby.rawValue, "rugby"),
    (HKWorkoutActivityType.running.rawValue, "running"),
    (HKWorkoutActivityType.sailing.rawValue, "sailing"),
    (HKWorkoutActivityType.skatingSports.rawValue, "skatingSports"),
    (HKWorkoutActivityType.snowSports.rawValue, "snowSports"),
    (HKWorkoutActivityType.soccer.rawValue, "soccer"),
    (HKWorkoutActivityType.softball.rawValue, "softball"),
    (HKWorkoutActivityType.squash.rawValue, "squash"),
    (HKWorkoutActivityType.stairClimbing.rawValue, "stairClimbing"),
    (HKWorkoutActivityType.surfingSports.rawValue, "surfingSports"),
    (HKWorkoutActivityType.swimming.rawValue, "swimming"),
    (HKWorkoutActivityType.tableTennis.rawValue, "tableTennis"),
    (HKWorkoutActivityType.tennis.rawValue, "tennis"),
    (HKWorkoutActivityType.trackAndField.rawValue, "trackAndField"),
    (HKWorkoutActivityType.traditionalStrengthTraining.rawValue, "traditionalStrengthTraining"),
    (HKWorkoutActivityType.volleyball.rawValue, "volleyball"),
    (HKWorkoutActivityType.walking.rawValue, "walking"),
    (HKWorkoutActivityType.waterFitness.rawValue, "waterFitness"),
    (HKWorkoutActivityType.waterPolo.rawValue, "waterPolo"),
    (HKWorkoutActivityType.waterSports.rawValue, "waterSports"),
    (HKWorkoutActivityType.wrestling.rawValue, "wrestling"),
    (HKWorkoutActivityType.yoga.rawValue, "yoga"),
    (HKWorkoutActivityType.barre.rawValue, "barre"),
    (HKWorkoutActivityType.coreTraining.rawValue, "coreTraining"),
    (HKWorkoutActivityType.crossCountrySkiing.rawValue, "crossCountrySkiing"),
    (HKWorkoutActivityType.downhillSkiing.rawValue, "downhillSkiing"),
    (HKWorkoutActivityType.flexibility.rawValue, "flexibility"),
    (HKWorkoutActivityType.highIntensityIntervalTraining.rawValue, "highIntensityIntervalTraining"),
    (HKWorkoutActivityType.jumpRope.rawValue, "jumpRope"),
    (HKWorkoutActivityType.kickboxing.rawValue, "kickboxing"),
    (HKWorkoutActivityType.pilates.rawValue, "pilates"),
    (HKWorkoutActivityType.snowboarding.rawValue, "snowboarding"),
    (HKWorkoutActivityType.stairs.rawValue, "stairs"),
    (HKWorkoutActivityType.stepTraining.rawValue, "stepTraining"),
    (HKWorkoutActivityType.wheelchairWalkPace.rawValue, "wheelchairWalkPace"),
    (HKWorkoutActivityType.wheelchairRunPace.rawValue, "wheelchairRunPace"),
    (HKWorkoutActivityType.taiChi.rawValue, "taiChi"),
    (HKWorkoutActivityType.mixedCardio.rawValue, "mixedCardio"),
    (HKWorkoutActivityType.handCycling.rawValue, "handCycling"),
    (HKWorkoutActivityType.discSports.rawValue, "discSports"),
    (HKWorkoutActivityType.fitnessGaming.rawValue, "fitnessGaming"),
    (HKWorkoutActivityType.cardioDance.rawValue, "cardioDance"),
    (HKWorkoutActivityType.socialDance.rawValue, "socialDance"),
    (HKWorkoutActivityType.pickleball.rawValue, "pickleball"),
    (HKWorkoutActivityType.cooldown.rawValue, "cooldown"),
    (HKWorkoutActivityType.swimBikeRun.rawValue, "swimBikeRun"),
    (HKWorkoutActivityType.transition.rawValue, "transition"),
    (HKWorkoutActivityType.underwaterDiving.rawValue, "underwaterDiving"),
    (HKWorkoutActivityType.other.rawValue, "other"),
    // Deprecated values that old workouts still carry. Plain integers, so the build gets no deprecation warnings.
    (14, "dance"),
    (15, "danceInspiredTraining"),
    (30, "mixedMetabolicCardioTraining"),
  ]

  /// The string a workout's activity is stored and exported as.
  public static func workoutActivityName(rawValue: UInt) -> String {
    workoutActivityCatalog.first { $0.rawValue == rawValue }?.name ?? "unknown(\(rawValue))"
  }

  /// The distance types a workout's totals sum. Anything else in `allStatistics` (such as six-minute walk distance) is left out.
  public static let workoutDistanceIdentifiers: [HKQuantityTypeIdentifier] = [
    .distanceWalkingRunning, .distanceCycling, .distanceSwimming,
    .distanceRowing, .distancePaddleSports, .distanceSkatingSports,
    .distanceDownhillSnowSports, .distanceCrossCountrySkiing, .distanceWheelchair,
  ]

  /// The six distance types the app has no `HealthType` for, asked for only so a workout's distance covers the other sports. They are read through the workout's statistics, never queried.
  public static let workoutDistanceReadTypes: Set<HKObjectType> = [
    HKQuantityType(.distanceRowing), HKQuantityType(.distancePaddleSports), HKQuantityType(.distanceSkatingSports),
    HKQuantityType(.distanceDownhillSnowSports), HKQuantityType(.distanceCrossCountrySkiing),
    HKQuantityType(.distanceWheelchair),
  ]

  /// The two effort types a workout's rating and Apple's estimate are stored as. They are tied to a workout through a relationship, not exported on their own; read with `HKWorkoutEffortRelationshipQuery`.
  public static let workoutEffortIdentifiers: [HKQuantityTypeIdentifier] = [
    .workoutEffortScore, .estimatedWorkoutEffortScore,
  ]

  /// The two effort types as read types, asked for only so a workout's efforts can be looked up. Tied to a workout through a relationship, not exported on their own; read with `HKWorkoutEffortRelationshipQuery`.
  public static let workoutEffortReadTypes: Set<HKObjectType> = [
    HKQuantityType(.workoutEffortScore), HKQuantityType(.estimatedWorkoutEffortScore),
  ]
}
