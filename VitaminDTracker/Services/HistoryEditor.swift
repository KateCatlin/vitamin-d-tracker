import Foundation
import VitaminDTrackerCore

/// The one place that changes past days and brings the estimate up to date.
/// The History screen uses it now; anything that logs on the user's behalf
/// should go through it too.
@MainActor
final class HistoryEditor {

    static let shared = HistoryEditor()

    private let persistence: PersistenceManager

    init(persistence: PersistenceManager = .shared) {
        self.persistence = persistence
    }

    /// Adds time outside that wasn't tracked live.
    /// - Parameter id: Passing the same id again returns the saved session
    ///   instead of logging it twice.
    @discardableResult
    func logPastSession(
        id: UUID = UUID(),
        location: HomeLocation,
        startTime: Date,
        duration: TimeInterval,
        skinExposureFraction: Double,
        cloudCoverFraction: Double,
        addedByClaude: Bool = false
    ) async throws -> SunExposureSession {
        if let saved = persistence.sunSessions.first(where: { $0.id == id }) { return saved }

        func makeSession(_ hourlyUV: [HourlyUVReading]) throws -> SunExposureSession {
            try PastSunSession.make(
                id: id,
                location: location,
                startTime: startTime,
                duration: duration,
                skinExposureFraction: skinExposureFraction,
                cloudCoverFraction: cloudCoverFraction,
                skinType: persistence.userProfile.skinType,
                hourlyUV: hourlyUV,
                existingSessions: persistence.sunSessions
            )
        }

        // Validate before the weather request, and again after it in case
        // another session was saved meanwhile.
        _ = try makeSession([])
        let hourlyUV = await UVIndexProvider.shared.hourlyUVIndex(
            for: location, from: startTime, to: startTime.addingTimeInterval(duration))
        if let saved = persistence.sunSessions.first(where: { $0.id == id }) { return saved }
        var session = try makeSession(hourlyUV)
        if addedByClaude { session.addedByClaude = true }

        catchUpIfNeeded()
        saveSessions(persistence.sunSessions + [session])
        return persistence.sunSessions.first { $0.id == id } ?? session
    }

    func deleteSession(id: UUID) {
        catchUpIfNeeded()
        saveSessions(persistence.sunSessions.filter { $0.id != id })
    }

    func setSupplementTaken(_ taken: Bool, on date: Date) {
        setSupplement(taken: taken, dose: persistence.customSupplementDoses[CivilDay(date)], on: date)
    }

    /// Replaces what one day says about the supplement, leaving the regular plan alone.
    /// - Parameter dose: Nil for the usual dose. Kept while a day is off, for when
    ///   it's turned back on.
    func setSupplement(taken: Bool, dose: SupplementDayDose?, on date: Date, byClaude: Bool = false) {
        catchUpIfNeeded()
        let day = CivilDay(date)
        var skipped = persistence.skippedSupplementDays
        if taken { skipped.remove(day) } else { skipped.insert(day) }
        persistence.skippedSupplementDays = skipped
        var doses = persistence.customSupplementDoses
        doses[day] = dose
        persistence.customSupplementDoses = doses
        // A day back on its usual dose has nothing left to explain.
        var fromClaude = persistence.supplementDaysFromClaude
        if byClaude && (!taken || dose != nil) { fromClaude.insert(day) } else { fromClaude.remove(day) }
        persistence.supplementDaysFromClaude = fromClaude
        replay()
    }

    /// Changes the regular dose from a day on, including days already counted.
    func changeSupplementPlan(doseIU: Double, type: VitaminDType, from date: Date) {
        // Settle the days so far with the old plan first.
        catchUpIfNeeded()
        let calendar = Calendar(identifier: .gregorian)
        let firstDay = calendar.startOfDay(for: date)
        let plan = SupplementPlan(dailyDoseIU: doseIU, vitaminDType: type, effectiveDate: firstDay)
        // A later plan would otherwise still take over from this one.
        persistence.supplementPlans = persistence.supplementPlans
            .filter { calendar.startOfDay(for: $0.effectiveDate) < firstDay } + [plan]
        if let estimate = persistence.currentEstimate {
            persistence.dailyEvents = HistoryReplay.changingPlan(
                estimate: estimate, events: persistence.dailyEvents, to: plan, from: CivilDay(firstDay))
        }
        replay()
        NotificationCenter.default.post(name: .historyDidChange, object: nil)
    }

    /// The regular dose on each day, leaving out days without one.
    func usualPlans(on dates: [Date]) -> [Date: SupplementPlan] {
        let plans = persistence.supplementPlans.sorted { $0.effectiveDate < $1.effectiveDate }
        // The dose already applied to a day is the one its toggle removes, even if
        // the plan was changed later that day. A newer lab result replaces older entries.
        let recorded = Dictionary(
            persistence.dailyEvents.map { (CivilDay($0.date), $0) },
            uniquingKeysWith: { _, latest in latest })
        return Dictionary(uniqueKeysWithValues: dates.compactMap { date in
            let plan = recorded[CivilDay(date)].map {
                SupplementPlan(dailyDoseIU: $0.activeDoseIU, vitaminDType: $0.activeVitaminDType)
            } ?? VitaminDModel.findActivePlan(for: date, plans: plans)
            return plan.flatMap { $0.dailyDoseIU > 0 ? (date, $0) : nil }
        })
    }

    /// Applies any days missed since the app was last open.
    func catchUpIfNeeded() {
        guard let lastEstimate = persistence.currentEstimate else { return }

        let calendar = Calendar(identifier: .gregorian)
        let lastUpdate = persistence.lastDailyUpdateDate ?? lastEstimate.date
        let today = calendar.startOfDay(for: Date())
        let lastDay = calendar.startOfDay(for: lastUpdate)

        guard lastDay < today else { return }

        let profile = persistence.userProfile
        let (newEstimate, events) = DailyUpdateService.catchUp(
            lastEstimate: lastEstimate,
            currentDate: Date(),
            supplementPlans: persistence.supplementPlans,
            sunSessions: persistence.sunSessions,
            homeLocation: profile.homeLocation,
            skinType: profile.skinType,
            skippedSupplementDays: persistence.skippedSupplementDays,
            customSupplementDoses: persistence.customSupplementDoses
        )

        if !events.isEmpty {
            persistence.currentEstimate = newEstimate
            persistence.addDailyEvents(events)
            persistence.lastDailyUpdateDate = Date()
        }
    }

    /// Sessions on one day share a saturation limit, so adding or removing one
    /// can change the others. A session still being tracked scores itself.
    private func saveSessions(_ sessions: [SunExposureSession]) {
        let completed = SolarDoseModel.recalculate(sessions.filter(\.isCompleted), through: Date())
        let scored = Dictionary(completed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        persistence.sunSessions = sessions.map { scored[$0.id] ?? $0 }
        replay()
    }

    private func replay() {
        guard let estimate = persistence.currentEstimate else { return }
        let result = HistoryReplay.replay(
            estimate: estimate,
            events: persistence.dailyEvents,
            sunSessions: persistence.sunSessions,
            skippedSupplementDays: persistence.skippedSupplementDays,
            customSupplementDoses: persistence.customSupplementDoses
        )
        persistence.currentEstimate = result.estimate
        persistence.dailyEvents = result.events
        NotificationCenter.default.post(name: .historyDidChange, object: nil)
    }
}

extension Notification.Name {
    /// Posted after a past day changes. Sessions from Claude can arrive while any
    /// screen is showing, so that screen gets no `onAppear` to reload on.
    static let historyDidChange = Notification.Name("VitaminDTracker.historyDidChange")
}
