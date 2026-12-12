import Testing

@testable import VitalCourierCore

@Suite struct WorkoutActivityNameTests {
  @Test func displayNamesSplitOverrideAndNameTheUnknown() {
    #expect(WorkoutActivityName.displayName(for: "running") == "Running")
    #expect(WorkoutActivityName.displayName(for: "americanFootball") == "American football")
    #expect(WorkoutActivityName.displayName(for: "traditionalStrengthTraining") == "Strength training")
    #expect(WorkoutActivityName.displayName(for: "highIntensityIntervalTraining") == "HIIT")
    #expect(WorkoutActivityName.displayName(for: "swimBikeRun") == "Swim, bike, run")
    #expect(WorkoutActivityName.displayName(for: "unknown(9999)") == "Unknown activity (9999)")
    #expect(WorkoutActivityName.displayName(for: "mindAndBody") == "Mind and body")
  }
}
