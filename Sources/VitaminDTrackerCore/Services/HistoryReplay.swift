import Foundation

/// Reapplies the daily ledger after a past sun session or supplement day changes.
///
/// Replays the recorded days rather than starting again from the lab result, so
/// each day keeps the dose, city and skin type that applied when it was recorded.
public enum HistoryReplay {

    /// - Returns: The corrected estimate and the full ledger. Both are unchanged
    ///   when no recorded day leads to the current estimate, such as right after
    ///   a lab result dated today: that measurement already reflects the past.
    public static func replay(
        estimate: VitaminDStateEstimate,
        events: [DailyUpdateEvent],
        sunSessions: [SunExposureSession],
        skippedSupplementDays: Set<CivilDay>,
        customSupplementDoses: [CivilDay: SupplementDayDose] = [:]
    ) -> (estimate: VitaminDStateEstimate, events: [DailyUpdateEvent]) {
        guard let start = currentRunStart(estimate: estimate, events: events) else {
            return (estimate, events)
        }
        let calendar = Calendar(identifier: .gregorian)
        var events = events
        var level = events[start].previousLevel

        for index in start..<events.count {
            var event = events[index]
            let plan = SupplementPlan(dailyDoseIU: event.activeDoseIU,
                                      vitaminDType: event.activeVitaminDType)
            let day = CivilDay(event.date, calendar: calendar)
            event.sunExposureGain = VitaminDModel.sunGainForDay(
                date: event.date, sessions: sunSessions, calendar: calendar)
            let update = VitaminDModel.applyDailyUpdate(
                currentLevel: level, plan: plan.taking(customSupplementDoses[day]),
                supplementTaken: !skippedSupplementDays.contains(day),
                sunGain: event.sunExposureGain, backgroundGain: event.backgroundGain)
            event.previousLevel = level
            event.decayAmount = update.decayAmount
            event.supplementGain = update.supplementGain
            event.newLevel = update.newLevel
            events[index] = event
            level = update.newLevel
        }

        var corrected = estimate
        corrected.estimatedLevel = level
        return (corrected, events)
    }

    /// Records a different regular dose from `day` on, for `replay` to apply.
    /// Days that don't lead to the current estimate stay as they were.
    public static func changingPlan(
        estimate: VitaminDStateEstimate, events: [DailyUpdateEvent], to plan: SupplementPlan, from day: CivilDay
    ) -> [DailyUpdateEvent] {
        guard let start = currentRunStart(estimate: estimate, events: events) else { return events }
        var events = events
        for index in start..<events.count where CivilDay(events[index].date) >= day {
            events[index].activeDoseIU = plan.dailyDoseIU
            events[index].activeVitaminDType = plan.vitaminDType
        }
        return events
    }

    /// The ledger keeps days from before a newer lab result, so find the unbroken
    /// run of days that ends at the current estimate.
    private static func currentRunStart(
        estimate: VitaminDStateEstimate, events: [DailyUpdateEvent]
    ) -> Int? {
        guard let last = events.last, matches(last.newLevel, estimate.estimatedLevel) else { return nil }
        var start = events.count - 1
        while start > 0,
              events[start - 1].date < events[start].date,
              matches(events[start - 1].newLevel, events[start].previousLevel) {
            start -= 1
        }
        return start
    }

    private static func matches(_ lhs: Double, _ rhs: Double) -> Bool {
        abs(lhs - rhs) < 1e-9
    }
}
