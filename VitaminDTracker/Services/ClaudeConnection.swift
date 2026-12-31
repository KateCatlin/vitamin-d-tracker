import CryptoKit
import Foundation
import VitaminDTrackerCore

#if canImport(Combine)
import Combine
#endif

/// Picks up sun sessions and supplement changes the user told Claude about.
///
/// Claude sends them to the Sunlevel Connect service, which holds each one until
/// this phone confirms it. Nothing goes the other way: the service is never told
/// about estimates, lab results, supplements, saved sessions or the saved city.
@MainActor
final class ClaudeConnection: ObservableObject {

    static let shared = ClaudeConnection()

    /// The feature is hidden when this is nil.
    private static let deployedURL = URL(string: "https://sunlevel-connect.sunlevel-connect.workers.dev")

    static var serviceURL: URL? {
        #if DEBUG
        if let text = ProcessInfo.processInfo.environment["SUNLEVEL_CONNECT_URL"] { return URL(string: text) }
        #endif
        return deployedURL
    }

    /// What the user pastes into Claude to add the connector.
    static var connectorAddress: String { serviceURL?.appendingPathComponent("mcp").absoluteString ?? "" }

    @Published private(set) var isConnected: Bool
    @Published private(set) var isWorking = false
    /// Sessions that couldn't be added, shown on the dashboard until dismissed.
    @Published private(set) var problems: [String] = []
    @Published var errorMessage: String?

    // Sun sessions live in the Keychain, so what describes them does too.
    private enum Keys {
        static let token = "claudeConnection.token"
        /// A token whose account still has to be deleted, after Delete All Data offline.
        static let tokenToDelete = "claudeConnection.tokenToDelete"
        /// Sessions dealt with here but not yet confirmed to the service.
        static let handled = "claudeConnection.handled"
        static let problems = "claudeConnection.problems"
    }

    private let keychain: KeychainStorage
    private let persistence: PersistenceManager
    private let editor: HistoryEditor
    private var isPickingUp = false

    init(keychain: KeychainStorage = .shared, persistence: PersistenceManager = .shared,
         editor: HistoryEditor? = nil) {
        self.keychain = keychain
        self.persistence = persistence
        self.editor = editor ?? .shared
        #if DEBUG
        if let token = ProcessInfo.processInfo.environment["SUNLEVEL_CONNECT_TOKEN"] {
            keychain.save(token, forKey: Keys.token)
        }
        #endif
        isConnected = Self.serviceURL != nil && keychain.contains(key: Keys.token)
        problems = keychain.load(forKey: Keys.problems) ?? []
        labelEarlierSessions()
    }

    /// The first test builds listed sessions on a card instead of labeling them.
    private func labelEarlierSessions() {
        struct Card: Codable { struct Added: Codable { let id: UUID }; let added: [Added] }
        let key = "claudeConnection.notice"
        guard let card: Card = keychain.load(forKey: key) else { return }
        let ids = Set(card.added.map(\.id))
        persistence.sunSessions = persistence.sunSessions.map { session in
            var session = session
            if ids.contains(session.id) { session.addedByClaude = true }
            return session
        }
        keychain.delete(key: key)
    }

    // MARK: - Connecting

