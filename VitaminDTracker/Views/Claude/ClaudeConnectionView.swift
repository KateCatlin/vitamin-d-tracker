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
            Text("Tell Claude something like “I was at the beach from 1 to 1:30 yesterday”, or “I forgot my vitamin D last night”, and Sunlevel updates within seconds, or the next time you open it.")
        }
        Section {
            SignInWithAppleButton(.continue) { request in
                nonce = ClaudeConnection.makeNonce()
                request.nonce = ClaudeConnection.hash(nonce)
            } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    let credential = authorization.credential as? ASAuthorizationAppleIDCredential
                    Task {
                        await connection.connect(identityToken: credential?.identityToken,
                                                 authorizationCode: credential?.authorizationCode, nonce: nonce)
                    }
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
            Text("What you tell Claude to send passes through an online service run by Sunlevel's developer. For time in the sun, that's the start, length, skin exposed, cloud cover and any city you name. For your supplement, it's the day or your regular dose. The service holds it until this phone picks it up, for up to 14 days, along with an ID from Apple. It never gets your name, email, estimate or lab results, and can't see what's already in Sunlevel.")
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
            Text("After that it works in Claude on your phone too. Start a new chat and say where you were, when, for how long and what you wore. If you don't name a city, Sunlevel uses your saved one. You can also say which days you missed your vitamin D, or that your dose changed.")
        }
        Section {
            Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                .confirmationDialog("Disconnect Claude?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                    Button("Disconnect", role: .destructive) { Task { await connection.disconnect() } }
                } message: {
                    Text("This deletes your account with the online service and its Sign in with Apple, including any sessions still waiting there. Sessions already in Sunlevel stay.")
                }
        }
    }
}

private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
    Label { Text(text) } icon: {
        Image(systemName: "\(number).circle.fill").foregroundColor(.sunOrange)
    }
}

/// Shown on the dashboard only when something Claude sent couldn't be added.
struct ClaudeProblemCard: View {
    @ObservedObject private var connection = ClaudeConnection.shared

    var body: some View {
        if !connection.problems.isEmpty {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(connection.problems.enumerated()), id: \.offset) { Text($0.element).bodyText() }
                }
                Spacer()
                Button { connection.dismissProblems() } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Dismiss")
            }
            .softCard()
        }
    }
}
