import Foundation
import Network
import TailscaleKit

/// Where the built-in Tailscale connection is.
enum TailnetState: Equatable {
    case off                    // not connected on this iPhone yet
    case starting
    case needsLogin(URL?)       // waiting for you to sign in to Tailscale (URL arrives a moment later)
    case needsApproval          // your tailnet requires an admin to approve new devices
    case running
    case failed
}

/// Tailscale built into the app (TailscaleKit, userspace). Only NODA's own requests go through it:
/// it isn't a VPN, needs no Tailscale app, and doesn't touch the rest of the iPhone.
/// No auth key is built in. You sign in to Tailscale once and the node's identity is kept in
/// Application Support, out of iCloud and backups, readable only after the first unlock.
/// This is the only file that imports TailscaleKit (its type names overlap with the app's).
actor TailnetNode {
    static let shared = TailnetNode()

    static let hostName = "omb-remote"

    /// Sends the Go backend's logs nowhere.
    private struct Silent: LogSink {
        var logFileHandle: Int32? = -1
        func log(_ message: String) {}
    }

    struct Status {
        var backend: String     // NoState | NeedsLogin | NeedsMachineAuth | Stopped | Starting | Running
        var authURL: URL?
        var ip: String?
    }

    private var node: TailscaleNode?
    private var session: URLSession?
    private var loopbackIP: String?
    private var loopbackPort: Int?

    static var stateDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("tailscale", isDirectory: true)
    }

    var isStarted: Bool { node != nil }

    func start() throws {
        guard node == nil else { return }
        setenv("TS_NO_LOGS_NO_SUPPORT", "true", 1)          // no log upload to Tailscale
        var dir = Self.stateDir
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)

        let config = TailscaleKit.Configuration(hostName: Self.hostName, path: dir.path, authKey: nil,
                                                controlURL: kDefaultControlURL, ephemeral: false)
        let n = try TailscaleNode(config: config, logger: Silent())
        node = n
        // up() returns once the node is signed in; status() reports progress meanwhile.
        Task.detached { try? await n.up() }
    }

    func status() async -> Status? {
        guard let node, let data = try? await node.statusJSON(),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let auth = (obj["AuthURL"] as? String).flatMap(URL.init(string:)).flatMap(Self.trustedLoginURL)
        let ips = obj["TailscaleIPs"] as? [String] ?? []
        return Status(backend: obj["BackendState"] as? String ?? "", authURL: auth,
                      ip: ips.first(where: { $0.contains(".") }))
    }

    /// Only Tailscale's own https login pages are opened.
    private static func trustedLoginURL(_ url: URL) -> URL? {
        guard url.scheme == "https", let host = url.host?.lowercased(),
              host == "tailscale.com" || host.hasSuffix(".tailscale.com") else { return nil }
        return url
    }

    /// A session that sends requests through the node's local SOCKS5 proxy. Waits a few seconds
    /// for the node to come up after launch; throws offTailnet if it isn't connected.
    func readySession() async throws -> URLSession {
        guard node != nil else { throw APIError.offTailnet }
        for _ in 0..<20 {
            guard let s = await status() else { break }
            if s.backend == "Running" { return try await urlSession() }
            if !["", "NoState", "Starting"].contains(s.backend) { break }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        throw APIError.offTailnet
    }

    private func urlSession() async throws -> URLSession {
        if let session { return session }
        guard let node else { throw APIError.offTailnet }
        let config = URLSessionConfiguration.ephemeral        // no on-disk cache or cookies
        config.timeoutIntervalForRequest = 180     // APIClient sets a shorter limit on each request
        config.timeoutIntervalForResource = 240
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["Accept": "application/json", "User-Agent": "OMBRemote/1.0"]
        let lb = try await config.proxyVia(node)
        loopbackIP = lb.ip
        loopbackPort = lb.port
        let s = URLSession(configuration: config)
        session = s
        return s
    }

    /// iOS can take back the node's local proxy listener while the app is suspended.
    /// If it's gone, restart the node; the saved identity means no new sign-in.
    func reviveIfNeeded() async {
        guard node != nil, let ip = loopbackIP, let port = loopbackPort else { return }
        if await Self.canConnect(ip, port) { return }
        await stop()
        try? start()
    }

    private func stop() async {
        if let node { try? await node.close() }
        node = nil
        session = nil
        loopbackIP = nil
        loopbackPort = nil
    }

    /// Signs this iPhone out of the tailnet and deletes its Tailscale identity.
    func forget() async {
        await stop()
        try? FileManager.default.removeItem(at: Self.stateDir)
    }

    private static func canConnect(_ ip: String, _ port: Int) async -> Bool {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return false }
        return await withCheckedContinuation { cont in
            let q = DispatchQueue(label: "omb.tailnet.probe")
            let conn = NWConnection(host: NWEndpoint.Host(ip), port: p, using: .tcp)
            var done = false
            let finish: (Bool) -> Void = { ok in
                guard !done else { return }
                done = true
                conn.cancel()
                cont.resume(returning: ok)
            }
            conn.stateUpdateHandler = { st in
                switch st {
                case .ready: finish(true)
                case .failed, .waiting, .cancelled: finish(false)
                default: break
                }
            }
            conn.start(queue: q)
            q.asyncAfter(deadline: .now() + 1.5) { finish(false) }
        }
    }
}

/// UI-facing state of the built-in Tailscale connection.
@MainActor
final class Tailnet: ObservableObject {
    @Published private(set) var state: TailnetState = .off
    @Published private(set) var address: String?

    private var watcher: Task<Void, Never>?

    private static let enabledKey = "tailnet.enabled"
    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }
    var connected: Bool { state == .running }

    init() {
        if enabled { connect() }
    }

    /// Starts the node. The first time, Tailscale then asks you to sign in (state .needsLogin).
    func connect() {
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        if state == .off || state == .failed { state = .starting }
        Task {
            do { try await TailnetNode.shared.start() } catch { state = .failed; return }
            watch()
        }
    }

    /// Checks every second while connecting or signing in, every 15 s once up. Foreground only.
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.update()
                let seconds: UInt64 = self.state == .running ? 15 : 1
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            }
        }
    }

    private func update() async {
        guard enabled, let s = await TailnetNode.shared.status() else { return }
        address = s.ip
        let next: TailnetState
        switch s.backend {
        case "Running": next = .running
        case "NeedsLogin": next = .needsLogin(s.authURL)
        case "NeedsMachineAuth": next = .needsApproval
        case "Stopped": next = .failed
        default: next = .starting
        }
        if next != state { state = next }
    }

    func recheck() { Task { await update() } }

    func resume() {
        guard enabled else { return }
        Task {
            await TailnetNode.shared.reviveIfNeeded()
            watch()
        }
    }

    func pause() {
        watcher?.cancel()
        watcher = nil
    }

    /// Disconnects and deletes this iPhone's Tailscale identity. Connecting again needs a new sign-in.
    func forget() async {
        pause()
        await TailnetNode.shared.forget()
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        state = .off
        address = nil
    }

    /// True for hosts that only resolve/route inside the tailnet.
    nonisolated static func isTailnetHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h.hasSuffix(".ts.net") { return true }
        let parts = h.split(separator: ".").compactMap { UInt32($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 < 256 }) else { return false }
        let v = (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
        return v & 0xFFC0_0000 == 0x6440_0000
    }
}
