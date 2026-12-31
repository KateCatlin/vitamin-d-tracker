import Foundation
import VitaminDTrackerCore
import SwiftUI

#if canImport(Combine)
import Combine
#endif

/// View model for the main dashboard screen.
@MainActor
class DashboardViewModel: ObservableObject {

    @Published var currentEstimate: VitaminDStateEstimate?
    @Published var anchorTestDate: Date?
    @Published var baselineLevel: Double = 0
    @Published var currentSupplement: SupplementPlan?
    @Published var trend = LevelTrend(estimate: nil, events: [])
    @Published var isLoading = true

    private let persistence = PersistenceManager.shared

    // MARK: - Load Data

    func loadData() {
        HistoryEditor.shared.catchUpIfNeeded()

        currentEstimate = persistence.currentEstimate
        // Each entry reanchors the model, even when an older test is entered later.
        anchorTestDate = currentEstimate?.source == .geographicEstimate ? nil : persistence.testResults.last?.testDate
        currentSupplement = persistence.currentSupplementPlan
        trend = LevelTrend(estimate: currentEstimate, events: persistence.dailyEvents)

        // Live baseline: re-evaluate for the current city, today's season,
        // and the user's skin type. This is the level the model would
        // converge to with no supplement and no tracked sun, so it changes
        // through the year and if the user moves cities or updates their
        // skin type. The persisted value is kept as a fallback only for
        // profiles that somehow lack a home location.
        if let location = persistence.userProfile.homeLocation {
            baselineLevel = BaselineEstimator.estimateBaseline(
                location: location,
                date: Date(),
                skinType: persistence.userProfile.skinType
            )
        } else if let stored = persistence.baselineLevel {
            baselineLevel = stored
        }

        isLoading = false
    }

    // MARK: - Formatted Values

    var estimatedLevelText: String {
        guard let estimate = currentEstimate else { return "--" }
        return String(format: "%.0f", estimate.estimatedLevel)
    }

    var estimatedLevelUnit: String { "ng/mL" }

    var levelInterpretation: String {
        currentEstimate?.levelInterpretation ?? "Unknown"
    }

    var baselineLevelText: String {
        String(format: "%.0f ng/mL", baselineLevel)
    }

    var supplementText: String {
        guard let plan = currentSupplement else { return "None" }
        if plan.dailyDoseIU == 0 { return "None" }
        return "\(Int(plan.dailyDoseIU)) IU \(plan.vitaminDType.rawValue)/day"
    }

    /// " in Seattle", or nothing before a city is chosen.
    var cityPhrase: String {
        persistence.userProfile.homeLocation.map { " in \($0.cityName)" } ?? ""
    }

    /// How the level compares, or nil when the two are about the same.
    var baselineComparison: String? {
        guard let level = currentEstimate?.displayedLevel, level != baselineLevel.rounded() else { return nil }
        return level > baselineLevel
            ? "You're at \(estimatedLevelText) now. Without vitamin D from supplements or sun sessions, you'd slowly drift down toward it."
            : "You're at \(estimatedLevelText) now, so you'd slowly drift up toward it, even without supplements or sun sessions."
    }

    /// Color hint for the level indicator.
    var levelColor: Color {
        guard let estimate = currentEstimate else { return .gray }
        switch estimate.levelColorHint {
        case "red": return .warningRed
        case "orange": return .sunOrange
        case "yellow": return .sunYellow
        case "green": return .healthGreen
        case "blue": return .skyBlue
        default: return .purple
        }
    }
}
