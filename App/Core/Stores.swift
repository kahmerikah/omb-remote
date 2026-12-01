import Foundation
import SwiftUI

/// Snapshots on disk: encrypted while the phone is locked, never backed up to iCloud.
enum SnapshotFile {
    private static func url(_ name: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var d = dir
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? d.setResourceValues(values)
        return dir.appendingPathComponent(name + ".json")
    }

    static func load<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let u = url(name), let data = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let u = url(name), let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: u, options: [.atomic, .completeFileProtection])
    }

    static func remove(_ name: String) {
        guard let u = url(name) else { return }
        try? FileManager.default.removeItem(at: u)
    }
}

enum LinkPhase: Equatable {
    case idle, loading, ok, failed(APIError)
}

/// Connection state for one server: address, sign-in, last result, round-trip time.
@MainActor
final class Link: ObservableObject {
    let target: Target
    let client: APIClient
    @Published var address: String { didSet { UserDefaults.standard.set(address, forKey: "address.\(target.rawValue)") } }
    @Published var signedIn = false
    @Published var phase: LinkPhase = .idle
    @Published var updatedAt: Date?
    @Published var roundTripMs: Int?

    init(target: Target) {
        self.target = target
        client = APIClient(target: target)
        address = UserDefaults.standard.string(forKey: "address.\(target.rawValue)") ?? target.defaultAddress
        signedIn = Keychain.read(account: "refresh.\(target.rawValue)") != nil
        Task { await self.applyAddress() }
    }

    var isConfigured: Bool { (try? APIClient.normalize(address)) != nil }
    var host: String { (try? APIClient.normalize(address))?.host ?? "not set" }
    var isLoading: Bool { phase == .loading }
    var error: APIError? { if case .failed(let e) = phase { return e } else { return nil } }

    func applyAddress() async {
        await client.configure(try? APIClient.normalize(address))
    }

    func begin() { phase = .loading }

    func succeed() async {
        phase = .ok
        updatedAt = Date()
        roundTripMs = await client.lastRoundTripMs
    }

    func fail(_ error: Error) {
        let e = (error as? APIError) ?? .unreachable
        if e == .cancelled { phase = .idle; return }
        if e == .signedOut { signedIn = false }
        phase = .failed(e)
    }
}

// MARK: - Home

@MainActor
final class HomeStore: ObservableObject {
    let link: Link
    @Published var devices: [Device] = []
    @Published var shopping: [ShoppingItem] = []
    @Published var events: [HomeEvent] = []
    @Published var pending: Set<String> = []          // ids with a command in flight
    @Published var scanning = false

    private let file = "home"

    init(link: Link) {
        self.link = link
        if let snap = SnapshotFile.load(file, as: HomeSnapshot.self) {
            devices = snap.devices; shopping = snap.shopping; events = snap.events
            link.updatedAt = snap.updatedAt
        }
    }

    var lights: [Device] { devices.filter { $0.isLight } }
    var screens: [Device] { devices.filter { $0.isScreen } }
    var others: [Device] { devices.filter { !$0.isLight && !$0.isScreen } }
    var onlineCount: Int { devices.filter(\.online).count }
    var lightsOn: Int { lights.filter(\.isOn).count }

    func refresh() async {
        guard link.isConfigured, link.signedIn, !link.isLoading else { return }
        link.begin()
        do {
            let c = link.client
            async let o: HomeOverview = c.get("smarthome/overview")
            async let s: ShoppingEnvelope = c.get("smarthome/shopping")
            async let e: EventsEnvelope = c.get("smarthome/events")
            let (ov, sh, ev) = try await (o, s, e)
            devices = ov.devices
            shopping = sh.items
            events = ev.events
            await link.succeed()
            persist()
        } catch {
            link.fail(error)
        }
    }

    func scan() async -> Bool {
        scanning = true
        defer { scanning = false }
        do {
            let r: DiscoverResult = try await BackgroundGuard.run("omb.scan") { try await link.client.post("smarthome/discover") }
            devices = r.devices
            persist()
            return true
        } catch {
            link.fail(error)
            return false
        }
    }

    /// Power uses explicit on/off, never "toggle", so a retry after an interruption can't flip it back.
    func setPower(_ device: Device, on: Bool) async -> Bool {
        let action: String
        var params: [String: Any] = [:]
        switch device.service {
        case "lifx", "roku": action = "power"; params = ["on": on]
        default: action = on ? "power_on" : "power_off"
        }
        let before = device
        update(device.id) { $0.state.power = on }
        let ok = await command(device, action, params)
        if !ok { update(device.id) { $0 = before } }
        return ok
    }

    func press(_ device: Device, _ action: String) async -> Bool {
        await command(device, action, [:])
    }