    static func makeNonce() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }

    static func hash(_ nonce: String) -> String {
        SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// - Parameter nonce: The original value. Apple was given its hash.
    func connect(identityToken: Data?, authorizationCode: Data?, nonce: String) async {
        guard !isWorking else { return }
        guard let identityToken = identityToken.flatMap({ String(data: $0, encoding: .utf8) }),
              let authorizationCode = authorizationCode.flatMap({ String(data: $0, encoding: .utf8) }) else {
            errorMessage = "Apple sign-in didn't finish. Please try again."
            return
        }
        isWorking = true
        defer { isWorking = false }
        errorMessage = nil
        struct Body: Encodable {
            let identityToken: String
            /// Lets the service revoke Sign in with Apple when the account is deleted.
            let authorizationCode: String
            let nonce: String
        }
        struct Reply: Decodable { let token: String }
        do {
            // An unfinished deletion would otherwise remove the new connection later.
            guard await finishDeletion() else { throw ServiceError.unavailable }
            let data = try await send("POST", "v1/connection", body: Body(
                identityToken: identityToken, authorizationCode: authorizationCode, nonce: nonce))
            keychain.save(try JSONDecoder().decode(Reply.self, from: data).token, forKey: Keys.token)
            isConnected = true
        } catch ServiceError.status(403) {
            errorMessage = "Connect to Claude has no room for more people right now. Please try again another day."
        } catch ServiceError.status(401) {
            errorMessage = "Apple sign-in couldn't be confirmed. Please try again."
        } catch ServiceError.status(429) {
            errorMessage = "That was a lot of tries in a row. Wait a minute, then try again."
        } catch {
            errorMessage = "Sunlevel couldn't reach the Claude connection. Check your internet connection and try again."
        }
    }

    /// Deletes everything the service holds about the user, and Claude's access.
    func disconnect() async {
        guard !isWorking, let token: String = keychain.load(forKey: Keys.token) else { return }
        isWorking = true
        defer { isWorking = false }
        errorMessage = nil
        do {
            try await deleteAccount(token: token)
            forgetLocally()
        } catch {
            errorMessage = "Sunlevel couldn't disconnect. Check your internet connection and try again."
        }
    }

    /// For Delete All Data, which must not wait for the network. If the service
    /// can't be reached now, the deletion is tried again whenever the app opens.
    func deleteAll() {
        if let token: String = keychain.load(forKey: Keys.token) {
            keychain.save(token, forKey: Keys.tokenToDelete)
        }
        forgetLocally()
        Task { await finishDeletion() }
    }

    @discardableResult
    private func finishDeletion() async -> Bool {
        guard let token: String = keychain.load(forKey: Keys.tokenToDelete) else { return true }
        do {
            try await deleteAccount(token: token)
            keychain.delete(key: Keys.tokenToDelete)
            return true
        } catch {
            return false
        }
    }

    private func deleteAccount(token: String) async throws {
        do {
            try await send("DELETE", "v1/connection", token: token)
        } catch ServiceError.status(401) {
            // Already gone.
        }
    }

    private func forgetLocally() {
        for key in [Keys.token, Keys.handled, Keys.problems] { keychain.delete(key: key) }
        isConnected = false
        problems = []
    }

    // MARK: - Picking up sessions

    /// How long to wait before looking again while the app is open. Quick at first, when
    /// someone is likely to be watching for what they just told Claude, then slower.
    static func checkInterval(after checks: Int) -> Duration {
        checks < 36 ? .seconds(5) : .seconds(30)
    }

    /// Called when the app becomes active and while it stays open. Quiet when offline: the sessions
    /// stay with the service for the next try.
    func pickUp() async {
        guard Self.serviceURL != nil, !isPickingUp else { return }
        isPickingUp = true
        defer { isPickingUp = false }
        await finishDeletion()
        guard let token: String = keychain.load(forKey: Keys.token),
              let home = persistence.userProfile.homeLocation else { return }

        struct Reply: Decodable { let sessions: [ReceivedSession]; let supplements: [ReceivedSupplementChange] }
        let inbox: Reply
        do {
            inbox = try JSONDecoder().decode(Reply.self, from: try await send("GET", "v1/inbox", token: token))
        } catch ServiceError.status(401) {
            // Another phone connected, or the account was deleted.
            guard isCurrent(token) else { return }
            forgetLocally()
            report("Claude is no longer connected. You can reconnect in Settings.")
            return
        } catch {
            return
        }

        var confirmed: [UUID] = []
        // In the order they were made, since a later one can correct an earlier one.
        for change in inbox.supplements {
            var handled: Set<UUID> = keychain.load(forKey: Keys.handled) ?? []
            if !handled.contains(change.id) {
                guard apply(change) else { continue }
                handled.insert(change.id)
                keychain.save(handled, forKey: Keys.handled)
            }
            confirmed.append(change.id)
        }
        for session in inbox.sessions {
            // Remembering these keeps a session the user undid from coming back
            // when the confirmation below didn't get through.
            var handled: Set<UUID> = keychain.load(forKey: Keys.handled) ?? []
            if !handled.contains(session.id) {
                guard await save(session, home: home, while: token) else { continue }
                handled.insert(session.id)
                keychain.save(handled, forKey: Keys.handled)
            }
            confirmed.append(session.id)
        }
        guard !confirmed.isEmpty, isCurrent(token) else { return }

        struct Body: Encodable { let ids: [String] }
        let ids = confirmed.map { $0.uuidString.lowercased() }
        if (try? await send("POST", "v1/inbox/received", token: token, body: Body(ids: ids))) != nil,
           isCurrent(token) {
            keychain.delete(key: Keys.handled)
        }
    }

    /// - Returns: False to leave the change with the service for later.
    private func apply(_ change: ReceivedSupplementChange) -> Bool {
        do {
            let day = try change.day()
            switch change.kind {
            case .plan:
                editor.changeSupplementPlan(doseIU: change.doseIU ?? 0, type: change.type ?? .d3, from: day)
            case .day:
                guard let plan = editor.usualPlans(on: [day])[day] else {
                    report("Your supplement for \(change.date) wasn't changed, because you had no regular dose that day.")
                    return true
                }
                let dose = change.doseIU.flatMap {
                    SupplementDayDose(doseIU: $0, vitaminDType: change.type).differing(from: plan)
                }
                editor.setSupplement(taken: change.taken, dose: dose, on: day, byClaude: true)
            }
        } catch ReceivedSupplementChange.Problem.notYet {
            return false
        } catch ReceivedSupplementChange.Problem.tooOld {
            report("Your supplement for \(change.date) wasn't changed. It was more than \(ReceivedSession.daysAllowed) days ago.")
        } catch {
            report("A supplement change from Claude couldn't be read. You can make it in Edit Past Days.")
        }
        return true
    }

    /// - Returns: False to leave the session with the service for later.
    private func save(_ session: ReceivedSession, home: HomeLocation, while token: String) async -> Bool {
        let details = "\(session.minutes) min on \(session.start.replacingOccurrences(of: "T", with: " at "))"
        do {
            let start = try session.startTime()
            let place = try session.location()
            let location = place ?? home
            var style = Date.FormatStyle.dateTime.month().day().hour().minute()
            style.timeZone = place?.timeZone ?? .current
            let label = "\(start.formatted(style)), \(session.minutes) min, \(session.skinPercent)% skin, "
                + (place?.cityName ?? "\(home.cityName) (your saved city)")
            do {
                try await editor.logPastSession(
                    id: session.id, location: location, startTime: start,
                    duration: Double(session.minutes) * 60,
                    skinExposureFraction: Double(session.skinPercent) / 100,
                    cloudCoverFraction: Double(session.cloudPercent) / 100,
                    addedByClaude: true)
            } catch PastSunSession.ValidationError.overlapsExistingSession {
                report("\(label) wasn't added. You already have a session during that time.")
                return true
            }
            // Delete All Data or a disconnect may have happened during the weather lookup.
            guard isCurrent(token) else {
                editor.deleteSession(id: session.id)
                return false
            }
        } catch ReceivedSession.Problem.notFinished {
            return false
        } catch ReceivedSession.Problem.tooOld {
            report("\(details) wasn't added. It was more than \(ReceivedSession.daysAllowed) days ago.")
        } catch {
            report("A session from Claude couldn't be read. You can add it in Edit Past Days.")
        }
        return true
    }

    private func isCurrent(_ token: String) -> Bool {
        keychain.load(forKey: Keys.token) == token
    }

    // MARK: - Problems

    private func report(_ problem: String) {
        problems.append(problem)
        keychain.save(problems, forKey: Keys.problems)
    }

    func dismissProblems() {
        problems = []
        keychain.delete(key: Keys.problems)
    }

    // MARK: - Requests

    private enum ServiceError: Error, Equatable {
        case unavailable
        case status(Int)
    }

    private struct NoBody: Encodable {}

    @discardableResult
    private func send(_ method: String, _ path: String, token: String? = nil,
                      body: (some Encodable)? = NoBody?.none) async throws -> Data {
        guard let url = Self.serviceURL?.appendingPathComponent(path) else { throw ServiceError.unavailable }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .networkConnectionLost {
            // Usually an old connection that died while the app was away. Every
            // request here has the same effect when repeated.
            (data, response) = try await URLSession.shared.data(for: request)
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ServiceError.unavailable }
        guard (200..<300).contains(status) else { throw ServiceError.status(status) }
        return data
    }
}
