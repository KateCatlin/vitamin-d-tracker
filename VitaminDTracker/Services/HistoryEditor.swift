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
        catchUpIfNeeded()
        var skipped = persistence.skippedSupplementDays
        if taken {
            skipped.remove(CivilDay(date))
        } else {
            skipped.insert(CivilDay(date))
        }
        persistence.skippedSupplementDays = skipped
        replay()
    }

    /// Records the total taken on one day, leaving the regular plan alone.
    /// - Parameter doseIU: Nil goes back to the usual dose.
    func setSupplementDose(_ doseIU: Double?, on date: Date) {
        catchUpIfNeeded()
        let day = CivilDay(date)
        var doses = persistence.customSupplementDoses
        doses[day] = doseIU
        persistence.customSupplementDoses = doses
        // Entering an amount means it was taken.
        persistence.skippedSupplementDays.remove(day)
        replay()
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
