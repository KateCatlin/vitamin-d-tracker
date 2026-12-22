import Foundation
import VitaminDTrackerCore
import SwiftUI

#if canImport(Combine)
import Combine
#endif

/// View model for the onboarding flow.
@MainActor
class OnboardingViewModel: ObservableObject {

    // MARK: - Onboarding State

    enum OnboardingStep: Int, CaseIterable {
        case welcome = 0
        case citySelection = 1
        case testResult = 2
        case supplement = 3
        case supplementStart = 4
        case disclaimer = 5
    }

    @Published var currentStep: OnboardingStep = .welcome
    @Published var isComplete = false

    // MARK: - City Selection

    @Published var selectedCity: HomeLocation?
    @Published var citySearchText = ""

    var filteredCities: [HomeLocation] {
        if citySearchText.isEmpty {
            return CityDatabase.cities
        }
        return CityDatabase.cities.filter {
            $0.cityName.localizedCaseInsensitiveContains(citySearchText) ||
            $0.country.localizedCaseInsensitiveContains(citySearchText)
        }
    }

    // MARK: - Test Result

    @Published var hasTestResult = false
    @Published var testValue = ""
    @Published var testUnit: VitaminDUnit = .ngPerML
    @Published var testDate = Date()

    // MARK: - Supplement

    @Published var dailyDoseText = ""
    @Published var vitaminDType: VitaminDType = .d3

    enum SupplementStartTiming {
        case today
        case chooseDate
        case moreThanOneYear
    }

    @Published var supplementStartTiming: SupplementStartTiming?
    @Published var supplementStartDate = Date()

    private var supplementDose: Double? {
        let text = dailyDoseText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? 0 : Double(text)
    }

    var takesSupplement: Bool {
        guard let dose = supplementDose, dose.isFinite else { return false }
        return dose > 0
    }

    var onboardingSteps: [OnboardingStep] {
        OnboardingStep.allCases.filter { $0 != .supplementStart || takesSupplement }
    }

    var currentStepIndex: Int {
        onboardingSteps.firstIndex(of: currentStep) ?? 0
    }

    // MARK: - Navigation

    func nextStep() {
        guard canProceed else { return }
        let steps = onboardingSteps
        guard let index = steps.firstIndex(of: currentStep) else { return }
        guard index + 1 < steps.count else {
            completeOnboarding()
            return
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            currentStep = steps[index + 1]
        }
    }

    func previousStep() {
        let steps = onboardingSteps
        guard let index = steps.firstIndex(of: currentStep), index > 0 else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            currentStep = steps[index - 1]
        }
    }

    var canProceed: Bool {
        switch currentStep {
        case .welcome: return true
        case .citySelection: return selectedCity != nil
        case .testResult: return !hasTestResult || (!testValue.isEmpty && Double(testValue) != nil)
        case .supplement:
            guard let dose = supplementDose else { return false }
            return dose.isFinite && dose >= 0
        case .supplementStart:
            return makeSupplementPlan() != nil
        case .disclaimer: return true
        }
    }

    /// Build the plan before replaying a historical lab so supplementation is
    /// included from the reported start, rather than only from onboarding.
    func makeSupplementPlan(asOf date: Date = Date()) -> SupplementPlan? {
        guard let dose = supplementDose, dose.isFinite, dose >= 0 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: date)
        let effectiveDate: Date

        if dose == 0 {
            effectiveDate = today
        } else {
            switch supplementStartTiming {
            case .today:
                effectiveDate = today
            case .chooseDate:
                let startDay = calendar.startOfDay(for: supplementStartDate)
                guard startDay <= today else { return nil }
                effectiveDate = startDay
            case .moreThanOneYear:
                // Only the past year is known from this answer. Do not invent
                // an earlier start; an explicit date can cover older lab results.
                guard let oneYearAgo = calendar.date(byAdding: .year, value: -1, to: today) else { return nil }
                effectiveDate = oneYearAgo
            case nil:
                return nil
            }
        }

        return SupplementPlan(
            dailyDoseIU: dose,
            vitaminDType: vitaminDType,
            effectiveDate: effectiveDate
        )
    }

    // MARK: - Complete Onboarding

    func completeOnboarding() {
        guard let city = selectedCity, let plan = makeSupplementPlan() else { return }

        let persistence = PersistenceManager.shared
        let analytics = AnalyticsService.shared

        // Save user profile
        var profile = persistence.userProfile
        profile.homeLocation = city
        profile.hasCompletedOnboarding = true
        profile.disclaimerAccepted = true
        profile.disclaimerAcceptedDate = Date()
        profile.addRecentLocation(city)
        persistence.userProfile = profile

        // Lock in the baseline level at onboarding time
        let baseline = BaselineEstimator.estimateBaseline(
            location: city,
            skinType: profile.skinType
        )
        persistence.baselineLevel = baseline

        // Save the reported supplement history before replaying the lab result.
        persistence.addSupplementPlan(plan)

        // Handle test result or create baseline estimate
        if hasTestResult, let value = Double(testValue) {
            let testResult = VitaminDTestResult(
                value: value,
                unit: testUnit,
                testDate: testDate
            )
            persistence.addTestResult(testResult)

            let (estimate, events) = DailyUpdateService.applyLabResult(
                testResult: testResult,
                currentDate: Date(),
                supplementPlans: persistence.supplementPlans,
                sunSessions: persistence.sunSessions,
                homeLocation: city,
                skinType: profile.skinType
            )
            persistence.currentEstimate = estimate
            if !events.isEmpty {
                persistence.addDailyEvents(events)
            }

            analytics.log(.labResultEntered)
        } else {
            let estimate = DailyUpdateService.createBaselineEstimate(
                location: city,
                date: Date(),
                skinType: profile.skinType
            )
            persistence.currentEstimate = estimate
        }

        persistence.lastDailyUpdateDate = Date()
        analytics.log(.onboardingCompleted)

        withAnimation(.easeInOut(duration: 0.3)) {
            isComplete = true
        }
    }
}
