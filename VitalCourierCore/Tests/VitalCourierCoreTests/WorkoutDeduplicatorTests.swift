import Foundation
import Testing

@testable import VitalCourierCore

@Suite struct WorkoutDeduplicatorTests {
  private let watch = "Apple Watch"

  /// A `.workouts` sample on 2026-12-10 (São Paulo). Times are `HH:mm` or `HH:mm:ss` in UTC-3.
  private func workout(
    _ source: String, _ start: String, _ end: String, duration: Double? = nil, device: String? = nil,
    uuid: UUID = UUID()
  ) -> HealthSample {
    let startDate = date("2026-12-10T\(clock(start))-03:00")
    let endDate = date("2026-12-10T\(clock(end))-03:00")
    return HealthSample(
      uuid: uuid, type: .workouts, start: startDate, end: endDate, value: .category("running"), source: source,
      device: device ?? (source == watch ? "Apple Watch" : "iPhone"), metadata: [:], timeZoneIdentifier: nil,
      workout: WorkoutTotals(duration: duration ?? max(0, endDate.timeIntervalSince(startDate))))
  }

  private func clock(_ text: String) -> String { text.count == 5 ? text + ":00" : text }

  private func keptIDs(_ workouts: [HealthSample], preferred: String? = nil) -> Set<UUID> {
    Set(WorkoutDeduplicator.kept(from: workouts, preferredSource: preferred).map(\.uuid))
  }

  @Test func workoutsThatDontOverlapAreAllKept() {
    let first = workout(watch, "07:00", "08:00")
    let second = workout("Strava", "09:00", "10:00")
    #expect(keptIDs([first, second]) == [first.uuid, second.uuid])
  }

  @Test func exactlyHalfOfTheShorterKeepsOne() {
    let long = workout(watch, "07:00", "08:00")
    let short = workout("Strava", "07:40", "08:20")
    #expect(keptIDs([long, short]) == [long.uuid])
  }

  @Test func justUnderHalfKeepsBoth() {
    let long = workout(watch, "07:00", "08:00")
    let short = workout("Strava", "07:40:01", "08:20:01")
    #expect(keptIDs([long, short]) == [long.uuid, short.uuid])
  }

  @Test func sameSourceOverlapKeepsBoth() {
    let first = workout("Strava", "07:00", "08:00")
    let second = workout("Strava", "07:10", "07:50")
    #expect(keptIDs([first, second]) == [first.uuid, second.uuid])
  }

  @Test func sameSourceOverlapDoesNotPullAStandaloneWorkoutIntoAGroup() {
    // Strava A and B overlap each other but only B overlaps Garmin C, so A stays alone and the Garmin run wins B's group.
    let stravaA = workout("Strava", "07:00", "08:00")
    let stravaB = workout("Strava", "07:20", "08:20")
    let garminC = workout("Garmin", "07:50", "09:20")
    #expect(keptIDs([stravaA, stravaB, garminC]) == [stravaA.uuid, garminC.uuid])
  }

  @Test func aZeroLengthWorkoutIsKeptAndChainsNothing() {
    let watchRun = workout(watch, "07:00", "08:00")
    let zeroInside = workout("Strava", "07:30", "07:30")
    let phoneRun = workout("iPhone", "07:10", "07:50")
    #expect(keptIDs([zeroInside, watchRun, phoneRun]) == [zeroInside.uuid, watchRun.uuid])
  }

  @Test func aZeroLengthWorkoutBetweenTouchingWorkoutsStaysAlone() {
    let before = workout(watch, "07:00", "08:00")
    let zeroAtBoundary = workout("Strava", "08:00", "08:00")
    let after = workout("Garmin", "08:00", "09:00")
    #expect(keptIDs([before, zeroAtBoundary, after]) == [before.uuid, zeroAtBoundary.uuid, after.uuid])
  }

  @Test func aChainKeepsTheWinningSourcesWorkouts() {
    let chainStart = workout("Strava", "07:00", "07:30")
    let chainEnd = workout("Strava", "07:40", "08:10")
    let middle = workout("Garmin", "07:10", "08:00")
    let all = [chainStart, middle, chainEnd]
    #expect(keptIDs(all, preferred: "Strava") == [chainStart.uuid, chainEnd.uuid])
    #expect(keptIDs(all, preferred: "Garmin") == [middle.uuid])
  }

  @Test func theChosenSourceWinsAndFallsBack() {
    let watchRun = workout(watch, "07:00", "08:00")
    let strava = workout("Strava", "07:00", "07:50")
    #expect(keptIDs([watchRun, strava], preferred: "Strava") == [strava.uuid])
    #expect(keptIDs([watchRun, strava], preferred: "Garmin") == [watchRun.uuid])
    #expect(keptIDs([watchRun, strava], preferred: nil) == [watchRun.uuid])
  }

  @Test func aWatchWorkoutBeatsAPhoneApp() {
    let watchRun = workout(watch, "07:00", "07:40")
    let longerPhone = workout("Strava", "07:00", "08:00")
    #expect(keptIDs([watchRun, longerPhone]) == [watchRun.uuid])
  }

