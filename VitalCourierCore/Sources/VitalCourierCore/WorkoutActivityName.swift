import Foundation

/// The English name the note shows for a workout's exported activity string. JSON and CSV keep the raw string.
public enum WorkoutActivityName {
  private static let overrides: [String: String] = [
    "traditionalStrengthTraining": "Strength training",
    "highIntensityIntervalTraining": "HIIT",
    "swimBikeRun": "Swim, bike, run",
  ]

  private static let unknownPrefix = "unknown("

  public static func displayName(for activity: String) -> String {
    if let override = overrides[activity] { return override }
    if activity.hasPrefix(unknownPrefix), activity.hasSuffix(")") {
      return "Unknown activity (\(activity.dropFirst(unknownPrefix.count).dropLast()))"
    }
    var words: [String] = []
    var current = ""
    for character in activity {
      if character.isUppercase, !current.isEmpty {
        words.append(current)
        current = ""
      }
      current.append(character)
    }
    words.append(current)
    let sentence = words.map { $0.lowercased() }.joined(separator: " ")
    return sentence.prefix(1).uppercased() + sentence.dropFirst()
  }
}
