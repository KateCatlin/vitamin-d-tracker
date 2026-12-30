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
}
