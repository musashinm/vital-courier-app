import Foundation
import Testing

@testable import VitalCourierCore

struct WorkoutTotalsTests {
  private func encodedObject(_ totals: WorkoutTotals) throws -> [String: Any] {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(totals)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  @Test func encodingWritesSevenKeysWithExplicitNulls() throws {
    let object = try encodedObject(WorkoutTotals(duration: 60))

    #expect(
      Set(object.keys) == [
        "activeEnergy", "distance", "duration", "effortScore", "estimatedEffortScore", "heartRateAverage",
        "heartRateMaximum",
      ])
    #expect(object["duration"] as? Double == 60)
    for key in [
      "activeEnergy", "distance", "effortScore", "estimatedEffortScore", "heartRateAverage", "heartRateMaximum",
    ] {
      #expect(object[key] is NSNull, "\(key) should be null")
    }
    let unread = try encodedObject(WorkoutTotals(duration: 60, effortsRead: false))
    #expect(unread["effortsRead"] == nil)
    #expect(object["effortsRead"] == nil)

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let text = try #require(String(bytes: encoder.encode(WorkoutTotals(duration: 60)), encoding: .utf8))
    #expect(
      text
        == #"{"activeEnergy":null,"distance":null,"duration":60,"effortScore":null,"estimatedEffortScore":null,"heartRateAverage":null,"heartRateMaximum":null}"#
    )
  }

  @Test func isChangedComparesEffortsOnlyWhenRead() {
    let stored = WorkoutTotals(duration: 60, effortScore: 7)

    #expect(!stored.isChanged(by: WorkoutTotals(duration: 60, effortScore: 7)))
    #expect(stored.isChanged(by: WorkoutTotals(duration: 60, effortScore: 8)))
    #expect(stored.isChanged(by: WorkoutTotals(duration: 60, effortScore: nil)))
    #expect(!stored.isChanged(by: WorkoutTotals(duration: 60, effortScore: nil, effortsRead: false)))
    #expect(stored.isChanged(by: WorkoutTotals(duration: 61, effortsRead: false)))
    #expect(stored.isChanged(by: nil))
  }
}
