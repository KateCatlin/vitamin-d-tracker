import XCTest
@testable import VitaminDTrackerCore

final class ReceivedSessionTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func start(_ text: String, minutes: Int = 30, skin: Int = 80, clouds: Int = 0) throws -> Date {
        try ReceivedSession(id: UUID(), start: text, minutes: minutes, skinPercent: skin, cloudPercent: clouds)
            .startTime(now: date(12, 29, 15), calendar: calendar)
    }

    private func assertProblem(_ expected: ReceivedSession.Problem, line: UInt = #line,
                               _ body: () throws -> Date) {
        XCTAssertThrowsError(try body(), line: line) {
            XCTAssertEqual($0 as? ReceivedSession.Problem, expected, line: line)
        }
    }

    func testDecodesWhatTheServiceSends() throws {
        let json = #"{"id":"6f1c1f0e-6f0b-4c5e-9d5c-0d6a6a1f2b3c","start":"2026-12-28T13:00","minutes":30,"skinPercent":85,"cloudPercent":0}"#
        let session = try JSONDecoder().decode(ReceivedSession.self, from: Data(json.utf8))
        XCTAssertEqual(session.id, UUID(uuidString: "6F1C1F0E-6F0B-4C5E-9D5C-0D6A6A1F2B3C"))
        XCTAssertEqual(try session.startTime(now: date(12, 29, 15), calendar: calendar), date(12, 28, 13))
    }

    func testRejectsValuesTheAppCannotUse() {
        for text in ["2026-02-30T13:00", "2026-12-28T13:00Z", "2026-12-28 13:00", "yesterday", ""] {
            assertProblem(.invalid) { try start(text) }
        }
        // 2:30 AM did not happen on this day.
        assertProblem(.invalid) { try start("2026-03-08T02:30") }
        assertProblem(.invalid) { try start("2026-12-28T13:00", minutes: 0) }
        assertProblem(.invalid) { try start("2026-12-28T13:00", minutes: 481) }
        assertProblem(.invalid) { try start("2026-12-28T13:00", skin: 4) }
        assertProblem(.invalid) { try start("2026-12-28T13:00", skin: 101) }
        assertProblem(.invalid) { try start("2026-12-28T13:00", clouds: 101) }
    }

    func testOnlyFinishedSessionsFromTheDaysShown() throws {
        XCTAssertNoThrow(try start("2026-12-29T14:30"))
        assertProblem(.notFinished) { try start("2026-12-29T14:31") }
        XCTAssertNoThrow(try start("2026-12-16T00:00"))
        assertProblem(.tooOld) { try start("2026-12-15T23:59") }
    }

    func testUsesTheNamedCityAndItsClock() throws {
        let json = #"{"id":"6f1c1f0e-6f0b-4c5e-9d5c-0d6a6a1f2b3c","start":"2026-12-28T13:00","minutes":30,"skinPercent":5,"cloudPercent":0,"place":{"name":"New York","latitude":40.71,"longitude":-74.01,"timeZone":"America/New_York"}}"#
        let session = try JSONDecoder().decode(ReceivedSession.self, from: Data(json.utf8))
        // 1 PM in New York is 10 AM on this phone.
        XCTAssertEqual(try session.startTime(now: date(12, 29, 15), calendar: calendar), date(12, 28, 10))
        let location = try XCTUnwrap(session.location())
        XCTAssertEqual(location.cityName, "New York")
        XCTAssertEqual(location.timeZone.identifier, "America/New_York")
    }

    func testRejectsAPlaceItCannotUse() {
        let good = ReceivedSession.Place(name: "Oslo", latitude: 59.9, longitude: 10.8, timeZone: "Europe/Oslo")
        for change in [{ $0.name = " " }, { $0.latitude = 91 }, { $0.longitude = 181 }, { $0.timeZone = "Nowhere/Here" }]
            as [(inout ReceivedSession.Place) -> Void] {
            var place = good
            change(&place)
            let session = ReceivedSession(id: UUID(), start: "2026-12-28T13:00", minutes: 30, skinPercent: 5,
                                          cloudPercent: 0, place: place)
            assertProblem(.invalid) { try session.startTime(now: date(12, 29, 15), calendar: calendar) }
        }
    }

    func testLocationsSavedBeforeTimeZonesStillLoad() throws {
        let old = #"{"cityName":"Honolulu","country":"US","latitude":21.3069,"longitude":-157.8583}"#
        let location = try JSONDecoder().decode(HomeLocation.self, from: Data(old.utf8))
        XCTAssertNil(location.timeZoneIdentifier)
        XCTAssertEqual(location.timeZone.identifier, "Pacific/Honolulu")
        let moved = try JSONDecoder().decode(HomeLocation.self, from: JSONEncoder().encode(location.onItsOwnClock))
        XCTAssertEqual(moved.timeZoneIdentifier, "Pacific/Honolulu")
    }

    func testSessionsSavedBeforeTheClaudeLabelStillLoad() throws {
        let home = HomeLocation(cityName: "Seattle", latitude: 47.6, longitude: -122.3)
        var session = SunExposureSession(location: home, startTime: date(12, 28, 13), isCompleted: true)
        let saved = try JSONEncoder().encode(session)
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("addedByClaude"))
        XCTAssertNil(try JSONDecoder().decode(SunExposureSession.self, from: saved).addedByClaude)
        // Rescoring a day, which happens on every change, must keep the label.
        session.addedByClaude = true
        XCTAssertEqual(SolarDoseModel.recalculate([session], through: date(12, 29, 15)).first?.addedByClaude, true)
    }
}
