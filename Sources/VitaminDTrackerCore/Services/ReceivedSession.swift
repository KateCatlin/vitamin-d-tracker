import Foundation

/// A sun session sent by the Sunlevel Connect service, as described to Claude.
public struct ReceivedSession: Decodable, Equatable, Identifiable, Sendable {

    public enum Problem: Error, Equatable {
        case invalid
        case notFinished
        case tooOld
    }

    /// Days shown in Edit Past Days, including today. An older session could be
    /// saved but never seen or deleted there.
    public static let daysAllowed = 14

    public var id: UUID
    /// Wall-clock time with no zone, such as "2026-12-28T13:00". The service never
    /// learns the phone's time zone, so it is read here.
    public var start: String
    public var minutes: Int
    public var skinPercent: Int
    public var cloudPercent: Int

    public init(id: UUID, start: String, minutes: Int, skinPercent: Int, cloudPercent: Int) {
        self.id = id
        self.start = start
        self.minutes = minutes
        self.skinPercent = skinPercent
        self.cloudPercent = cloudPercent
    }

    /// Checks everything again rather than trusting the service, and returns the start.
    public func startTime(now: Date = Date(),
                          calendar: Calendar = Calendar(identifier: .gregorian)) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        // Comparing the text again rejects anything the formatter guessed at.
        guard let date = formatter.date(from: start), formatter.string(from: date) == start,
              (1...480).contains(minutes), (5...100).contains(skinPercent),
              (0...100).contains(cloudPercent) else { throw Problem.invalid }
        guard date.addingTimeInterval(Double(minutes) * 60) <= now else { throw Problem.notFinished }
        guard let oldest = calendar.date(byAdding: .day, value: 1 - Self.daysAllowed,
                                         to: calendar.startOfDay(for: now)),
              date >= oldest else { throw Problem.tooOld }
        return date
    }
}
