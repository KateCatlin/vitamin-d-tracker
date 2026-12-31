import SwiftUI
import VitaminDTrackerCore

/// Main dashboard screen showing the user's estimated vitamin D level.
struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @ObservedObject private var claude = ClaudeConnection.shared
    @State private var showingBaseline = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ClaudeProblemCard()
                        .padding(.horizontal, 20)

                    // Main level card
                    VitaminDLevelCard(viewModel: viewModel)

                    HStack(spacing: 12) {
                        Button { showingBaseline = true } label: {
                            InfoCard(
                                title: "Baseline",
                                value: viewModel.baselineLevelText,
                                icon: "leaf.fill",
                                explains: true
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Explains what your baseline means")
                        InfoCard(
                            title: "Supplement",
                            value: viewModel.supplementText,
                            icon: "pills.fill"
                        )
                    }
                    .padding(.horizontal, 20)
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
            .sheet(isPresented: $showingBaseline) {
                BaselineDetails(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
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
        VStack(alignment: .leading, spacing: 0) {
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
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("How your vitamin D level is estimated")
                .disabled(viewModel.currentEstimate == nil)
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(viewModel.estimatedLevelText)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundColor(.textPrimary)
                Text(viewModel.estimatedLevelUnit)
                    .font(.system(size: 18, weight: .medium, design: .rounded))
                    .foregroundColor(.textSecondary)
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.levelColor)
                        .frame(width: 10, height: 10)
                    Text(viewModel.levelInterpretation)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.textPrimary)
                }
            }
            .accessibilityElement(children: .combine)

            LevelTrendChart(trend: viewModel.trend, startsAtBloodTest: viewModel.anchorTestDate != nil)
                .padding(.top, 16)

            Divider()
                .padding(.top, 16)
            NavigationLink {
                HistoryView()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                    Text("Edit Past Days")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.textSecondary)
                }
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundColor(.trendLine)
                .padding(.top, 14)
                .padding(.bottom, 2)
                .contentShape(Rectangle())
            }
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

/// What the baseline is, in the user's own numbers.
private struct BaselineDetails: View {
    @ObservedObject var viewModel: DashboardViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your baseline is about **\(viewModel.baselineLevelText)**. It's where your level would settle after a few months with no supplement and no sun sessions.")
                    Text("It comes from food and everyday daylight\(viewModel.cityPhrase) at this time of year, adjusted for your skin type. It changes with the season and if you change your city.")
                    if let comparison = viewModel.baselineComparison {
                        Text(comparison)
                    }
                    Text("It isn't a goal, and it isn't your current level.")
                }
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Your baseline")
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
    /// Shows an info icon, for a card that opens an explanation.
    var explains = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundColor(.sunOrange)
                    .font(.system(size: 14))
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(.textSecondary)
                if explains {
                    Spacer()
                    Image(systemName: "info.circle")
                        .font(.system(size: 15))
                        .foregroundColor(.textSecondary)
                }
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

#Preview {
    DashboardView()
}
