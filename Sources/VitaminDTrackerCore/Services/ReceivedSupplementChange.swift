import Foundation

/// A supplement change sent by the Sunlevel Connect service, as described to Claude.
public struct ReceivedSupplementChange: Decodable, Equatable, Identifiable, Sendable {

    public enum Kind: String, Decodable, Sendable {
        /// One day's record, replacing whatever that day had.
        case day
        /// The regular dose from that day on.
        case plan
    }

    public enum Problem: Error, Equatable {
        case invalid
        case notYet
        case tooOld
    }

    public static let maximumDoseIU = 100_000.0

    public var id: UUID
    public var kind: Kind
    /// A calendar day with no zone, such as "2026-12-28".
    public var date: String
    public var taken: Bool
    public var doseIU: Double?
    public var type: VitaminDType?

    public init(id: UUID = UUID(), kind: Kind, date: String, taken: Bool = true, doseIU: Double? = nil,
                type: VitaminDType? = nil) {
        self.id = id
        self.kind = kind
        self.date = date
        self.taken = taken
        self.doseIU = doseIU
        self.type = type
    }

    /// Checks everything again rather than trusting the service, and returns the start of the day.
    public func day(now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) throws -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        guard let parsed = formatter.date(from: date), formatter.string(from: parsed) == date else { throw Problem.invalid }
        switch kind {
        case .day:
            if let doseIU { guard taken, (1...Self.maximumDoseIU).contains(doseIU) else { throw Problem.invalid } }
            guard type == nil || doseIU != nil else { throw Problem.invalid }
        case .plan:
            guard let doseIU, (0...Self.maximumDoseIU).contains(doseIU), type != nil else { throw Problem.invalid }
        }
        let day = calendar.startOfDay(for: parsed), today = calendar.startOfDay(for: now)
        guard day <= today else { throw Problem.notYet }
        guard let oldest = calendar.date(byAdding: .day, value: 1 - ReceivedSession.daysAllowed, to: today),
              day >= oldest else { throw Problem.tooOld }
        return day
    }
}
