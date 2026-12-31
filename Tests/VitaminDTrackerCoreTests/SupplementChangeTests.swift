import XCTest
@testable import VitaminDTrackerCore

final class SupplementChangeTests: XCTestCase {

    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_781_983_800)

    private func day(_ ago: Int) -> Date {
        calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: now))!
    }

    private func text(_ ago: Int) -> String {
        let day = CivilDay(day(ago))
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }

    private func assertProblem(_ expected: ReceivedSupplementChange.Problem, _ change: ReceivedSupplementChange,
                               line: UInt = #line) {
        XCTAssertThrowsError(try change.day(now: now), line: line) {
            XCTAssertEqual($0 as? ReceivedSupplementChange.Problem, expected, line: line)
        }
    }

    // MARK: - Reading changes

    func testDecodesWhatTheServiceSends() throws {
        let json = #"[{"id":"6f1c1f0e-6f0b-4c5e-9d5c-0d6a6a1f2b3c","kind":"day","date":"\#(text(1))","taken":false,"doseIU":null,"type":null},{"id":"7f1c1f0e-6f0b-4c5e-9d5c-0d6a6a1f2b3c","kind":"plan","date":"\#(text(0))","taken":true,"doseIU":2000,"type":"D2"}]"#
        let changes = try JSONDecoder().decode([ReceivedSupplementChange].self, from: Data(json.utf8))
        XCTAssertEqual(try changes.map { try $0.day(now: now) }, [day(1), day(0)])
        XCTAssertFalse(changes[0].taken)
        XCTAssertEqual(changes[1].type, .d2)
    }

    func testRejectsWhatTheAppCannotUse() {
        assertProblem(.notYet, .init(kind: .day, date: text(-1)))
        assertProblem(.tooOld, .init(kind: .day, date: text(14)))
        XCTAssertNoThrow(try ReceivedSupplementChange(kind: .day, date: text(13)).day(now: now))
        for change: ReceivedSupplementChange in [
            .init(kind: .day, date: "2026-02-30"), .init(kind: .day, date: "yesterday"),
            .init(kind: .day, date: text(1), taken: false, doseIU: 1000), .init(kind: .day, date: text(1), doseIU: 0),
            .init(kind: .day, date: text(1), type: .d2), .init(kind: .plan, date: text(1), doseIU: 1000),
            .init(kind: .plan, date: text(1), type: .d3), .init(kind: .plan, date: text(1), doseIU: 100_001, type: .d3),
        ] { assertProblem(.invalid, change) }
        XCTAssertNoThrow(try ReceivedSupplementChange(kind: .plan, date: text(1), doseIU: 0, type: .d3).day(now: now))
    }

    // MARK: - Applying them

    private var anchor: VitaminDStateEstimate {
        VitaminDStateEstimate(estimatedLevel: 30, source: .labMeasurement, confidence: .high, date: day(6))
    }

    private func catchUp(_ plans: [SupplementPlan], doses: [CivilDay: SupplementDayDose] = [:])
        -> (newEstimate: VitaminDStateEstimate, events: [DailyUpdateEvent]) {
        DailyUpdateService.catchUp(lastEstimate: anchor, currentDate: now, supplementPlans: plans, sunSessions: [],
                                   customSupplementDoses: doses)
    }

    func testADayCanBeADifferentType() {
        let plan = SupplementPlan(dailyDoseIU: 2000, vitaminDType: .d3, effectiveDate: day(30))
        func gain(_ dose: SupplementDayDose) -> Double {
            catchUp([plan], doses: [CivilDay(day(2)): dose]).events.first { CivilDay($0.date) == CivilDay(day(2)) }!.supplementGain
        }
        XCTAssertEqual(gain(.init(doseIU: 2000, vitaminDType: .d2)), gain(.init(doseIU: 2000)) / 2, accuracy: 1e-12)
    }

    func testChangingThePlanLateMatchesHavingChangedItOnTime() {
        let old = SupplementPlan(dailyDoseIU: 1000, vitaminDType: .d3, effectiveDate: day(30))
        let new = SupplementPlan(dailyDoseIU: 4000, vitaminDType: .d2, effectiveDate: day(3))
        let before = catchUp([old]), onTime = catchUp([old, new])
        let events = HistoryReplay.changingPlan(estimate: before.newEstimate, events: before.events, to: new, from: CivilDay(day(3)))
        let late = HistoryReplay.replay(estimate: before.newEstimate, events: events, sunSessions: [], skippedSupplementDays: [])
        XCTAssertEqual(late.estimate.estimatedLevel, onTime.newEstimate.estimatedLevel, accuracy: 1e-9)
        XCTAssertEqual(late.events.map(\.activeDoseIU), onTime.events.map(\.activeDoseIU))
        XCTAssertNotEqual(late.estimate.estimatedLevel, before.newEstimate.estimatedLevel, accuracy: 1e-6)
    }

    func testChangingThePlanLeavesDaysBeforeALabResultAlone() {
        let old = catchUp([SupplementPlan(dailyDoseIU: 1000, vitaminDType: .d3, effectiveDate: day(30))])
        let lab = VitaminDStateEstimate(estimatedLevel: 41.5, source: .labMeasurement, confidence: .high, date: now)
        XCTAssertEqual(HistoryReplay.changingPlan(
            estimate: lab, events: old.events, to: SupplementPlan(dailyDoseIU: 0, vitaminDType: .d3), from: CivilDay(day(5))),
            old.events)
    }

    func testDosesSavedAsPlainNumbersStillLoad() throws {
        let old = try JSONEncoder().encode([CivilDay(now): 3000.0])
        XCTAssertEqual(try JSONDecoder().decode([CivilDay: SupplementDayDose].self, from: old), [CivilDay(now): .init(doseIU: 3000)])
        let new = [CivilDay(now): SupplementDayDose(doseIU: 3000, vitaminDType: .d2)]
        XCTAssertEqual(try JSONDecoder().decode([CivilDay: SupplementDayDose].self, from: JSONEncoder().encode(new)), new)
    }
}
