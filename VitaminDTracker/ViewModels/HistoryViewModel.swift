import Foundation
import VitaminDTrackerCore

#if canImport(Combine)
import Combine
#endif

/// View model for reviewing and correcting the last two weeks.
@MainActor
final class HistoryViewModel: ObservableObject {

    struct Day: Identifiable {
        let date: Date
        /// Nil when no supplement plan covered the day.
        let doseText: String?
        let supplementTaken: Bool
        let sessions: [SunExposureSession]
        var id: Date { date }
    }

    @Published var days: [Day] = []

    // New session fields
    @Published var showAddSession = false
    @Published var startTime = Date()
    @Published var durationMinutes = 10
    @Published var skinExposureFraction = 0.25
    @Published var cloudCoverFraction = 0.0
    @Published var isSaving = false
    @Published var errorMessage: String?

    private let persistence = PersistenceManager.shared
    private let editor = HistoryEditor.shared
    private static let daysShown = 14

    var canAddSession: Bool { persistence.userProfile.homeLocation != nil }

    var cityName: String { persistence.userProfile.homeLocation?.displayName ?? "" }

    func loadData() {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date())
        let plans = persistence.supplementPlans.sorted { $0.effectiveDate < $1.effectiveDate }
        let skipped = persistence.skippedSupplementDays
        let sessions = persistence.sunSessions
            .filter(\.isCompleted)
            .sorted { $0.startTime < $1.startTime }

        days = (0..<Self.daysShown).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let plan = VitaminDModel.findActivePlan(for: date, plans: plans)
                .flatMap { $0.dailyDoseIU > 0 ? $0 : nil }
            return Day(
                date: date,
                doseText: plan.map { "\(Int($0.dailyDoseIU)) IU \($0.vitaminDType.rawValue)" },
                supplementTaken: !skipped.contains(CivilDay(date)),
                sessions: sessions.filter { calendar.isDate($0.startTime, inSameDayAs: date) }
            )
        }
    }

    func setSupplementTaken(_ taken: Bool, on day: Day) {
        editor.setSupplementTaken(taken, on: day.date)
        loadData()
    }

    func deleteSessions(at offsets: IndexSet, on day: Day) {
        for index in offsets {
            editor.deleteSession(id: day.sessions[index].id)
        }
        loadData()
    }

    func beginAddingSession() {
        startTime = Date().addingTimeInterval(-Double(durationMinutes) * 60)
        errorMessage = nil
        showAddSession = true
    }

    func saveSession() async {
        guard !isSaving, let location = persistence.userProfile.homeLocation else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await editor.logPastSession(
                location: location,
                startTime: startTime,
                duration: Double(durationMinutes) * 60,
                skinExposureFraction: skinExposureFraction,
                cloudCoverFraction: cloudCoverFraction
            )
            showAddSession = false
            loadData()
        } catch PastSunSession.ValidationError.inFuture {
            errorMessage = "That time hasn't finished yet. Choose an earlier start or a shorter time."
        } catch PastSunSession.ValidationError.overlapsExistingSession {
            errorMessage = "You already have a sun session during that time."
        } catch {
            errorMessage = "This couldn't be saved. Check the time and try again."
        }
    }
}
