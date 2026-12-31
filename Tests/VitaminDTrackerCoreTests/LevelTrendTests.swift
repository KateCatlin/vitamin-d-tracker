import XCTest
@testable import VitaminDTrackerCore

final class LevelTrendTests: XCTestCase {

    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_781_983_800)

    private func day(_ ago: Int) -> Date {
        calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: now))!
    }

    private func history(level: Double, daysAgo: Int, dose: Double) -> (newEstimate: VitaminDStateEstimate, events: [DailyUpdateEvent]) {
        DailyUpdateService.catchUp(
            lastEstimate: VitaminDStateEstimate(estimatedLevel: level, source: .labMeasurement, confidence: .high, date: day(daysAgo)),
            currentDate: now,
            supplementPlans: [SupplementPlan(dailyDoseIU: dose, vitaminDType: .d3, effectiveDate: day(400))],
            sunSessions: [])
    }

    private func trend(_ history: (newEstimate: VitaminDStateEstimate, events: [DailyUpdateEvent])) -> LevelTrend {
        LevelTrend(estimate: history.newEstimate, events: history.events, now: now)
    }

    func testHasOnePointADayFromTheBloodTestToToday() {
        let recent = history(level: 32, daysAgo: 9, dose: 1000)
        let trend = trend(recent)
        XCTAssertEqual(trend.points.map(\.date), (0...9).reversed().map(day))
        XCTAssertEqual(trend.points.first?.level, 32)
        XCTAssertEqual(trend.points.last?.level, recent.newEstimate.estimatedLevel)
        XCTAssertTrue(trend.startsAtAnchor)
    }

    func testShowsAtMostThirtyDays() {
        let trend = trend(history(level: 32, daysAgo: 90, dose: 1000))
        XCTAssertEqual(trend.points.count, 30)
        XCTAssertEqual(trend.points.first?.date, day(29))
        XCTAssertFalse(trend.startsAtAnchor)
    }

    func testLeavesOutEstimatesFromBeforeANewerBloodTest() {
        let old = history(level: 18, daysAgo: 60, dose: 0)
        let new = history(level: 41, daysAgo: 5, dose: 1000)
        let trend = LevelTrend(estimate: new.newEstimate, events: old.events + new.events, now: now)
        XCTAssertEqual(trend.points.count, 6)
        XCTAssertEqual(trend.points.first?.level, 41)
    }

    func testSaysWhichWayTheLastWeekWent() throws {
        XCTAssertEqual(trend(history(level: 20, daysAgo: 20, dose: 10_000)).direction, .up)
        XCTAssertEqual(trend(history(level: 60, daysAgo: 20, dose: 0)).direction, .down)
        XCTAssertEqual(trend(history(level: 0.2, daysAgo: 20, dose: 0)).direction, .steady)

        let falling = history(level: 60, daysAgo: 20, dose: 0)
        let change = try XCTUnwrap(trend(falling).recentChange)
        XCTAssertEqual(change.days, 7)
        XCTAssertEqual(change.amount, falling.newEstimate.estimatedLevel * (1 - pow(1 - ModelingAssumptions.dailyDecayRate, -7)), accuracy: 1e-9)
        XCTAssertEqual(trend(history(level: 60, daysAgo: 3, dose: 0)).recentChange?.days, 3)
    }

    func testABloodTestTodayHasNoTrendYet() {
        let today = VitaminDStateEstimate(estimatedLevel: 41, source: .labMeasurement, confidence: .high, date: now)
        let trend = LevelTrend(estimate: today, events: history(level: 18, daysAgo: 60, dose: 0).events, now: now)
        XCTAssertEqual(trend.points, [.init(date: day(0), level: 41)])
        XCTAssertNil(trend.direction)
        XCTAssertTrue(LevelTrend(estimate: nil, events: [], now: now).points.isEmpty)
    }
}
