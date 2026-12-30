import SwiftUI
import VitaminDTrackerCore

/// Main dashboard screen showing the user's estimated vitamin D level.
struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @ObservedObject private var claude = ClaudeConnection.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ClaudeProblemCard()
                        .padding(.horizontal, 20)

                    // Main level card
                    VitaminDLevelCard(viewModel: viewModel)

                    // Baseline and supplement info
                    HStack(spacing: 12) {
                        InfoCard(
                            title: "Baseline",
                            value: viewModel.baselineLevelText,
                            icon: "chart.line.downtrend.xyaxis"
                        )
                        InfoCard(
                            title: "Supplement",
                            value: viewModel.supplementText,
                            icon: "pills.fill"
                        )
                    }
                    .padding(.horizontal, 20)

                    // Recent session card
                    RecentSessionCard(summary: viewModel.lastSessionSummary)
                        .padding(.horizontal, 20)

                    NavigationLink("Edit Past Days") {
                        HistoryView()
                    }
                    .buttonStyle(OutlineButtonStyle())
                }
                .padding(.vertical, 16)
            }
            .animation(.default, value: claude.problems)
            .background(Color.white)
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                viewModel.loadData()
                AnalyticsService.shared.log(.appOpen)
            }
            .onReceive(NotificationCenter.default.publisher(for: .historyDidChange)) { _ in
                viewModel.loadData()
            }
            .refreshable {
                await ClaudeConnection.shared.pickUp()
                viewModel.loadData()
            }
        }
    }
}

// MARK: - Vitamin D Level Card

struct VitaminDLevelCard: View {
    @ObservedObject var viewModel: DashboardViewModel
    @State private var showingDetails = false

    var body: some View {
        VStack(spacing: 16) {
            // Level label
            HStack {
                Text("Estimated Vitamin D")
                    .sectionHeading()
                Spacer()
                Button {
                    showingDetails = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.title3)
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("How your vitamin D level is estimated")
                .disabled(viewModel.currentEstimate == nil)
            }

            // Big number
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(viewModel.estimatedLevelText)
                    .largeNumber()
                    .foregroundColor(viewModel.levelColor)
                Text(viewModel.estimatedLevelUnit)
                    .font(.system(size: 18, weight: .medium, design: .rounded))
                    .foregroundColor(.textSecondary)
            }

            // Interpretation
            Text(viewModel.levelInterpretation)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(viewModel.levelColor)
        }
        .softCard()
        .padding(.horizontal, 20)
        .sheet(isPresented: $showingDetails) {
            if let estimate = viewModel.currentEstimate {
                EstimateDetails(estimate: estimate, testDate: viewModel.anchorTestDate)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

private struct EstimateDetails: View {
    let estimate: VitaminDStateEstimate
    let testDate: Date?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if estimate.source == .labMeasurement {
                        Text("Your blood test result from \(testDate ?? estimate.date, format: .dateTime.month(.wide).day().year()).")
                    } else if let testDate {
                        Text("Based on your blood test from \(testDate, format: .dateTime.month(.wide).day().year()), adjusted for supplements, sun exposure, and changes over time.")
                    } else {
                        Text("Your estimate is based on your location, skin type, season, supplements, and sun exposure. A blood test can improve your estimate.")
                    }

                    Text("Remember, this is an estimate only. Consult a healthcare professional before making medical decisions.")

                    if let url = URL(string: "https://github.com/KateCatlin/vitamin-d-tracker/blob/main/MODELING.md") {
                        Link(destination: url) {
                            HStack(spacing: 4) {
                                Text("How it’s calculated")
                                Image(systemName: "arrow.up.right")
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                .font(.body)
                .padding()
            }
            .navigationTitle("About this estimate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Info Card

struct InfoCard: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundColor(.sunOrange)
                    .font(.system(size: 14))
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(.textSecondary)
            }

            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard()
    }
}

// MARK: - Recent Session Card

struct RecentSessionCard: View {
    let summary: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sun.max.fill")
                    .foregroundColor(.sunYellow)
                    .font(.system(size: 14))
                Text("Recent Sun Session")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(.textSecondary)
            }

            Text(summary)
                .font(.system(size: 14, design: .rounded))
                .foregroundColor(.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard()
    }
}

#Preview {
    DashboardView()
}
