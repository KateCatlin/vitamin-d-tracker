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

    func testOneDayDoseAddsOnlyTheExtraAmount() {
        let before = catchUp()
        let doses = [CivilDay(midday): SupplementDayDose(doseIU: 5000)]
        let late = HistoryReplay.replay(estimate: before.newEstimate, events: before.events, sunSessions: [],
                                        skippedSupplementDays: [], customSupplementDoses: doses)
        let extra = ModelingAssumptions.dailySupplementRise(doseIU: 3000, vitaminDType: .d3)
        let expected = extra * pow(1 - ModelingAssumptions.dailyDecayRate, 6)
        XCTAssertEqual(late.estimate.estimatedLevel - before.newEstimate.estimatedLevel, expected, accuracy: 1e-9)

        // Entering it before the day is processed gives the same result.
        let onTime = DailyUpdateService.catchUp(
            lastEstimate: anchor, currentDate: now, supplementPlans: plans, sunSessions: [],
            homeLocation: phoenix, skinType: .typeII, customSupplementDoses: doses)
        XCTAssertEqual(late.events.map(\.newLevel), onTime.events.map(\.newLevel))

        // The ledger keeps the usual dose, so clearing the edit restores it exactly.
        XCTAssertEqual(late.events.map(\.activeDoseIU), before.events.map(\.activeDoseIU))
        let undone = HistoryReplay.replay(estimate: late.estimate, events: late.events,
                                          sunSessions: [], skippedSupplementDays: [])
        XCTAssertEqual(undone.estimate.estimatedLevel, before.newEstimate.estimatedLevel, accuracy: 1e-9)
    }

    func testOneDayDoseIsKeptWhenALabResultReplaysTheDay() {
        let lab = VitaminDTestResult(value: 30, unit: .ngPerML, testDate: anchor.date)
        let doses = [CivilDay(midday): SupplementDayDose(doseIU: 5000)]
        let result = DailyUpdateService.applyLabResult(
            testResult: lab, currentDate: now, supplementPlans: plans, sunSessions: [],
            homeLocation: phoenix, skinType: .typeII, customSupplementDoses: doses)
        let edited = result.events.filter { $0.supplementGain > result.events[0].supplementGain }
        XCTAssertEqual(edited.map { CivilDay($0.date) }, [CivilDay(midday)])
    }

    func testSkippedDayAndDayWithoutAPlanIgnoreTheCustomDose() {
        let day = CivilDay(midday)
        let before = catchUp()
        let skipped = HistoryReplay.replay(estimate: before.newEstimate, events: before.events, sunSessions: [],
                                           skippedSupplementDays: [day], customSupplementDoses: [day: .init(doseIU: 5000)])
        XCTAssertEqual(skipped.events.first { CivilDay($0.date) == day }?.supplementGain, 0)

        let noPlan = DailyUpdateService.catchUp(
            lastEstimate: anchor, currentDate: now, supplementPlans: [], sunSessions: [],
            homeLocation: phoenix, skinType: .typeII, customSupplementDoses: [day: .init(doseIU: 5000)])
        XCTAssertTrue(noPlan.events.allSatisfy { $0.supplementGain == 0 })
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

    func testSunReleaseStartsTheNextDayWhenTheCityIsWestOfThePhone() throws {
        var phone = Calendar(identifier: .gregorian)
        phone.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let honolulu = HomeLocation(cityName: "Honolulu", latitude: 21.3069, longitude: -157.8583)
        let noon = try XCTUnwrap(phone.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)))
        let walk = try PastSunSession.make(
            location: honolulu, startTime: noon, duration: 600, skinExposureFraction: 0.25,
            skinType: .typeII, now: noon.addingTimeInterval(86_400))
        let session = try XCTUnwrap(
            SolarDoseModel.recalculate([walk], through: noon.addingTimeInterval(86_400)).first)
        XCTAssertGreaterThan(session.estimatedSerumInput, 0)

        for age in 0...2 {
            let day = phone.startOfDay(for: try XCTUnwrap(phone.date(byAdding: .day, value: age, to: noon)))
            XCTAssertEqual(
                VitaminDModel.sunGainForDay(date: day, sessions: [session], calendar: phone),
                session.estimatedSerumInput * SolarDoseModel.releasedFraction(daysAfterExposure: age),
                accuracy: 1e-12, "\(age) days after the walk")
        }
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

    /// A 3 PM winter walk in Seattle with only the face showing.
    func testLowWinterSunCountsForALittleInsteadOfNothing() throws {
        let seattle = HomeLocation(cityName: "Seattle", latitude: 47.6062, longitude: -122.3321)
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = seattle.timeZone
        func walk(hour: Int, uv: Double?) throws -> Double {
            let start = try XCTUnwrap(clock.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour)))
            let session = try PastSunSession.make(
                location: seattle, startTime: start, duration: 1800, skinExposureFraction: 0.05, skinType: .typeIII,
                hourlyUV: uv.map { [HourlyUVReading(date: start, uvIndex: $0)] } ?? [], now: .distantFuture)
            return try XCTUnwrap(SolarDoseModel.recalculate([session], through: .distantFuture).first).estimatedEquivalentIU
        }
        let clearSky = try walk(hour: 15, uv: nil)
        XCTAssertGreaterThan(clearSky, 0)
        XCTAssertLessThan(clearSky, 10)
        XCTAssertEqual(try walk(hour: 15, uv: 0), clearSky, accuracy: clearSky * 0.05)
        // A rounded-down reading can't stand for more UV than it could have hidden.
        XCTAssertLessThan(try walk(hour: 12, uv: 0), try walk(hour: 12, uv: 1) / 2)
        XCTAssertGreaterThan(try walk(hour: 12, uv: 0), 0)
        XCTAssertEqual(try walk(hour: 22, uv: 0), 0)
    }

    func testTinyAmountsNeverLookLikeNothing() {
        XCTAssertEqual(UnitConversion.formattedIUGain(0), "+0 IU")
        XCTAssertEqual(UnitConversion.formattedIUGain(0.02), "+<1 IU")
        XCTAssertEqual(UnitConversion.formattedIUGain(4.41), "+4 IU")
        XCTAssertEqual(UnitConversion.formattedIUGain(2403.2), "+2403 IU")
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
