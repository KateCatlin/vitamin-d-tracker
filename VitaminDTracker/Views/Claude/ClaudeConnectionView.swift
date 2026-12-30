import AuthenticationServices
import SwiftUI

/// Turns on, explains and turns off adding sun sessions through Claude.
struct ClaudeConnectionView: View {
    @ObservedObject private var connection = ClaudeConnection.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = ""
    @State private var copied = false
    @State private var confirmDisconnect = false

    var body: some View {
        List {
            if connection.isConnected { connectedSections } else { connectSections }

            if let message = connection.errorMessage {
                Section {
                    Text(message).foregroundColor(.warningRed)
                }
            }
        }
        .navigationTitle("Connect to Claude")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(connection.isWorking)
        .overlay { if connection.isWorking { ProgressView() } }
        .onDisappear { connection.errorMessage = nil }
    }

    @ViewBuilder private var connectSections: some View {
        Section {
            Text("Tell Claude something like “I was at the beach from 1 to 1:30 yesterday”, and the session is here the next time you open Sunlevel.")
        }
        Section {
            SignInWithAppleButton(.continue) { request in
                nonce = ClaudeConnection.makeNonce()
                request.nonce = ClaudeConnection.hash(nonce)
            } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    let credential = authorization.credential as? ASAuthorizationAppleIDCredential
                    Task { await connection.connect(identityToken: credential?.identityToken, nonce: nonce) }
                case .failure(let error):
                    if (error as? ASAuthorizationError)?.code != .canceled {
                        connection.errorMessage = "Apple sign-in didn't finish. Please try again."
                    }
                }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 50)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text("Sessions you tell Claude about pass through an online service run by Sunlevel's developer. It holds the start time, length, skin exposed and cloud cover until this phone picks them up, for up to 14 days, along with an ID from Apple. It never gets your name, email, estimate, lab results or supplements.")
        }
    }

    @ViewBuilder private var connectedSections: some View {
        Section {
            Label("Connected", systemImage: "checkmark.circle.fill")
                .foregroundColor(.healthGreen)
        }
        Section {
            Text(ClaudeConnection.connectorAddress)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
            Button(copied ? "Copied" : "Copy Address") {
                UIPasteboard.general.string = ClaudeConnection.connectorAddress
                copied = true
            }
        } header: {
            Text("Set up Claude once")
        } footer: {
            Text("In Claude's connector settings, add a custom connector with this address. Then sign in with the same Apple Account you used here.")
        }
        Section {
            Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                .confirmationDialog("Disconnect Claude?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                    Button("Disconnect", role: .destructive) { Task { await connection.disconnect() } }
                } message: {
                    Text("This deletes your account with the online service, including any sessions still waiting there. Sessions already in Sunlevel stay.")
                }
        }
    }
}

/// Shown on the dashboard after sessions arrive.
struct ClaudeNoticeCard: View {
    @ObservedObject private var connection = ClaudeConnection.shared

    var body: some View {
        if let notice = connection.notice {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(notice.added.isEmpty ? "From Claude" : "Added by Claude").sectionHeading()
                    Spacer()
                    Button { connection.dismissNotice() } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Dismiss")
                }
                ForEach(notice.added) { added in
                    HStack {
                        Text(added.text).bodyText()
                        Spacer()
                        Button("Undo") { connection.undo(added) }
                            .foregroundColor(.sunOrange)
                            .accessibilityLabel("Undo \(added.text)")
                    }
                }
                ForEach(Array(notice.problems.enumerated()), id: \.offset) { Text($0.element).bodyText() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .softCard()
        }
    }
}
