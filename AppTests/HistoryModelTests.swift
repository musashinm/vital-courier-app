import Foundation
import Testing
import VitalCourierCore

@testable import VitalCourier

/// Appends one run per number. The number is kept in `daysWritten` and orders the start times, so a higher number is newer.
private func appendRuns(_ numbers: ClosedRange<Int>, to store: LocalStore) throws {
  for number in numbers {
    try store.appendRun(run(number: number))
  }
}

private func run(number: Int) -> RunRecord {
  RunRecord(
    startedAt: Date(timeIntervalSince1970: 1_781_000_000 + Double(number)), trigger: "appOpen", readOutcome: "read",
    daysWritten: number, daysFailed: 0, daysPending: 0, errors: [])
}

/// The numbers from `newest` down to `oldest`, the order History lists them in.
private func numbers(from newest: Int, downTo oldest: Int) -> [Int] {
  Array(stride(from: newest, through: oldest, by: -1))
}

/// How a held database was let go.
private enum HoldEnd: Equatable {
  case released
  case expired
  case failed(String)
}

private struct DatabaseNotHeld: Error {
  let end: HoldEnd
}

/// Opens a write transaction on a Dispatch thread and holds it until `release` is signalled, or for 30 s at most,
/// well above the two 5 s waits a caller makes while holding it, so scheduling delays can't expire the hold.
/// Returns once the database is held. The task it returns ends with the hold and says how it ended.
private func holdDatabase(of store: LocalStore, until release: DispatchSemaphore) async throws -> Task<HoldEnd, Never> {
  let (heldSignals, heldSignal) = AsyncStream.makeStream(of: Void.self)
  let hold = Task {
    await withCheckedContinuation { (continuation: CheckedContinuation<HoldEnd, Never>) in
      DispatchQueue.global().async {
        let end: HoldEnd
        do {
          let waitResult = try store.withWriteTransactionOpen {
            heldSignal.yield()
            return release.wait(timeout: .now() + 30)
          }
          end = waitResult == .success ? .released : .expired
        } catch {
          end = .failed(String(describing: error))
        }
        heldSignal.finish()
        continuation.resume(returning: end)
      }
    }
  }
  var isHeld = false
  for await _ in heldSignals {
    isHeld = true
    break
  }
  guard isHeld else {
    release.signal()
    throw DatabaseNotHeld(end: await hold.value)
  }
  return hold
}

@MainActor
@Suite struct HistoryModelTests {
  @Test func reloadLoadsTheNewestPage() async throws {
    let store = try LocalStore.inMemory()
    try appendRuns(1...51, to: store)
    let model = HistoryModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    await model.reload()
    #expect(model.runs.map(\.daysWritten) == numbers(from: 51, downTo: 2))
    #expect(!model.reachedEnd)
    #expect(model.hasLoadedOnce)
    #expect(!model.isLoading)
    #expect(model.loadError == nil)
  }

  @Test func loadMoreAppendsTheOlderRunsAndReachesTheEnd() async throws {
    let store = try LocalStore.inMemory()
    try appendRuns(1...51, to: store)
    let model = HistoryModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))

    await model.reload()
    await model.loadMore()
    #expect(model.runs.map(\.daysWritten) == numbers(from: 51, downTo: 1))
    #expect(model.reachedEnd)
  }

  @Test func reloadReplacesTheListWithTheNewestRuns() async throws {
    let store = try LocalStore.inMemory()
    try appendRuns(1...51, to: store)
    let model = HistoryModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))
    await model.reload()
    await model.loadMore()
    #expect(model.reachedEnd)

    try appendRuns(52...52, to: store)
    await model.reload()
    #expect(model.runs.map(\.daysWritten) == numbers(from: 52, downTo: 3))
    #expect(!model.reachedEnd)
  }

  @Test func aFailedReloadKeepsTheLoadedRuns() async {
    let model = HistoryModel(environment: makeTestEnvironment(storeState: .blocked(errorText: "test")))
    let loadedRuns = [run(number: 2), run(number: 1)]
    model.runs = loadedRuns

    await model.reload()
    #expect(model.runs == loadedRuns)
    #expect(model.loadError != nil)
    #expect(model.hasLoadedOnce)
  }

  @Test func aPageRequestedBeforeAReloadIsDropped() async throws {
    let store = try LocalStore.inMemory()
    try appendRuns(1...51, to: store)
    let model = HistoryModel(environment: makeTestEnvironment(store: store, runner: RecordingRunner()))
    await model.reload()
    #expect(model.runs.map(\.daysWritten) == numbers(from: 51, downTo: 2))

    // Holding the database keeps both reads waiting, so the reload starts while the older page is still in flight.
    let release = DispatchSemaphore(value: 0)
    let hold = try await holdDatabase(of: store, until: release)

    let olderPage = Task {
      await model.loadMore()
      return model.runs.map(\.daysWritten)
    }
    var reload: Task<Void, Never>?
    do {
      try await waitForCondition { model.isLoading }
      // `reload()` doesn't look at the flag; lowering it makes its raising the sign that the reload has started.
      model.isLoading = false
      reload = Task { await model.reload() }
      try await waitForCondition { model.isLoading }
    } catch {
      release.signal()
      _ = await olderPage.value
      await reload?.value
      #expect(await hold.value == .released)
      throw error
    }
    release.signal()
    let olderRows = await olderPage.value
    await reload?.value
    // Still held until the signal, so both reads really were waiting at the same time.
    try #require(await hold.value == .released)

    // Read as soon as `loadMore` returned, so a stale append shows whichever read finishes first.
    #expect(olderRows == numbers(from: 51, downTo: 2))
    #expect(model.runs.map(\.daysWritten) == numbers(from: 51, downTo: 2))
    #expect(!model.reachedEnd)
    #expect(!model.isLoading)
  }
}
