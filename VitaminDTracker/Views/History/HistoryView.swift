import SwiftUI
import VitaminDTrackerCore

/// The last two weeks: which supplements were taken, and time outside.
struct HistoryView: View {
    @StateObject private var viewModel = HistoryViewModel()

    var body: some View {
        List {
            Section {
                Button {
                    viewModel.beginAddingSession()
                } label: {
                    Label("Add Time Outside", systemImage: "plus.circle.fill")
                }
                .disabled(!viewModel.canAddSession)
            } footer: {
                Text("Supplements count as taken unless you turn a day off. Changes to days before your latest blood test may not affect your estimate.")
            }

            ForEach(viewModel.days) { day in
                Section {
                    if let dose = day.doseText {
                        Toggle(isOn: Binding(
                            get: { day.supplementTaken },
                            set: { viewModel.setSupplementTaken($0, on: day) }
                        )) {
                            Label("Took \(dose)", systemImage: "pills.fill")
                        }
                        .tint(.sunOrange)
                    }

                    ForEach(day.sessions) { session in
                        HStack {
                            Label {
                                Text("\(session.startTime, style: .time), \(Int(session.durationMinutes.rounded())) min")
                            } icon: {
                                Image(systemName: "sun.max.fill")
                            }
                            Spacer()
                            Text(String(format: "+%.0f IU", session.estimatedEquivalentIU))
                                .foregroundColor(.textSecondary)
                        }
                    }
                    .onDelete { viewModel.deleteSessions(at: $0, on: day) }

                    if day.doseText == nil && day.sessions.isEmpty {
                        Text("Nothing logged")
                            .foregroundColor(.textSecondary)
                    }
                } header: {
                    Text(day.date, format: .dateTime.weekday(.wide).month().day())
                }
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.loadData() }
        .sheet(isPresented: $viewModel.showAddSession) {
            AddPastSessionView(viewModel: viewModel)
        }
    }
}

private struct AddPastSessionView: View {
    @ObservedObject var viewModel: HistoryViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Started", selection: $viewModel.startTime, in: ...Date())
                    Stepper("\(viewModel.durationMinutes) minutes",
                            value: $viewModel.durationMinutes, in: 5...480, step: 5)
                } footer: {
                    Text("Uses UV for \(viewModel.cityName).")
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("Skin exposed: \(Int((viewModel.skinExposureFraction * 100).rounded()))%")
                        Slider(value: $viewModel.skinExposureFraction, in: 0.05...1.0, step: 0.05)
                            .tint(.sunOrange)
                            .accessibilityLabel("Skin exposed")
                    }
                    VStack(alignment: .leading) {
                        Text("Cloud cover: \(Int((viewModel.cloudCoverFraction * 100).rounded()))%")
                        Slider(value: $viewModel.cloudCoverFraction, in: 0.0...1.0, step: 0.1)
                            .tint(.skyBlue)
                            .accessibilityLabel("Cloud cover")
                    }
                } footer: {
                    Text("Cloud cover is only used if Apple Weather has no UV reading for that time.")
                }

                if let message = viewModel.errorMessage {
                    Text(message)
                        .foregroundColor(.warningRed)
                }
            }
            .navigationTitle("Add Time Outside")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await viewModel.saveSession() }
                    }
                    .disabled(viewModel.isSaving)
                }
            }
            .interactiveDismissDisabled(viewModel.isSaving)
        }
    }
}
