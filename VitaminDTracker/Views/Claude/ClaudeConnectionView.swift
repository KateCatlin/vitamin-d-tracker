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
            Text("Sessions you tell Claude about pass through an online service run by Sunlevel's developer. It holds the start time, length, skin exposed, cloud cover and any city you name until this phone picks them up, for up to 14 days, along with an ID from Apple. It never gets your name, email, estimate, lab results or supplements.")
        }
    }

    @ViewBuilder private var connectedSections: some View {
        Section {
            Label("Connected", systemImage: "checkmark.circle.fill")
                .foregroundColor(.healthGreen)
        }
        Section {
            step(1, "Copy this address. It isn't a web page: you'll paste it into Claude.")
            Text(ClaudeConnection.connectorAddress)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
            Button(copied ? "Copied" : "Copy Address for Claude") {
                UIPasteboard.general.string = ClaudeConnection.connectorAddress
                copied = true
            }
            step(2, "On a computer, open **claude.ai/customize/connectors**. In Claude, that's **Customize → Connectors**, not Settings.")
            step(3, "Choose **Add**, then **Add custom connector**.")
            step(4, "Paste the address and choose **Continue**. Name it Sunlevel, leave the sign-in choices as they are, then choose **Add**.")
            step(5, "Choose **Connect** and sign in with the same Apple Account you used here.")
        } header: {
            Text("Finish in Claude, once")
        } footer: {
            Text("After that it works in Claude on your phone too. Start a new chat and say where you were, when, for how long and what you wore. If you don't name a city, Sunlevel uses your saved one.")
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

private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
    Label { Text(text) } icon: {
        Image(systemName: "\(number).circle.fill").foregroundColor(.sunOrange)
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
