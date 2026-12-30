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
                Text("Supplements count as taken unless you turn a day off. Tap a dose to change it for that day only. Changes to days before your latest blood test may not affect your estimate.")
            }

            ForEach(viewModel.days) { day in
                Section {
                    if let dose = day.doseText {
                        HStack {
                            Button {
                                viewModel.beginEditingDose(on: day)
                            } label: {
                                Label {
                                    Text("\(day.supplementTaken ? "Took" : "Missed") \(dose)")
                                        .foregroundColor(.textPrimary)
                                    if let note = day.supplementNote {
                                        Text(note)
                                            .font(.caption)
                                            .foregroundColor(.textSecondary)
                                    }
                                } icon: {
                                    Image(systemName: "pills.fill")
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            // Keeps the button and the switch separately tappable in a row.
                            .buttonStyle(.borderless)
                            .accessibilityHint("Changes the dose for this day only")

                            Toggle("Supplement taken", isOn: Binding(
                                get: { day.supplementTaken },
                                set: { viewModel.setSupplementTaken($0, on: day) }
                            ))
                            .labelsHidden()
                            .tint(.sunOrange)
                        }
                    }

                    ForEach(day.sessions) { session in
                        HStack {
                            Label {
                                let minutes = Int(session.durationMinutes.rounded())
                                if session.location.timeZoneIdentifier == nil {
                                    Text("\(session.startTime, style: .time), \(minutes) min")
                                } else {
                                    Text("\(session.startTime.formatted(Date.FormatStyle(time: .shortened, timeZone: session.location.timeZone))), \(minutes) min")
                                }
                                if let note = placeNote(session) {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundColor(.textSecondary)
                                }
                            } icon: {
                                Image(systemName: "sun.max.fill")
                            }
                            Spacer()
                            Text(UnitConversion.formattedIUGain(session.estimatedEquivalentIU))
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
        .onReceive(NotificationCenter.default.publisher(for: .historyDidChange)) { _ in
            viewModel.loadData()
        }
        .sheet(isPresented: $viewModel.showAddSession) {
            AddPastSessionView(viewModel: viewModel)
        }
        .sheet(item: $viewModel.editingDoseDay) { day in
            EditDoseView(viewModel: viewModel, day: day)
        }
    }
}

/// The city when it isn't the saved one, and where the session came from.
private func placeNote(_ session: SunExposureSession) -> String? {
    if session.addedByClaude == true { return "\(session.location.cityName) - added by Claude" }
    return session.location.timeZoneIdentifier == nil ? nil : session.location.cityName
}

private struct EditDoseView: View {
    @ObservedObject var viewModel: HistoryViewModel
    let day: HistoryViewModel.Day
    @Environment(\.dismiss) private var dismiss
    @FocusState private var doseFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Total taken")
                        TextField("IU", text: $viewModel.newDoseText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .focused($doseFocused)
                            .accessibilityLabel("Total taken, in IU")
                        Text("IU")
                            .foregroundColor(.textSecondary)
                    }
                    Picker("Type", selection: $viewModel.newDoseType) {
                        Text("D3").tag(VitaminDType.d3)
                        Text("D2").tag(VitaminDType.d2)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(day.date, format: .dateTime.weekday(.wide).month().day())
                } footer: {
                    if let plan = day.usualPlan {
                        Text("Enter everything you took that day, including your usual \(Int(plan.dailyDoseIU)) IU \(plan.vitaminDType.rawValue). Other days don't change.")
                    }
                }

                if !viewModel.newDoseText.isEmpty && viewModel.newDose == nil {
                    Text("Enter a whole number from 1 to \(HistoryViewModel.maximumDoseIU). If you took none, turn the day off instead.")
                        .foregroundColor(.warningRed)
                }

                if day.customDose != nil {
                    Button("Use Usual Dose") { viewModel.useUsualDose() }
                }
            }
            .navigationTitle("Edit Dose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { viewModel.saveDose() }
                        .disabled(viewModel.newDose == nil)
                }
            }
            .onAppear { doseFocused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct AddPastSessionView: View {
    @ObservedObject var viewModel: HistoryViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("City", selection: $viewModel.cityName) {
                        ForEach(viewModel.cityChoices, id: \.cityName) { Text($0.displayName).tag($0.cityName) }
                    }
                    .pickerStyle(.navigationLink)
                    DatePicker("Started", selection: $viewModel.startTime, in: ...Date())
                        .environment(\.timeZone, viewModel.clock)
                    Stepper("\(viewModel.durationMinutes) minutes",
                            value: $viewModel.durationMinutes, in: 5...480, step: 5)
                } footer: {
                    Text(viewModel.placeNote)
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
