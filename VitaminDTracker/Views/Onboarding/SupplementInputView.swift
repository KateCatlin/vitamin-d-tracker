import SwiftUI
import VitaminDTrackerCore

/// Supplement input step in onboarding.
struct SupplementInputView: View {
    @ObservedObject var viewModel: OnboardingViewModel

    var body: some View {
        VStack(spacing: 24) {
            Text("Daily Supplement")
                .friendlyTitle()
                .padding(.top, 24)

            Text("Do you take a daily vitamin D supplement?\nEnter your dose in IU (International Units).")
                .bodyText()
                .multilineTextAlignment(.center)

            VStack(spacing: 16) {
                // Dose input
                HStack {
                    TextField("0", text: $viewModel.dailyDoseText)
                        .keyboardType(.numberPad)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .background(Color.skyBlueLight)
                        .cornerRadius(12)
                        .frame(maxWidth: 160)

                    Text("IU / day")
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .foregroundColor(.textSecondary)
                }

                // Common doses
                Text("Common doses")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(.textSecondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 6)], spacing: 8) {
                    ForEach([0, 400, 1000, 2000, 5000], id: \.self) { dose in
                        Button(dose == 0 ? "None" : "\(dose)") {
                            viewModel.dailyDoseText = dose == 0 ? "" : "\(dose)"
                        }
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            viewModel.dailyDoseText == (dose == 0 ? "" : "\(dose)")
                                ? Color.sunYellow.opacity(0.3)
                                : Color.cardBackground
                        )
                        .cornerRadius(8)
                    }
                }

                // D2 vs D3 selector
                VStack(spacing: 8) {
                    Text("Type")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(.textSecondary)

                    Picker("Vitamin D Type", selection: $viewModel.vitaminDType) {
                        ForEach(VitaminDType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 200)

                    Text(viewModel.vitaminDType == .d3
                         ? "D3 is more effective at raising blood levels"
                         : "D2 is about 50% as effective as D3")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundColor(.textSecondary)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 32)

            Spacer()
        }
    }
}

/// Follow-up shown only when onboarding includes a nonzero supplement dose.
struct SupplementStartInputView: View {
    @ObservedObject var viewModel: OnboardingViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("When Did You Start?")
                    .friendlyTitle()
                    .padding(.top, 24)

                Text("When did you start taking your current daily dose? An approximate date is fine.")
                    .bodyText()
                    .multilineTextAlignment(.center)

                VStack(spacing: 12) {
                    startOption("Today", timing: .today)
                    startOption("Choose a date", timing: .chooseDate)

                    if viewModel.supplementStartTiming == .chooseDate {
                        DatePicker(
                            "Approximate start date",
                            selection: $viewModel.supplementStartDate,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .datePickerStyle(.compact)
                        .font(.body)
                        .padding()
                        .background(Color.skyBlueLight, in: RoundedRectangle(cornerRadius: 12))
                    }

                    startOption("More than a year ago", timing: .moreThanOneYear)

                    if viewModel.supplementStartTiming == .moreThanOneYear {
                        Text("We'll include this dose for the past year. Choose a date to include an earlier start.")
                            .font(.footnote)
                            .foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    private func startOption(
        _ title: LocalizedStringKey,
        timing: OnboardingViewModel.SupplementStartTiming
    ) -> some View {
        let isSelected = viewModel.supplementStartTiming == timing

        return Button {
            viewModel.supplementStartTiming = timing
        } label: {
            HStack(spacing: 12) {
                Text(title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
            }
            .font(.body)
            .foregroundStyle(Color.textPrimary)
            .padding()
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                isSelected ? Color.sunYellow.opacity(0.3) : Color.cardBackground,
                in: RoundedRectangle(cornerRadius: 12)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    SupplementInputView(viewModel: OnboardingViewModel())
}

#Preview("Supplement start date") {
    SupplementStartInputView(viewModel: OnboardingViewModel())
}
