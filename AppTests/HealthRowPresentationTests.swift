import Foundation
import Testing
import VitalCourierCore

@testable import VitalCourier

@Suite struct HealthRowPresentationTests {
  let today = day("2026-11-16")
  let english = StatusDateFormatter(localization: .english, timeZone: saoPaulo)

  func snapshot(
    daily: [HealthType: String] = [:], sleepSource: String? = nil, flowDay: String? = nil, flow: String? = nil,
    spottingDay: String? = nil
  ) -> StoreStatusSnapshot {
    StoreStatusSnapshot(
      latestRun: nil, lastSuccessfulReadAt: nil, dailyValuesFailureStreakStart: nil,
      latestDailyValueDays: daily.mapValues(day), latestSleepSource: sleepSource, latestFlowDay: flowDay.map(day),
      latestFlow: flow, latestSpottingDay: spottingDay.map(day)
    )
  }

  func resolve(
    _ type: HealthType, _ snapshot: StoreStatusSnapshot?, today: DayKey? = nil
  ) -> HealthRowPresentation {
    HealthRowPresentation.resolve(
      type: type, snapshot: snapshot, today: today ?? self.today, formatter: english)
  }

  @Test func dailyTypeUpdatedTodayReadsItsDay() {
    let row = resolve(.steps, snapshot(daily: [.steps: "2026-11-16"]))
    #expect(row.valueText == "Updated today")
    #expect(row.isSilent == false)
    #expect(row.latestDay == day("2026-11-16"))
  }

  @Test func dailyTypeSilentAfter30Days() {
    let row = resolve(.steps, snapshot(daily: [.steps: "2026-10-17"]))
    #expect(row.valueText == "No data received in 30 days")
    #expect(row.isSilent == true)
  }

  @Test func sleepCarriesItsSource() {
    let withSource = snapshot(daily: [.sleep: "2026-11-16", .steps: "2026-11-16"], sleepSource: "Apple Watch")
    #expect(resolve(.sleep, withSource).valueText == "Updated today · Apple Watch")
    #expect(resolve(.steps, withSource).valueText == "Updated today")
  }

  @Test func flowUsesTheCycleTextAndIsNeverSilent() {
    let flowSnapshot = snapshot(flowDay: "2026-09-01", flow: "heavy")
    let row = resolve(.menstrualFlow, flowSnapshot)
    #expect(
      row.valueText
        == CycleRowText.valueText(for: .menstrualFlow, snapshot: flowSnapshot, formatter: english, today: today))
    #expect(row.isSilent == false)
    #expect(row.latestDay == day("2026-09-01"))
  }

  @Test func spottingUsesItsOwnDay() {
    let row = resolve(.spotting, snapshot(spottingDay: "2026-11-15"))
    #expect(row.latestDay == day("2026-11-15"))
    #expect(row.isSilent == false)
  }

  @Test func nilSnapshotResolvesEveryPathWithoutData() {
    for type in HealthType.allCases {
      let row = resolve(type, nil)
      #expect(row.latestDay == nil)
      #expect(row.isSilent == false)
      #expect(row.valueText == (HealthType.cycleTypes.contains(type) ? "No entries yet" : "No data yet"))
    }
  }

  @Test func neverSeenTypeSaysNoDataYetHoweverLateTheDate() {
    let row = resolve(.steps, snapshot(), today: day("2027-11-16"))
    #expect(row.isSilent == false)
    #expect(row.valueText == "No data yet")
    #expect(row.latestDay == nil)
  }

  @Test func dailyTypeJustUnder30DaysIsNotSilent() {
    let row = resolve(.steps, snapshot(daily: [.steps: "2026-10-18"]))
    #expect(row.isSilent == false)
    #expect(row.valueText == "Updated Oct 18")
  }

  @Test func handAddedTypeNeverWarnsHoweverOld() {
    let row = resolve(.weight, snapshot(daily: [.weight: "2025-11-16"]))
    #expect(row.isSilent == false)
    #expect(row.valueText == "Updated Nov 16, 2025")
  }
}
