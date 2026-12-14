import Foundation
import Synchronization

@testable import VitalCourierCore

final class EventLog: Sendable {
  private let entries = Mutex<[String]>([])
  func append(_ entry: String) { entries.withLock { $0.append(entry) } }
  var all: [String] { entries.withLock { $0 } }
}

struct FakeWriteError: Error {}

actor FakeHealthSource: HealthSource {
  let log: EventLog
  var readable = true
  var refuseReads = false
  var queuedChanges: [HealthType: [HealthChanges]] = [:]
  var receivedAnchors: [HealthType: [Data?]] = [:]
  var cancelOnNextChanges = false
  var storedSamples: [HealthType: [HealthSample]] = [:]
  var statistics: [String: DailyStatistic] = [:]
  var failingStatistics: Set<String> = []
  var failingChangeTypes: Set<HealthType> = []
  var refusingChangeTypes: Set<HealthType> = []
  var earliest: Date?
  var earliestRequestedTypes: [[HealthType]] = []
  var requestedSampleIntervals: [HealthType: [DateInterval]] = [:]
  var cancelOnSamplesCall: (type: HealthType, number: Int)?
  var failingSamplesCall: (type: HealthType, number: Int)?
  var failsEarliest = false
  var refuseStatistics = false
  var statisticCallCount = 0
  var cancelOnStatisticCallNumber: Int?

  init(log: EventLog = EventLog()) { self.log = log }

  func setReadable(_ value: Bool) { readable = value }
  func setRefuseReads(_ value: Bool) { refuseReads = value }
  func queue(_ changes: HealthChanges, for type: HealthType) { queuedChanges[type, default: []].append(changes) }
  func cancelCurrentTaskOnNextChanges() { cancelOnNextChanges = true }
  /// Cancels the calling task during the given 1-based `samples` call for `type`, the way `cancelCurrentTaskOnNextChanges` does for `changes`.
  func cancelCurrentTaskOnSamplesCall(number: Int, for type: HealthType) { cancelOnSamplesCall = (type, number) }
  /// Makes the given 1-based `samples` call for `type` throw, after it is logged.
  func failSamplesCall(number: Int, for type: HealthType) { failingSamplesCall = (type, number) }
  func setFailsEarliest(_ value: Bool) { failsEarliest = value }
  func setRefuseStatistics(_ value: Bool) { refuseStatistics = value }
  /// Cancels the calling task during the given 1-based `dailyStatistic` call, after it is logged.
  func cancelCurrentTaskOnStatisticCall(number: Int) { cancelOnStatisticCallNumber = number }
  func setSamples(_ samples: [HealthSample], for type: HealthType) { storedSamples[type] = samples }
  func setStatistic(_ value: Double?, for type: HealthType, day: DayKey) {
    statistics["\(type.rawValue)|\(day)"] = value.map { DailyStatistic(value: $0) }
  }
  func setStatisticRange(_ statistic: DailyStatistic, for type: HealthType, day: DayKey) {
    statistics["\(type.rawValue)|\(day)"] = statistic
  }
  func failStatistic(for type: HealthType, day: DayKey) { failingStatistics.insert("\(type.rawValue)|\(day)") }
  func failChanges(for type: HealthType) { failingChangeTypes.insert(type) }
  func refuseChanges(for type: HealthType) { refusingChangeTypes.insert(type) }
  func setEarliest(_ value: Date?) { earliest = value }

  func isReadable() -> Bool { readable }

  func changes(for type: HealthType, since anchor: Data?) throws -> HealthChanges {
    if refuseReads || refusingChangeTypes.contains(type) { throw HealthSourceError.readRefused }
    if failingChangeTypes.contains(type) { throw FakeWriteError() }
    log.append("changes \(type.rawValue)")
    receivedAnchors[type, default: []].append(anchor)
    if cancelOnNextChanges {
      cancelOnNextChanges = false
      withUnsafeCurrentTask { $0?.cancel() }
    }
    guard var batches = queuedChanges[type], !batches.isEmpty else { return HealthChanges() }
    let next = batches.removeFirst()
    queuedChanges[type] = batches
    return next
  }

  func samples(for type: HealthType, in interval: DateInterval) throws -> [HealthSample] {
    log.append("samples \(type.rawValue)")
    requestedSampleIntervals[type, default: []].append(interval)
    if let target = cancelOnSamplesCall, target.type == type, requestedSampleIntervals[type]?.count == target.number {
      withUnsafeCurrentTask { $0?.cancel() }
    }
    if let target = failingSamplesCall, target.type == type, requestedSampleIntervals[type]?.count == target.number {
      throw FakeWriteError()
    }
    return (storedSamples[type] ?? []).filter { interval.start <= $0.start && $0.start < interval.end }
  }

  func earliestSampleDate(types: [HealthType]) throws -> Date? {
    earliestRequestedTypes.append(types)
    if failsEarliest { throw FakeWriteError() }
    return earliest
  }

  func dailyStatistic(for type: HealthType, day: DayKey, timeZone: TimeZone) throws -> DailyStatistic? {
    let key = "\(type.rawValue)|\(day)"
    log.append("statistic \(key)")
    statisticCallCount += 1
    if cancelOnStatisticCallNumber == statisticCallCount {
      withUnsafeCurrentTask { $0?.cancel() }
    }
    if refuseStatistics { throw HealthSourceError.readRefused }
    if failingStatistics.contains(key) { throw FakeWriteError() }
    return statistics[key]
  }
}

