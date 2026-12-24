import XCTest
@testable import VitaminDTrackerCore

final class HistoryReplayTests: XCTestCase {

    private let calendar = Calendar(identifier: .gregorian)
    private let phoenix = HomeLocation(cityName: "Phoenix", latitude: 33.4484, longitude: -112.0740)
    /// 19:30 UTC on June 20, 2026: shortly after midday in Phoenix.
    private let midday = Date(timeIntervalSince1970: 1_781_983_800)

    private var now: Date { calendar.date(byAdding: .day, value: 6, to: midday)! }
    private var anchor: VitaminDStateEstimate {
        VitaminDStateEstimate(estimatedLevel: 30, source: .labMeasurement, confidence: .high,
                              date: calendar.date(byAdding: .day, value: -4, to: midday)!)
    }
    private var plans: [SupplementPlan] {
        [SupplementPlan(dailyDoseIU: 2000, vitaminDType: .d3,
                        effectiveDate: calendar.date(byAdding: .day, value: -60, to: midday)!)]
    }

    private func catchUp(sessions: [SunExposureSession] = [], skipped: Set<CivilDay> = [])
        -> (newEstimate: VitaminDStateEstimate, events: [DailyUpdateEvent]) {
        DailyUpdateService.catchUp(
            lastEstimate: anchor, currentDate: now, supplementPlans: plans, sunSessions: sessions,
            homeLocation: phoenix, skinType: .typeII, skippedSupplementDays: skipped)
    }

    private func pastSession(at start: Date? = nil, minutes: Double = 10, uv: [HourlyUVReading] = [],
                             existing: [SunExposureSession] = []) throws -> SunExposureSession {
        try PastSunSession.make(
            location: phoenix, startTime: start ?? midday, duration: minutes * 60,
            skinExposureFraction: 0.25, skinType: .typeII, hourlyUV: uv,
            existingSessions: existing, now: now)
    }

    // MARK: - Replay

    func testLateCorrectionsMatchHavingLoggedThemOnTime() throws {
        let sessions = SolarDoseModel.recalculate([try pastSession()], through: now)
        let skipped: Set<CivilDay> = [CivilDay(midday)]
        let onTime = catchUp(sessions: sessions, skipped: skipped)
        let before = catchUp()

        let late = HistoryReplay.replay(estimate: before.newEstimate, events: before.events,
                                        sunSessions: sessions, skippedSupplementDays: skipped)

        XCTAssertNotEqual(before.newEstimate.estimatedLevel, onTime.newEstimate.estimatedLevel, accuracy: 1e-6)
        XCTAssertEqual(late.estimate.estimatedLevel, onTime.newEstimate.estimatedLevel, accuracy: 1e-9)
        XCTAssertEqual(late.events.map(\.newLevel), onTime.events.map(\.newLevel))
    }

    func testSkippedDoseRemovesOneDecayedDose() {
        let before = catchUp()
        let after = HistoryReplay.replay(estimate: before.newEstimate, events: before.events,
                                         sunSessions: [], skippedSupplementDays: [CivilDay(midday)])
        let dose = ModelingAssumptions.dailySupplementRise(doseIU: 2000, vitaminDType: .d3)
        let expected = dose * pow(1 - ModelingAssumptions.dailyDecayRate, 6)
        XCTAssertEqual(before.newEstimate.estimatedLevel - after.estimate.estimatedLevel, expected, accuracy: 1e-9)
    }

    func testUndoRestoresTheOriginalEstimate() {
        let before = catchUp()
        let skipped = HistoryReplay.replay(estimate: before.newEstimate, events: before.events,
                                           sunSessions: [], skippedSupplementDays: [CivilDay(midday)])
        let undone = HistoryReplay.replay(estimate: skipped.estimate, events: skipped.events,
                                          sunSessions: [], skippedSupplementDays: [])
        XCTAssertEqual(undone.estimate.estimatedLevel, before.newEstimate.estimatedLevel, accuracy: 1e-9)
    }

    func testDaysBeforeANewerLabResultAreLeftAlone() {
        let old = catchUp()
        let lab = VitaminDTestResult(value: 41.5, unit: .ngPerML,
                                     testDate: calendar.date(byAdding: .day, value: 2, to: midday)!)
        let anchored = DailyUpdateService.applyLabResult(
            testResult: lab, currentDate: now, supplementPlans: plans, sunSessions: [],
            homeLocation: phoenix, skinType: .typeII)

        let result = HistoryReplay.replay(
            estimate: anchored.newEstimate, events: old.events + anchored.events,
            sunSessions: [], skippedSupplementDays: [CivilDay(midday)])

        XCTAssertEqual(result.estimate.estimatedLevel, anchored.newEstimate.estimatedLevel, accuracy: 1e-9)
        XCTAssertEqual(result.events, old.events + anchored.events)
    }

    func testLabResultDatedTodayIsNotChanged() {
        let old = catchUp()
        let today = VitaminDStateEstimate(estimatedLevel: 41.5, source: .labMeasurement,
                                          confidence: .high, date: now)
        let result = HistoryReplay.replay(estimate: today, events: old.events,
                                          sunSessions: [], skippedSupplementDays: [CivilDay(midday)])
        XCTAssertEqual(result.estimate, today)
        XCTAssertEqual(result.events, old.events)
    }

    // MARK: - Past sessions

    func testPastSessionScoresLikeALiveSession() throws {
        let past = try XCTUnwrap(SolarDoseModel.recalculate([try pastSession()], through: now).first)
        XCTAssertTrue(past.isCompleted)
        XCTAssertGreaterThan(past.estimatedEquivalentIU, 0)
        XCTAssertEqual(past.durationMinutes, 10, accuracy: 0.001)
    }

    func testRecordedUVIsUsedForItsHourOnly() throws {
        let hour = midday.addingTimeInterval(-30 * 60)
        let session = try pastSession(minutes: 60, uv: [HourlyUVReading(date: hour, uvIndex: 4)])
        let samples = try XCTUnwrap(session.calculation?.samples)
        XCTAssertEqual(samples.map(\.date), [midday, hour.addingTimeInterval(3600)])
        XCTAssertEqual(samples.map(\.source), [.weatherAdjusted, .clearSkyModel])
        XCTAssertEqual(samples[0].uvReferenceDate, hour)
    }

    func testRejectsOverlapFutureAndInvalidDuration() throws {
        let saved = try pastSession()
        XCTAssertThrowsError(try pastSession(at: midday.addingTimeInterval(300), existing: [saved])) {
            XCTAssertEqual($0 as? PastSunSession.ValidationError, .overlapsExistingSession)
        }
        XCTAssertNoThrow(try pastSession(at: midday.addingTimeInterval(600), existing: [saved]))
        XCTAssertThrowsError(try pastSession(at: now)) {
            XCTAssertEqual($0 as? PastSunSession.ValidationError, .inFuture)
        }
        XCTAssertThrowsError(try pastSession(minutes: 0)) {
            XCTAssertEqual($0 as? PastSunSession.ValidationError, .invalidDuration)
        }
    }
}