    private func command(_ device: Device, _ action: String, _ params: [String: Any]) async -> Bool {
        pending.insert(device.id)
        defer { pending.remove(device.id) }
        do {
            let r: CommandResult = try await BackgroundGuard.run("omb.command") {
                try await link.client.post("smarthome/devices/\(device.id)/command", ["action": action, "params": params])
            }
            if let d = r.device { update(device.id) { $0 = d } }
            persist()
            return r.ok
        } catch {
            link.fail(error)
            return false
        }
    }

    // Shopping list: optimistic, rolled back on failure.

    func addItem(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            let item: ShoppingItem = try await BackgroundGuard.run("omb.shopping") {
                try await link.client.post("smarthome/shopping", ["name": trimmed])
            }
            shopping.insert(item, at: 0)
            persist()
            return true
        } catch {
            link.fail(error)
            return false
        }
    }

    func setDone(_ item: ShoppingItem, _ done: Bool) async -> Bool {
        guard let i = shopping.firstIndex(where: { $0.id == item.id }) else { return false }
        shopping[i].done = done
        do {
            let _: ShoppingItem = try await BackgroundGuard.run("omb.shopping") {
                try await link.client.patch("smarthome/shopping/\(item.id)", ["done": done])
            }
            persist()
            return true
        } catch {
            if let j = shopping.firstIndex(where: { $0.id == item.id }) { shopping[j].done = !done }
            link.fail(error)
            return false
        }
    }

    func remove(_ item: ShoppingItem) async -> Bool {
        guard let i = shopping.firstIndex(of: item) else { return false }
        shopping.remove(at: i)
        do {
            try await BackgroundGuard.run("omb.shopping") { try await link.client.delete("smarthome/shopping/\(item.id)") }
            persist()
            return true
        } catch {
            shopping.insert(item, at: min(i, shopping.count))
            link.fail(error)
            return false
        }
    }

    private func update(_ id: String, _ change: (inout Device) -> Void) {
        guard let i = devices.firstIndex(where: { $0.id == id }) else { return }
        change(&devices[i])
    }

    func persist() {
        SnapshotFile.save(HomeSnapshot(devices: devices, shopping: shopping, events: events, updatedAt: link.updatedAt), file)
    }

    func clear() {
        devices = []; shopping = []; events = []; link.updatedAt = nil
        SnapshotFile.remove(file)
    }
}

// MARK: - Vault

@MainActor
final class VaultStore: ObservableObject {
    let link: Link
    let homeLink: Link          // the Home hub is what pushes to the Vault, so sync status comes from it
    @Published var metrics = VaultMetrics()
    @Published var activity: [ActivityItem] = []
    @Published var notices: [VaultNotice] = []
    @Published var unread = 0
    @Published var sync: SyncStatus?
    @Published var syncing = false

    private let file = "vault"

    init(link: Link, homeLink: Link) {
        self.link = link
        self.homeLink = homeLink
        if let snap = SnapshotFile.load(file, as: VaultSnapshot.self) {
            metrics = snap.metrics; activity = snap.activity; notices = snap.notices
            unread = snap.unread; sync = snap.sync; link.updatedAt = snap.updatedAt
        }
    }

    func refresh() async {
        guard link.isConfigured, link.signedIn, !link.isLoading else { return }
        link.begin()
        do {
            let c = link.client
            async let d: DashboardOverview = c.get("dashboard/overview")
            async let n: NoticesEnvelope = c.get("notifications")
            let (dash, notes) = try await (d, n)
            metrics = dash.metrics
            activity = dash.activity
            notices = notes.items
            unread = notes.unreadCount
            await link.succeed()
        } catch {
            link.fail(error)
        }
        if homeLink.signedIn {
            sync = try? await homeLink.client.get("sync/status") as SyncStatus
        }
        persist()
    }

    func runSync() async -> Bool {
        guard homeLink.signedIn else { return false }
        syncing = true
        defer { syncing = false }
        do {
            let _: Empty = try await BackgroundGuard.run("omb.sync") { try await homeLink.client.post("sync/run") }
            sync = try? await homeLink.client.get("sync/status") as SyncStatus
            persist()
            return true
        } catch {
            homeLink.fail(error)
            return false
        }
    }

    func markRead(_ notice: VaultNotice) async {
        guard !notice.isRead, let i = notices.firstIndex(of: notice) else { return }
        notices[i].isRead = true
        unread = max(0, unread - 1)
        do {
            let _: Empty = try await link.client.post("notifications/\(notice.id)/read")
            persist()
        } catch {
            if let j = notices.firstIndex(where: { $0.id == notice.id }) { notices[j].isRead = false }
            unread += 1
            link.fail(error)
        }
    }

    func persist() {
        SnapshotFile.save(VaultSnapshot(metrics: metrics, activity: activity, notices: notices, unread: unread,
                                        sync: sync, updatedAt: link.updatedAt), file)
    }

    func clear() {
        metrics = VaultMetrics(); activity = []; notices = []; unread = 0; sync = nil; link.updatedAt = nil
        SnapshotFile.remove(file)
    }
}
