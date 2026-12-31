import Foundation

/// The estimated level on each recent day, for showing which way it's heading.
public struct LevelTrend: Equatable, Sendable {

    public struct Point: Equatable, Identifiable, Sendable {
        public var date: Date
        public var level: Double
        public var id: Date { date }

        public init(date: Date, level: Double) {
            self.date = date
            self.level = level
        }
    }

    public enum Direction: Equatable, Sendable {
        case up, down, steady
    }

    /// Smaller changes than this are within what the model can tell apart.
    public static let steadyRange = 0.5
    public static let daysCompared = 7

    /// One per day, oldest first.
    public var points: [Point]
    /// True when the first point is the blood test or first estimate everything since builds on.
    public var startsAtAnchor: Bool

    /// Starts at the latest blood test or onboarding. Joining it to the estimates
    /// before that would draw a jump that never happened.
    public init(estimate: VitaminDStateEstimate?, events: [DailyUpdateEvent], now: Date = Date(), days: Int = 30) {
        points = []
        startsAtAnchor = false
        guard let estimate else { return }
        let calendar = Calendar(identifier: .gregorian)
        guard let start = HistoryReplay.currentRunStart(estimate: estimate, events: events) else {
            points = [Point(date: calendar.startOfDay(for: estimate.date), level: estimate.estimatedLevel)]
            startsAtAnchor = true
            return
        }
        let run = events[start...]
        points = run.map { Point(date: $0.date, level: $0.newLevel) }
        if let anchor = calendar.date(byAdding: .day, value: -1, to: events[start].date) {
            points.insert(Point(date: anchor, level: events[start].previousLevel), at: 0)
        }
        let everything = points.count
        if let oldest = calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now)) {
            points.removeAll { $0.date < oldest }
        }
        startsAtAnchor = points.count == everything
    }

    /// How much the level moved over the last week, or since the start if that's sooner.
    /// Nil until there are two days to compare.
    public var recentChange: (amount: Double, days: Int)? {
        guard let last = points.last, points.count > 1 else { return nil }
        let days = min(Self.daysCompared, points.count - 1)
        return (last.level - points[points.count - 1 - days].level, days)
    }

    public var direction: Direction? {
        recentChange.map { abs($0.amount) < Self.steadyRange ? .steady : $0.amount > 0 ? .up : .down }
    }

    /// The point nearest a date, such as where a finger is on the chart.
    public func point(nearest date: Date) -> Point? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}
