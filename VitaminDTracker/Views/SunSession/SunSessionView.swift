import SwiftUI
import VitaminDTrackerCore

/// Sun exposure tracking session view.
struct SunSessionView: View {
    @StateObject private var viewModel = SunSessionViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if viewModel.isSessionActive {
                        ActiveSessionContent(viewModel: viewModel)
                    } else if let session = viewModel.currentSession, session.isCompleted {
                        SessionCompleteContent(viewModel: viewModel)
                    } else if viewModel.isUVSufficientForSession {
                        StartSessionContent(viewModel: viewModel)
                    } else {
                        LowUVContent(viewModel: viewModel)
                    }
                }
                .padding(.vertical, 16)
            }
            .background(Color.white)
            .navigationTitle("Sun Session")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                viewModel.refreshUVEstimate()
                // Pick up any session that was running when the app was
                // killed/suspended. No-op if nothing to restore.
                viewModel.restoreActiveSessionIfNeeded()
            }
            .onChange(of: scenePhase) { _, newPhase in
                // Snap the timer display to the correct value the
                // instant we return to foreground, rather than waiting
                // up to 1s for the next timer fire.
                if newPhase == .active && viewModel.isSessionActive {
                    viewModel.syncFromClock()
                }
            }
            .alert("☀️ Sun Exposure Warning", isPresented: $viewModel.showOverexposureAlert) {
                Button("Stop Session") {
                    viewModel.stopSession()
                }
                Button("Continue", role: .cancel) { }
            } message: {
                Text("You've reached the estimated time to sunburn for your skin type at this UV level. Consider stopping or covering up.")
            }
        }
    }
}

// MARK: - Low UV Content

struct LowUVContent: View {
    @ObservedObject var viewModel: SunSessionViewModel

    var body: some View {
        VStack(spacing: 24) {
            // Moon illustration
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 60))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.skyBlue, Color.skyBlue.opacity(0.6)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .padding(.top, 20)

            Text("Low UV Right Now")
                .friendlyTitle()

            Text("The UV index is currently too low\nfor your skin to produce vitamin D.")
                .bodyText()
                .multilineTextAlignment(.center)

            // Current UV info card
            VStack(spacing: 12) {
                HStack {
                    Text("Current UV Index")
                        .sectionHeading()
                    Spacer()
                    Text(viewModel.currentUVIndexFormatted)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(.skyBlue)
                }

                UVSourceLabel(source: viewModel.uvIndexSource)

                Divider()

                HStack {
                    Text("Minimum for Vitamin D")
                        .font(.system(size: 14, design: .rounded))
                        .foregroundColor(.textSecondary)
                    Spacer()
                    Text("3.0")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.textSecondary)
                }
            }
            .softCard()
            .padding(.horizontal, 20)

            // Suggestion card
            HStack(spacing: 10) {
                Image(systemName: "sun.max.fill")
                    .foregroundColor(.sunYellow)
                    .font(.system(size: 16))
                Text("Try again when the sun is higher —\ntypically between 10 AM and 2 PM.")
                    .font(.system(size: 14, design: .rounded))
                    .foregroundColor(.textSecondary)
            }
            .padding(14)
            .background(Color.sunYellowLight.opacity(0.4))
            .cornerRadius(12)
            .padding(.horizontal, 20)

            Spacer(minLength: 20)
        }
    }
}

// MARK: - Start Session Content

struct StartSessionContent: View {
    @ObservedObject var viewModel: SunSessionViewModel

    var body: some View {
        VStack(spacing: 24) {
            // Sun illustration
            Image(systemName: "sun.max.fill")
                .font(.system(size: 60))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.sunYellow, .sunOrange],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .padding(.top, 20)

            Text("Start a Sun Session")
                .friendlyTitle()

            Text("Track your outdoor sun exposure\nto estimate vitamin D production.")
                .bodyText()
                .multilineTextAlignment(.center)

            VStack(spacing: 6) {
                Text("Current UV Index: \(viewModel.currentUVIndexFormatted)")
                    .font(.headline)
                    .foregroundStyle(Color.textPrimary)
                UVSourceLabel(source: viewModel.uvIndexSource)
            }

            // Parameters
            VStack(spacing: 16) {
                // Skin exposure
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Skin Exposure")
                            .sectionHeading()
                        Spacer()
                        Text(viewModel.skinExposureLabel)
                            .font(.system(size: 13, design: .rounded))
                            .foregroundColor(.textSecondary)
                    }
                    Slider(value: $viewModel.skinExposureFraction, in: 0.05...1.0, step: 0.05)
                        .tint(.sunOrange)
                    Text("\(Int(viewModel.skinExposureFraction * 100))% of body surface")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundColor(.textSecondary)
                }