final class FakeDestination: ExportDestination {
  private struct State {
    var files: [String: Data] = [:]
    var writeCounts: [String: Int] = [:]
    var writeOrder: [String] = []
    var failingPaths: Set<String> = []
    var cancelCurrentTaskOnFirstWriteTo: String?
    var onFirstWrite: (@Sendable () -> Void)?
    var onFirstWritePath: String?
  }

  private let state = Mutex(State())

  func failWrites(to path: String) { state.withLock { $0.failingPaths.insert(path) } }
  func cancelCurrentTaskOnFirstWrite(to path: String) { state.withLock { $0.cancelCurrentTaskOnFirstWriteTo = path } }
  /// Runs once, before the first write, or before the first write to `path` when one is given.
  func runOnFirstWrite(to path: String? = nil, _ action: @escaping @Sendable () -> Void) {
    state.withLock {
      $0.onFirstWrite = action
      $0.onFirstWritePath = path
    }
  }
  var paths: Set<String> { state.withLock { Set($0.files.keys) } }
  func text(at path: String) -> String? {
    // swiftlint:disable:next optional_data_string_conversion - test fake; lossy decoding of the written bytes is fine
    state.withLock { $0.files[path] }.map { String(decoding: $0, as: UTF8.self) }
  }
  /// Every successful write, in order.
  var writeOrder: [String] { state.withLock { $0.writeOrder } }
  func writeCount(at path: String) -> Int { state.withLock { $0.writeCounts[path] ?? 0 } }

  func write(_ data: Data, to relativePath: String) throws {
    let hook = state.withLock { current -> (@Sendable () -> Void)? in
      guard current.onFirstWritePath == nil || current.onFirstWritePath == relativePath else { return nil }
      let action = current.onFirstWrite
      current.onFirstWrite = nil
      return action
    }
    hook?()
    let shouldCancel = try state.withLock { current -> Bool in
      if current.failingPaths.contains(relativePath) { throw FakeWriteError() }
      current.files[relativePath] = data
      current.writeCounts[relativePath, default: 0] += 1
      current.writeOrder.append(relativePath)
      let cancel = current.cancelCurrentTaskOnFirstWriteTo == relativePath
      if cancel { current.cancelCurrentTaskOnFirstWriteTo = nil }
      return cancel
    }
    if shouldCancel { withUnsafeCurrentTask { $0?.cancel() } }
  }
}
