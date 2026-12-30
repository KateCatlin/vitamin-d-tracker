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
        let usualPlan: SupplementPlan?
        /// The day's total, when it differed from the plan.
        let customDoseIU: Double?
        let supplementTaken: Bool
        let sessions: [SunExposureSession]
        var id: Date { date }

        var doseText: String? {
            usualPlan.map { "\(Int(customDoseIU ?? $0.dailyDoseIU)) IU \($0.vitaminDType.rawValue)" }
        }
    }

    static let maximumDoseIU = 1_000_000

    @Published var days: [Day] = []

    // One-day dose fields
    @Published var editingDoseDay: Day?
    @Published var newDoseText = ""

    // New session fields
    @Published var showAddSession = false
    @Published var startTime = Date()
    /// Where the new session was. Changing it keeps the time on the clock the same.
    @Published var cityName = "" {
        didSet { if oldValue != cityName, !oldValue.isEmpty { moveStart(from: clock(in: oldValue)) } }
    }
    @Published var durationMinutes = 10
    @Published var skinExposureFraction = 0.25
    @Published var cloudCoverFraction = 0.0
    @Published var isSaving = false
    @Published var errorMessage: String?

    private let persistence = PersistenceManager.shared
    private let editor = HistoryEditor.shared
    private static let daysShown = 14

    var canAddSession: Bool { persistence.userProfile.homeLocation != nil }

    private var home: HomeLocation? { persistence.userProfile.homeLocation }

    /// The saved city first, then the rest.
    var cityChoices: [HomeLocation] {
        (home.map { [$0] } ?? []) + CityDatabase.cities.filter { $0.cityName != home?.cityName }
    }

    /// The saved city keeps using the phone's clock. Anywhere else uses its own.
    private func location(named name: String) -> HomeLocation? {
        name == home?.cityName ? home : CityDatabase.cities.first { $0.cityName == name }?.onItsOwnClock
    }

    private func clock(in name: String) -> TimeZone {
        guard let place = location(named: name), place.timeZoneIdentifier != nil else { return .current }
        return place.timeZone
    }

    var clock: TimeZone { clock(in: cityName) }

    var placeNote: String {
        cityName == home?.cityName
            ? "Uses UV for \(cityName), your saved city. Change it if you were somewhere else."
            : "Uses UV and local time for \(cityName)."
    }

    private func moveStart(from oldClock: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = oldClock
        let shown = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: startTime)
        calendar.timeZone = clock
        startTime = calendar.date(from: shown) ?? startTime
    }

    func loadData() {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date())
        let plans = persistence.supplementPlans.sorted { $0.effectiveDate < $1.effectiveDate }
        let skipped = persistence.skippedSupplementDays
        let customDoses = persistence.customSupplementDoses
        // The dose already applied to a day is the one its toggle removes, even if
        // the plan was changed later that day. A newer lab result replaces older entries.
        let recorded = Dictionary(
            persistence.dailyEvents.map { (CivilDay($0.date), $0) },
            uniquingKeysWith: { _, latest in latest })
        let sessions = persistence.sunSessions
            .filter(\.isCompleted)
            .sorted { $0.startTime < $1.startTime }

        days = (0..<Self.daysShown).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let recordedPlan = recorded[CivilDay(date)].map {
                SupplementPlan(dailyDoseIU: $0.activeDoseIU, vitaminDType: $0.activeVitaminDType)
            }
            let plan = (recordedPlan ?? VitaminDModel.findActivePlan(for: date, plans: plans))
                .flatMap { $0.dailyDoseIU > 0 ? $0 : nil }
            return Day(
                date: date,
                usualPlan: plan,
                customDoseIU: customDoses[CivilDay(date)],
                supplementTaken: !skipped.contains(CivilDay(date)),
                sessions: sessions.filter { calendar.isDate($0.startTime, inSameDayAs: date) }
            )
        }
    }

    func setSupplementTaken(_ taken: Bool, on day: Day) {
        editor.setSupplementTaken(taken, on: day.date)
        loadData()
    }

    func beginEditingDose(on day: Day) {
        guard let plan = day.usualPlan else { return }
        newDoseText = String(Int(day.customDoseIU ?? plan.dailyDoseIU))
        editingDoseDay = day
    }

    /// Nil unless the text is a whole number of IU in range.
    var newDose: Int? {
        Int(newDoseText.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { (1...Self.maximumDoseIU).contains($0) ? $0 : nil }
    }

    func saveDose() {
        guard let day = editingDoseDay, let plan = day.usualPlan, let dose = newDose else { return }
        editor.setSupplementDose(Double(dose) == plan.dailyDoseIU ? nil : Double(dose), on: day.date)
        editingDoseDay = nil
        loadData()
    }

    func useUsualDose() {
        guard let day = editingDoseDay else { return }
        editor.setSupplementDose(nil, on: day.date)
        editingDoseDay = nil
        loadData()
    }

    func deleteSessions(at offsets: IndexSet, on day: Day) {
        for index in offsets {
            editor.deleteSession(id: day.sessions[index].id)
        }
        loadData()
    }

    func beginAddingSession() {
        cityName = home?.cityName ?? ""
        startTime = Date().addingTimeInterval(-Double(durationMinutes) * 60)
        errorMessage = nil
        showAddSession = true
    }

    func saveSession() async {
        guard !isSaving, let location = location(named: cityName) else { return }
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
