import Foundation
import Testing

@testable import VitalCourierCore

@Suite struct CSVWriterTests {
  let header = "uuid,start,end,value,unit,source,device,metadata"

  func csv(_ samples: [HealthSample], type: HealthType = .steps, zone: TimeZone = saoPaulo) throws -> String {
    // swiftlint:disable:next optional_data_string_conversion - test helper; the bytes are valid UTF-8
    String(decoding: try CSVWriter.monthFile(type: type, samples: samples, timeZone: zone), as: UTF8.self)
  }

  func row(_ output: [String], _ index: Int) -> String { output.indices.contains(index) ? output[index] : "" }

  func lines(_ samples: [HealthSample], type: HealthType = .steps, zone: TimeZone = saoPaulo) throws -> [String] {
    try csv(samples, type: type, zone: zone).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }

  @Test func headerIsExact() throws {
    let output = try lines([])
    #expect(row(output, 0) == header)
    #expect(try csv([]) == header + "\n")
  }

  @Test func quantityRow() throws {
    let sample = makeSample(
      start: "2026-09-27T12:00:00Z", end: "2026-09-27T12:30:00Z", value: .quantity(8412), source: "iPhone",
      device: nil)
    let output = try lines([sample])

    #expect(
      row(output, 1)
        == "\(sample.uuid.uuidString),2026-09-27T09:00:00.000-03:00,2026-09-27T09:30:00.000-03:00,8412.0,count,iPhone,,{}"
    )
    #expect(output.count == 3 && row(output, 2).isEmpty)
  }

  @Test func categoryRowsCarryTheName() throws {
    let sleep = makeSample(type: .sleep, start: "2026-09-27T01:00:00Z", value: .category("asleepREM"))
    let flow = makeSample(type: .menstrualFlow, start: "2026-09-27T01:00:00Z", value: .category("medium"))

    #expect(row(try lines([sleep], type: .sleep), 1).contains(",asleepREM,category,"))
    #expect(row(try lines([flow], type: .menstrualFlow), 1).contains(",medium,category,"))
  }

  @Test func commasQuotesAndNewlinesAreQuoted() throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", source: "a,\"b\"\nc", device: "plain")
    let output = try csv([sample])

    #expect(output.contains(",\"a,\"\"b\"\"\nc\",plain,"))
  }

  @Test func metadataIsASortedJSONStringAndQuoted() throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", metadata: ["b": "2", "a": "1/x"])

    #expect(try csv([sample]).contains(",iPhone,iPhone,\"{\"\"a\"\":\"\"1/x\"\",\"\"b\"\":\"\"2\"\"}\"\n"))
  }

  @Test(arguments: ["=SUM(A1)", "+1", "-1", "@cmd", "\tx", "\rx"])
  func formulaLikeSourceAndDeviceGetAQuotePrefix(name: String) throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", source: name, device: name)
    let output = try csv([sample])
    let prefixed = name.unicodeScalars.contains("\r") ? "\"'\(name)\"" : "'\(name)"

    #expect(output.contains(",\(prefixed),\(prefixed),"))
  }

  @Test func aCarriageReturnLineFeedInASourceIsQuotedAndPrefixed() throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", source: "\r\nx", device: "a\r\nb")
    let output = try csv([sample])

    #expect(output.contains(",\"'\r\nx\",\"a\r\nb\","))
  }

  @Test func numbersKeepTheirMinusSign() throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", value: .quantity(-3.5))

    #expect(try csv([sample]).contains(",-3.5,count,"))
  }

  @Test func timestampsMatchTheJSON() throws {
    let sample = makeSample(
      type: .sleep, start: "2026-09-27T01:00:00Z", end: "2026-09-27T02:00:00.5Z", zone: "Europe/Lisbon")
    let json = try #require(
      try JSONSerialization.jsonObject(
        with: try JSONWriter.monthFile(
          type: .sleep, monthKey: "2026-09", samples: [sample], timeZone: saoPaulo,
          generatedAt: date("2026-09-30T15:00:00Z")))
        as? [String: Any])
    let entry = try #require((json["samples"] as? [[String: Any]])?.first)
    let start = try #require(entry["start"] as? String)
    let end = try #require(entry["end"] as? String)

    #expect(row(try lines([sample], type: .sleep), 1).contains(",\(start),\(end),"))
  }

  @Test func rowsSortLikeTheJSON() throws {
    let later = makeSample(start: "2026-09-27T13:00:00Z")
    let sameStartHigh = makeSample(
      start: "2026-09-27T12:00:00Z", uuid: UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000000")!)
    let sameStartLow = makeSample(
      start: "2026-09-27T12:00:00Z", uuid: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
    let output = try lines([later, sameStartHigh, sameStartLow])

    #expect(row(output, 1).hasPrefix("00000000-0000-0000-0000-000000000001,"))
    #expect(row(output, 2).hasPrefix("FFFFFFFF-"))
    #expect(row(output, 3).hasPrefix(later.uuid.uuidString))
  }

  @Test func numbersUseAPointInPtBR() throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", value: .quantity(12345.5))
    let output = try csv([sample])

    #expect(output.contains(",12345.5,count,"))
  }

  @Test(arguments: ["=asleep", "+asleep", "-asleep", "@asleep"])
  func categoryTextIsNeverPrefixed(name: String) throws {
    let sample = makeSample(type: .sleep, start: "2026-09-27T12:00:00Z", value: .category(name))

    #expect(row(try lines([sample], type: .sleep), 1).contains(",\(name),category,"))
  }

  @Test(arguments: [8412.0, 1e100, 1e-100, 123_456_789_012.5, -0.000_001])
  func numbersUseDoubleDescriptionAndKeepTheJSONValue(number: Double) throws {
    let sample = makeSample(start: "2026-09-27T12:00:00Z", value: .quantity(number))
    let json = try #require(
      try JSONSerialization.jsonObject(
        with: try JSONWriter.monthFile(
          type: .steps, monthKey: "2026-09", samples: [sample], timeZone: saoPaulo,
          generatedAt: date("2026-09-30T15:00:00Z")))
        as? [String: Any])
    let entry = try #require((json["samples"] as? [[String: Any]])?.first)
    let jsonNumber = try #require(entry["value"] as? Double)

    #expect(row(try lines([sample]), 1).contains(",\(number.description),count,"))
    #expect(jsonNumber == number)
  }

  @Test func theFileHasNoByteOrderMark() throws {
    let data = try CSVWriter.monthFile(type: .steps, samples: [], timeZone: saoPaulo)

    #expect(data.prefix(3) != Data([0xEF, 0xBB, 0xBF]))
    #expect(data.prefix(4) == Data("uuid".utf8))
  }

  @Test func theCSVPathMirrorsTheJSONPath() {
    #expect(
      ExportRunner.csvPath(type: .menstrualFlow, monthKey: "2026-09") == "Vital Courier/csv/menstrual-flow/2026-09.csv")
  }

  @Test func workoutsUseTheFifteenColumnHeader() throws {
    let workout = makeSample(
      type: .workouts, start: "2026-12-10T10:12:40Z", end: "2026-12-10T10:50:00Z", value: .category("running"),
      source: "Watch", device: nil,
      workout: WorkoutTotals(
        duration: 2722.5, activeEnergy: 2_142_208, distance: 5230.5, heartRateAverage: 2.5333, heartRateMaximum: 2.85))
    let output = try lines([workout], type: .workouts)

    #expect(
      row(output, 0)
        == "uuid,start,end,value,unit,source,device,metadata,duration,activeEnergy,distance,heartRateAverage,heartRateMaximum,effortScore,estimatedEffortScore"
    )
    #expect(row(output, 0) == CSVWriter.workoutHeader)
    // A complete row: the populated distance cell sits between the energy and the heart rates.
    #expect(
      row(output, 1)
        == "\(workout.uuid.uuidString),2026-12-10T07:12:40.000-03:00,2026-12-10T07:50:00.000-03:00,running,category,Watch,,{},2722.5,2142208.0,5230.5,2.5333,2.85,,"
    )
  }

  @Test func aWorkoutWithoutDistanceLeavesItsCellEmpty() throws {
    let workout = makeSample(
      type: .workouts, start: "2026-12-10T10:12:40Z", end: "2026-12-10T10:50:00Z", value: .category("running"),
      workout: WorkoutTotals(
        duration: 2722.5, activeEnergy: 2_142_208, heartRateAverage: 2.5333, heartRateMaximum: 2.85))
    let output = try lines([workout], type: .workouts)

    #expect(row(output, 1).hasSuffix(",2722.5,2142208.0,,2.5333,2.85,,"))
  }

  @Test func effortCellsAreEmptyWhenNull() throws {
    let workout = makeSample(
      type: .workouts, start: "2026-12-10T10:12:40Z", value: .category("running"),
      workout: WorkoutTotals(duration: 600))
    let output = try lines([workout], type: .workouts)

    #expect(row(output, 1).hasSuffix(",600.0,,,,,,"))
  }

  @Test func effortCellsCarryTheScores() throws {
    let workout = makeSample(
      type: .workouts, start: "2026-12-10T10:12:40Z", value: .category("running"),
      workout: WorkoutTotals(duration: 600, effortScore: 7, estimatedEffortScore: 6.4))
    let output = try lines([workout], type: .workouts)

    #expect(row(output, 1).hasSuffix(",600.0,,,,,7.0,6.4"))
  }

  @Test func aWorkoutRowWithoutTotalsIsPaddedToFifteenColumns() throws {
    let workout = makeSample(type: .workouts, start: "2026-12-10T10:12:40Z", value: .category("running"))
    let output = try lines([workout], type: .workouts)

    #expect(row(output, 1).split(separator: ",", omittingEmptySubsequences: false).count == 15)
  }

  @Test(arguments: HealthType.allCases.filter { $0 != .workouts })
  func otherTypesKeepTheEightColumnHeader(type: HealthType) throws {
    let output = try lines([], type: type)

    #expect(row(output, 0) == "uuid,start,end,value,unit,source,device,metadata")
    #expect(row(output, 0) == CSVWriter.header)
    #expect(CSVWriter.header(for: type) == CSVWriter.header)
    #expect(CSVWriter.header(for: .workouts) == CSVWriter.workoutHeader)
  }
}