                if viewModel.uvIndexSource == .clearSkyModel {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Cloud Cover")
                                .sectionHeading()
                            Spacer()
                            Text(viewModel.cloudCoverLabel)
                                .font(.system(size: 13, design: .rounded))
                                .foregroundColor(.textSecondary)
                        }
                        Slider(value: $viewModel.cloudCoverFraction, in: 0.0...1.0, step: 0.1)
                            .tint(.skyBlue)
                        Text("\(Int(viewModel.cloudCoverFraction * 100))% cloud cover")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundColor(.textSecondary)
                    }
                }

                // Skin type info
                if let skinType = viewModel.userSkinType {
                    Divider()
                    HStack {
                        Text("Skin Type")
                            .sectionHeading()
                        Spacer()
                        Text(skinType.displayName)
                            .font(.system(size: 13, design: .rounded))
                            .foregroundColor(.textSecondary)
                    }
                }
            }
            .softCard()
            .padding(.horizontal, 20)

            // Start button
            Button("Start Session") {
                viewModel.startSession()
            }
            .buttonStyle(SunButtonStyle())

            Spacer(minLength: 20)
        }
    }
}

// MARK: - Active Session Content

struct ActiveSessionContent: View {
    @ObservedObject var viewModel: SunSessionViewModel

    var body: some View {
        VStack(spacing: 24) {
            // Timer
            ZStack {
                ProgressRing(
                    progress: viewModel.exposurePercentage,
                    lineWidth: 12,
                    size: 180
                )

                VStack(spacing: 4) {
                    Text(viewModel.elapsedTimeFormatted)
                        .font(.system(size: 36, weight: .bold, design: .monospaced))
                        .foregroundColor(.textPrimary)
                    Text("elapsed")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundColor(.textSecondary)
                }
            }
            .padding(.top, 20)

            // Vitamin D gain
            VStack(spacing: 4) {
                Text(viewModel.gainIUFormatted)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundColor(.healthGreen)
                Text("Estimated Vitamin D Produced")
                    .font(.system(size: 14, design: .rounded))
                    .foregroundColor(.textSecondary)
            }

            // Session info cards
            HStack(spacing: 12) {
                SessionInfoPill(
                    title: "UV Index",
                    value: String(format: "%.1f", viewModel.estimatedUVIndex),
                    color: viewModel.uvRiskLevel.shouldWarn ? .warningRed : .sunOrange
                )
                SessionInfoPill(
                    title: "UV Risk",
                    value: viewModel.uvRiskLevel.rawValue,
                    color: viewModel.uvRiskLevel.shouldWarn ? .warningRed : .healthGreen
                )
                SessionInfoPill(
                    title: "Time to Burn",
                    value: viewModel.maxSafeTimeFormatted,
                    color: .skyBlue
                )
            }
            .padding(.horizontal, 20)

            UVSourceLabel(source: viewModel.uvIndexSource)

            // Overexposure warning
            if viewModel.isOverexposed {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.warningRed)
                    Text("Estimated sunburn time reached!")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.warningRed)
                }
                .padding(12)
                .background(Color.warningRed.opacity(0.1))
                .cornerRadius(10)
                .padding(.horizontal, 20)
            }

            // Adjustable parameters during session
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Skin Exposure: \(Int(viewModel.skinExposureFraction * 100))%")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(.textSecondary)
                    Slider(value: $viewModel.skinExposureFraction, in: 0.05...1.0, step: 0.05)
                        .tint(.sunOrange)
                        .onChange(of: viewModel.skinExposureFraction) { _, _ in
                            viewModel.persistInProgressParameters()
                        }
                }
                if viewModel.uvIndexSource == .clearSkyModel {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cloud Cover: \(Int(viewModel.cloudCoverFraction * 100))%")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundColor(.textSecondary)
                        Slider(value: $viewModel.cloudCoverFraction, in: 0.0...1.0, step: 0.1)
                            .tint(.skyBlue)
                            .onChange(of: viewModel.cloudCoverFraction) { _, _ in
                                viewModel.persistInProgressParameters()
                            }
                    }
                }
            }
            .softCard()
            .padding(.horizontal, 20)

            // Stop button
            Button("Stop Session") {
                viewModel.stopSession()
            }
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundColor(.white)
            .padding(.horizontal, 32)
            .padding(.vertical, 14)
            .background(Color.warningRed)
            .cornerRadius(14)

            Spacer(minLength: 20)
        }
    }
}

