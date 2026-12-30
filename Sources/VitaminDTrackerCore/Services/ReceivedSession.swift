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

    /// The city the user named, such as one they were visiting.
    public struct Place: Decodable, Equatable, Sendable {
        public var name: String
        public var latitude: Double
        public var longitude: Double
        public var timeZone: String

        public init(name: String, latitude: Double, longitude: Double, timeZone: String) {
            self.name = name
            self.latitude = latitude
            self.longitude = longitude
            self.timeZone = timeZone
        }
    }

    public var id: UUID
    /// Wall-clock time with no zone, such as "2026-12-28T13:00": on the place's clock,
    /// or the phone's when no place was named.
    public var start: String
    public var minutes: Int
    public var skinPercent: Int
    public var cloudPercent: Int
    public var place: Place?

    public init(id: UUID, start: String, minutes: Int, skinPercent: Int, cloudPercent: Int, place: Place? = nil) {
        self.id = id
        self.start = start
        self.minutes = minutes
        self.skinPercent = skinPercent
        self.cloudPercent = cloudPercent
        self.place = place
    }

    /// Where the session was, or nil to use the saved city.
    public func location() throws -> HomeLocation? {
        guard let place else { return nil }
        let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(name.count), (-90...90).contains(place.latitude),
              (-180...180).contains(place.longitude),
              TimeZone(identifier: place.timeZone) != nil else { throw Problem.invalid }
        return HomeLocation(cityName: name, latitude: place.latitude, longitude: place.longitude,
                            timeZoneIdentifier: place.timeZone)
    }

    /// Checks everything again rather than trusting the service, and returns the start.
    public func startTime(now: Date = Date(),
                          calendar: Calendar = Calendar(identifier: .gregorian)) throws -> Date {
        let zone = try location()?.timeZone ?? calendar.timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = zone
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
