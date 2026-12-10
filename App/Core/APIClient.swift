import Foundation
import LocalAuthentication
import UIKit

/// User-facing errors. Raw server text, stack traces and URLs are never shown.
enum APIError: Error, Equatable {
    case notConfigured
    case insecureURL
    case offTailnet
    case unreachable
    case timedOut
    case badCredentials
    case signedOut
    case forbidden
    case notFound
    case server(Int)
    case badResponse
    case cancelled
    case passkeyUnavailable
    case passkeyRejected

    var message: String {
        switch self {
        case .notConfigured: return "Add the server address in Settings."
        case .insecureURL: return "Plain http is only allowed for tailnet addresses. Use https or a .ts.net name."
        case .offTailnet: return "NODA isn't connected to your tailnet yet. Connect to Tailscale, then try again."
        case .unreachable: return "Can't reach the server. Check that it's running and on your tailnet."
        case .timedOut: return "The server took too long to answer."
        case .badCredentials: return "That username or password didn't work."
        case .signedOut: return "Your session ended. Sign in again."
        case .forbidden: return "This account isn't allowed to do that."
        case .notFound: return "That item no longer exists."
        case .server: return "The server hit a problem. Try again in a moment."
        case .badResponse: return "The server sent something unexpected."
        case .cancelled: return "Cancelled."
        case .passkeyUnavailable: return "This iPhone needs a passcode set before it can hold a passkey."
        case .passkeyRejected: return "The server didn't accept this iPhone's passkey. Sign in with your password to set it up again."
        }
    }
}

/// Keeps iOS from suspending the app in the middle of a request (a call comes in, you switch apps,
/// the screen locks). The work gets the usual ~30 s of background time to finish.
@MainActor
final class BackgroundGuard {
    nonisolated init() {}
    private var id: UIBackgroundTaskIdentifier = .invalid
    func begin(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }

    static func run<T>(_ name: String, _ work: () async throws -> T) async rethrows -> T {
        let guardTask = BackgroundGuard()
        guardTask.begin(name)
        defer { guardTask.end() }
        return try await work()
    }
}