// MARK: - Session Complete Content

struct SessionCompleteContent: View {
    @ObservedObject var viewModel: SunSessionViewModel

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.healthGreen)
                .padding(.top, 20)

            Text("Session Complete!")
                .friendlyTitle()

            if let session = viewModel.currentSession {
                VStack(spacing: 16) {
                    SessionResultRow(label: "Duration", value: durationText(session.durationMinutes))
                    SessionResultRow(
                        label: "Vitamin D Produced",
                        value: String(format: "+%.0f IU", session.estimatedEquivalentIU)
                    )
                    // Total change this session adds; for v2 sessions it reaches
                    // the blood gradually over the following days.
                    SessionResultRow(
                        label: "Blood Level Change",
                        value: UnitConversion.formattedLevelChange(session.estimatedSerumInput)
                    )
                    SessionResultRow(
                        label: "Starting UV Index",
                        value: String(format: "%.1f", session.estimatedUVIndex)
                    )
                    // The summary stores the starting UV even if later samples changed source.
                    if let first = session.calculation?.samples.first {
                        UVSourceLabel(source: first.source == .weatherAdjusted ? .weatherKit : .clearSkyModel)
                    } else {
                        Text("UV source unavailable")
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    SessionResultRow(
                        label: "Skin Exposed",
                        value: "\(Int(session.skinExposureFraction * 100))%"
                    )
                }
                .softCard()
                .padding(.horizontal, 20)
            }

            if viewModel.currentSession?.calculation != nil {
                Text("Your blood level rises gradually over the next few weeks, not all at once.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundColor(.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Button("New Session") {
                viewModel.currentSession = nil
                viewModel.isSessionActive = false
                viewModel.elapsedSeconds = 0
                viewModel.estimatedGain = 0
                viewModel.refreshUVEstimate()
            }
            .buttonStyle(SunButtonStyle())

            Spacer(minLength: 20)
        }
    }
}

// MARK: - Helper Views

/// "Under 1 minute", "1 minute", "12 minutes".
private func durationText(_ minutes: Double) -> String {
    let whole = Int(minutes)
    switch whole {
    case ..<1: return "Under 1 minute"
    case 1: return "1 minute"
    default: return "\(whole) minutes"
    }
}

struct SessionInfoPill: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 11, design: .rounded))
                .foregroundColor(.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.cardBackground)
        .cornerRadius(10)
    }
}

struct SessionResultRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 15, design: .rounded))
                .foregroundColor(.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(.textPrimary)
        }
    }
}

#Preview {
    SunSessionView()
}

// MARK: - UV attribution

private struct UVSourceLabel: View {
    let source: UVIndexSource

    var body: some View {
        VStack(spacing: 4) {
            switch source {
            case .weatherKit:
                // Bundle WeatherKit’s light-background mark for cached and saved readings.
                Image("AppleWeather")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 16)
                    .accessibilityLabel("Apple Weather")
                Text("Weather-adjusted UV")
                if let url = URL(string: "https://weatherkit.apple.com/legal-attribution.html") {
                    Link(destination: url) {
                        Text("Weather data sources")
                            .underline()
                    }
                    .foregroundStyle(Color(red: 0.04, green: 0.31, blue: 0.57))
                }
            case .clearSkyModel:
                Text("Estimated UV — offline clear-sky calculation")
            }
        }
        .font(.caption)
        .foregroundStyle(Color.textSecondary)
        .multilineTextAlignment(.center)
    }
}
