import Foundation

public enum CSVWriterError: Error, Equatable {
  case metadataIsNotUTF8
}

public enum CSVWriter {
  static let header = "uuid,start,end,value,unit,source,device,metadata"
  /// The `workouts` folder appends seven columns; a column added at the end is not a breaking change (SCHEMA.md §1).
  static let workoutHeader =
    header + ",duration,activeEnergy,distance,heartRateAverage,heartRateMaximum,effortScore,estimatedEffortScore"

  static func header(for type: HealthType) -> String {
    type == .workouts ? workoutHeader : header
  }

  /// One month of one type: a header and a row per sample, sorted like the JSON. RFC 4180 quoting, LF line endings, UTF-8 without a byte order mark.
  public static func monthFile(type: HealthType, samples: [HealthSample], timeZone: TimeZone) throws -> Data {
    let ordered = samples.sorted { ($0.start, $0.uuid.uuidString) < ($1.start, $1.uuid.uuidString) }
    var formatters = JSONWriter.FormatterCache()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let fileHeader = header(for: type)
    var file = Data()
    file.reserveCapacity((fileHeader.utf8.count + 1) + ordered.count * estimatedRowBytes)
    file.append(contentsOf: fileHeader.utf8)
    file.append(newline)
    for sample in ordered {
      try autoreleasepool {
        let sampleZone = DayAssigner.zone(for: sample, fallback: timeZone)
        guard let metadata = String(bytes: try encoder.encode(sample.metadata), encoding: .utf8) else {
          throw CSVWriterError.metadataIsNotUTF8
        }
        var cells = [
          sample.uuid.uuidString,
          formatters.string(from: sample.start, in: sampleZone, fractionalSeconds: true),
          formatters.string(from: sample.end, in: sampleZone, fractionalSeconds: true),
          valueText(sample.value),
          type.siUnit,
          withoutFormulaRisk(sample.source),
          sample.device.map(withoutFormulaRisk) ?? "",
          metadata,
        ]
        if type == .workouts { cells.append(contentsOf: workoutCells(sample.workout)) }
        file.append(contentsOf: cells.map(escaped).joined(separator: ",").utf8)
        file.append(newline)
      }
    }
    return file
  }

  /// A UUID, two timestamps, a number, a unit and a short source and metadata come to about this many bytes.
  private static let estimatedRowBytes = 160
  private static let newline = UInt8(ascii: "\n")

  /// Duration, active energy, distance, average and maximum heart rate, effort score and estimated effort score. An empty cell is null.
  private static func workoutCells(_ totals: WorkoutTotals?) -> [String] {
    guard let totals else { return Array(repeating: "", count: 7) }
    return [
      totals.duration.description,
      totals.activeEnergy?.description ?? "",
      totals.distance?.description ?? "",
      totals.heartRateAverage?.description ?? "",
      totals.heartRateMaximum?.description ?? "",
      totals.effortScore?.description ?? "",
      totals.estimatedEffortScore?.description ?? "",
    ]
  }

  private static func valueText(_ value: SampleValue) -> String {
    switch value {
    case .quantity(let number): number.description
    case .category(let name): name
    }
  }

  /// Spreadsheets run a cell that starts with one of these as a formula, and other apps choose source and device names.
  private static func withoutFormulaRisk(_ text: String) -> String {
    guard let first = text.unicodeScalars.first, formulaStarts.contains(first) else { return text }
    return "'" + text
  }

  private static let formulaStarts: Set<Unicode.Scalar> = ["=", "+", "-", "@", "\t", "\r"]

  /// Works on scalars because Swift reads CR LF as one `Character` that equals neither CR nor LF.
  private static func escaped(_ cell: String) -> String {
    let needsQuotes = cell.unicodeScalars.contains { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }
    guard needsQuotes else { return cell }
    var result = "\""
    for scalar in cell.unicodeScalars {
      if scalar == "\"" { result += "\"" }
      result.unicodeScalars.append(scalar)
    }
    return result + "\""
  }
}