/// One client per server (Home hub or cloud Vault). Talks to the Vault backend's JWT API.
actor APIClient {
    let target: Target
    private var base: URL?
    private var accessToken: String?
    private var refreshTask: Task<Void, Error>?
    private let session: URLSession
    private(set) var lastRoundTripMs: Int?

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; return d
    }()

    init(target: Target) {
        self.target = target
        let config = URLSessionConfiguration.ephemeral        // no on-disk cache or cookies
        config.timeoutIntervalForRequest = 180     // each request sets its own, shorter limit (see raw)
        config.timeoutIntervalForResource = 240
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["Accept": "application/json", "User-Agent": "OMBRemote/1.0"]
        session = URLSession(configuration: config)
    }

    private var account: String { "refresh.\(target.rawValue)" }

    var hasSession: Bool { Keychain.read(account: account) != nil }

    /// Validates and stores the base URL. http is accepted only for tailnet hosts.
    static func normalize(_ raw: String) throws -> URL {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { throw APIError.notConfigured }
        if !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), let host = url.host,
              scheme == "https" || scheme == "http" else { throw APIError.notConfigured }
        if scheme == "http" && !Tailnet.isTailnetHost(host) { throw APIError.insecureURL }
        return url
    }

    func configure(_ url: URL?) {
        if url != base { accessToken = nil }
        base = url
    }

    // MARK: auth

    func signIn(username: String, password: String) async throws {
        let pair: TokenPair = try await send("auth/login", method: "POST",
                                             body: ["identity": username, "password": password],
                                             bearer: nil, isLogin: true)
        Keychain.save(pair.refreshToken, account: account)
        accessToken = pair.accessToken
    }

    // MARK: passkeys (see Passkey.swift and backend/passkeys)

    private struct Challenge: Decodable { let challengeId: String; let challenge: String }

    private var signingHost: String { (base?.host ?? "").lowercased() }

    /// Registers this iPhone's Secure Enclave key. Needs a signed-in session; `context` is an evaluated Face ID check.
    func registerPasskey(name: String, context: LAContext) async throws -> String {
        let ch: Challenge = try await post("auth/passkeys/register/begin")
        let (credentialID, publicKey): (String, Data)
        do { (credentialID, publicKey) = try Passkey.create(target) } catch { throw APIError.passkeyUnavailable }
        let msg = Passkey.message(purpose: "register", host: signingHost, challenge: ch.challenge)
        let sig: Data
        do { sig = try Passkey.sign(target, msg, context: context) } catch { Passkey.remove(target); throw APIError.passkeyUnavailable }
        do {
            let _: Empty = try await post("auth/passkeys/register/finish", [
                "challenge_id": ch.challengeId, "credential_id": credentialID,
                "public_key": Passkey.b64url(publicKey), "signature": Passkey.b64url(sig), "name": name,
            ])
        } catch {
            Passkey.remove(target)
            throw error
        }
        return credentialID
    }

    /// Passwordless sign-in: the server's one-time challenge, signed after Face ID.
    func signInWithPasskey(_ info: Passkey.Info, context: LAContext) async throws {
        let ch: Challenge = try await send("auth/passkeys/login/begin", method: "POST",
                                           body: ["identity": info.username], bearer: nil, isLogin: true)
        let msg = Passkey.message(purpose: "login", host: signingHost, challenge: ch.challenge)
        let sig: Data
        do { sig = try Passkey.sign(target, msg, context: context) } catch { throw APIError.passkeyUnavailable }
        do {
            let pair: TokenPair = try await send("auth/passkeys/login/finish", method: "POST", body: [
                "challenge_id": ch.challengeId, "credential_id": info.credentialID, "signature": Passkey.b64url(sig),
            ], bearer: nil, isLogin: true)
            Keychain.save(pair.refreshToken, account: account)
            accessToken = pair.accessToken
        } catch APIError.badCredentials {
            throw APIError.passkeyRejected
        }
    }

    func signOut() async {
        if let refresh = Keychain.read(account: account) {
            // Revoke the server-side session; ignore failures (we're forgetting it either way).
            let _: Empty? = try? await send("auth/logout", method: "POST", body: nil, bearer: refresh)
        }
        Keychain.delete(account: account)
        accessToken = nil
    }

    /// The backend rotates refresh tokens, so two refreshes racing would sign the user out.
    /// All callers share one in-flight refresh, and the new token is saved before anything else.
    private func refresh() async throws {
        if let running = refreshTask { return try await running.value }
        let task = Task { () throws -> Void in
            guard let token = Keychain.read(account: account) else { throw APIError.signedOut }
            // If iOS suspends us between the server rotating the token and us saving it, the session is lost.
            let bg = BackgroundGuard()
            await bg.begin("omb.refresh")
            defer { Task { await bg.end() } }
            do {
                let pair: TokenPair = try await send("auth/refresh", method: "POST", body: nil, bearer: token)
                Keychain.save(pair.refreshToken, account: account)
                accessToken = pair.accessToken
            } catch APIError.badCredentials {
                Keychain.delete(account: account)
                throw APIError.signedOut
            }
        }
        refreshTask = task
        defer { refreshTask = nil }
        try await task.value
    }

    // MARK: requests

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await authed(path, method: "GET", body: nil)
    }

    func post<T: Decodable>(_ path: String, _ body: [String: Any]? = nil, timeout: TimeInterval = 10) async throws -> T {
        try await authed(path, method: "POST", body: body, timeout: timeout)
    }

    /// A file or picture, as it is.
    func data(_ path: String) async throws -> Data {
        if accessToken == nil { try await refresh() }
        do {
            return try await raw(path, method: "GET", body: nil, bearer: accessToken, isLogin: false, timeout: 60)
        } catch APIError.badCredentials {
            try await refresh()
            return try await raw(path, method: "GET", body: nil, bearer: accessToken, isLogin: false, timeout: 60)
        }
    }

    func put<T: Decodable>(_ path: String, _ body: [String: Any]) async throws -> T {
        try await authed(path, method: "PUT", body: body)
    }

    func patch<T: Decodable>(_ path: String, _ body: [String: Any]) async throws -> T {
        try await authed(path, method: "PATCH", body: body)
    }

    func delete(_ path: String) async throws {
        let _: Empty = try await authed(path, method: "DELETE", body: nil)
    }

    private func authed<T: Decodable>(_ path: String, method: String, body: [String: Any]?, timeout: TimeInterval = 10) async throws -> T {
        if accessToken == nil { try await refresh() }
        do {
            return try await send(path, method: method, body: body, bearer: accessToken, timeout: timeout)
        } catch APIError.badCredentials {
            // Access token expired (30 min on the backend). Refresh once and retry.
            try await refresh()
            return try await send(path, method: method, body: body, bearer: accessToken, timeout: timeout)
        }
    }

    private func send<T: Decodable>(_ path: String, method: String, body: [String: Any]?,
                                    bearer: String?, isLogin: Bool = false, timeout: TimeInterval = 10) async throws -> T {
        let data = try await raw(path, method: method, body: body, bearer: bearer, isLogin: isLogin, timeout: timeout)
        if T.self == Empty.self { return Empty() as! T }
        do {
            return try Self.decoder.decode(Envelope<T>.self, from: data).data
        } catch {
            throw APIError.badResponse
        }
    }

    private func raw(_ path: String, method: String, body: [String: Any]?, bearer: String?, isLogin: Bool,
                     timeout: TimeInterval) async throws -> Data {
        guard let base else { throw APIError.notConfigured }
        // Tailnet servers go through the built-in Tailscale node; anything else is plain https.
        let viaTailnet = Tailnet.isTailnetHost(base.host ?? "")
        let session: URLSession
        if viaTailnet { session = try await TailnetNode.shared.readySession() } else { session = self.session }
        // "bookings?from=…": the query goes in URLComponents, not the path (which would escape the "?").
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        var url = base.appendingPathComponent("api/v1/" + parts[0])
        if parts.count == 2, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comps.query = parts[1]
            url = comps.url ?? url
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let started = Date()
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let err as URLError {
            switch err.code {
            case .timedOut: throw APIError.timedOut
            case .cancelled: throw APIError.cancelled
            default:
                if viaTailnet { await TailnetNode.shared.reviveIfNeeded() }
                throw APIError.unreachable
            }
        } catch is CancellationError {
            throw APIError.cancelled
        }
        lastRoundTripMs = Int(Date().timeIntervalSince(started) * 1000)

        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: break
        case 401, 422: throw isLogin || bearer != nil ? APIError.badCredentials : APIError.signedOut
        case 403: throw APIError.forbidden
        case 404: throw isLogin ? APIError.unreachable : APIError.notFound
        default: throw APIError.server(code)
        }
        return data
    }
}