  @Test func aSourceTotalCountsItsPhoneWorkoutsToo() {
    // A's Watch run plus phone run total 40 minutes; B's single Watch run is 30 and overlaps at least half of each.
    let aWatch = workout("Source A", "07:00", "07:20", device: "Apple Watch")
    let aPhone = workout("Source A", "07:20", "07:40", device: "iPhone")
    let bWatch = workout("Source B", "07:05", "07:35", device: "Apple Watch")
    #expect(keptIDs([aWatch, aPhone, bWatch]) == [aWatch.uuid, aPhone.uuid])
  }

  @Test func theWatchIsFoundByDeviceNotBySourceName() {
    let watchByDevice = workout("Garmin", "07:00", "07:40", device: "Apple Watch")
    let phoneWithWatchInName = workout("Watch Faces", "07:00", "08:00", device: "iPhone")
    #expect(keptIDs([watchByDevice, phoneWithWatchInName]) == [watchByDevice.uuid])
  }

  @Test func twoWatchSourcesRankByTotalDuration() {
    let shorter = workout("Watch A", "07:00", "07:30", device: "Apple Watch")
    let longer = workout("Watch B", "07:00", "08:00", device: "Apple Watch")
    #expect(keptIDs([shorter, longer]) == [longer.uuid])
  }

  @Test func aDurationTieGoesToTheAlphabeticallyFirstSource() {
    let first = workout("Alpha", "07:00", "08:00")
    let second = workout("Beta", "07:00", "08:00")
    #expect(keptIDs([second, first]) == [first.uuid])
  }

  @Test func withoutAWatchTheLongestTotalDurationWins() {
    let shorter = workout("Alpha", "07:00", "07:40")
    let longer = workout("Beta", "07:00", "08:00")
    #expect(keptIDs([shorter, longer]) == [longer.uuid])
  }

  @Test func severalShortWorkoutsBeatOneLongerOne() {
    let one = workout("Alpha", "07:00", "07:20")
    let two = workout("Alpha", "07:20", "07:40")
    let three = workout("Alpha", "07:40", "08:00")
    let long = workout("Beta", "07:00", "08:00", duration: 3000)
    #expect(keptIDs([one, two, three, long]) == [one.uuid, two.uuid, three.uuid])
  }

  @Test func durationNotWallClockDecides() {
    let wide = workout("Alpha", "07:00", "08:00", duration: 1200)
    let narrow = workout("Beta", "07:00", "07:45", duration: 2400)
    #expect(keptIDs([wide, narrow]) == [narrow.uuid])
  }

  @Test func outputIsSortedByStartThenUUID() {
    let lowID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let highID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let late = workout("Alpha", "09:00", "10:00")
    let tiedHigh = workout("Alpha", "07:00", "07:30", uuid: highID)
    let tiedLow = workout("Alpha", "07:00", "07:30", uuid: lowID)
    let kept = WorkoutDeduplicator.kept(from: [late, tiedHigh, tiedLow], preferredSource: nil)
    #expect(kept.map(\.uuid) == [lowID, highID, late.uuid])
  }

  @Test func copiesOnEitherSideOfMidnightBothSurvive() throws {
    try expectBothSurvive(
      firstStart: "2026-12-10T23:59:58-03:00", firstEnd: "2026-12-11T00:30:00-03:00",
      secondStart: "2026-12-11T00:00:01-03:00", secondEnd: "2026-12-11T00:30:03-03:00",
      days: ("2026-12-10", "2026-12-11"))
  }

  @Test func copiesOnEitherSideOfAMonthEndBothSurvive() throws {
    try expectBothSurvive(
      firstStart: "2026-11-30T23:59:58-03:00", firstEnd: "2026-12-01T00:30:00-03:00",
      secondStart: "2026-12-01T00:00:01-03:00", secondEnd: "2026-12-01T00:30:03-03:00",
      days: ("2026-11-30", "2026-12-01"))
  }

  private func expectBothSurvive(
    firstStart: String, firstEnd: String, secondStart: String, secondEnd: String, days: (first: String, second: String)
  ) throws {
    let store = try LocalStore.inMemory()
    let watchCopy = makeSample(
      type: .workouts, start: firstStart, end: firstEnd, value: .category("running"), source: watch,
      device: "Apple Watch", workout: WorkoutTotals(duration: 1800))
    let stravaCopy = makeSample(
      type: .workouts, start: secondStart, end: secondEnd, value: .category("running"), source: "Strava",
      workout: WorkoutTotals(duration: 1800))
    try store.applyChanges(
      HealthChanges(added: [watchCopy, stravaCopy]), for: .workouts, fallbackTimeZone: saoPaulo)
    let firstKept = WorkoutDeduplicator.kept(from: try store.workouts(day: day(days.first)), preferredSource: nil)
    let secondKept = WorkoutDeduplicator.kept(from: try store.workouts(day: day(days.second)), preferredSource: nil)
    #expect(firstKept.map(\.uuid) == [watchCopy.uuid])
    #expect(secondKept.map(\.uuid) == [stravaCopy.uuid])
  }
}
