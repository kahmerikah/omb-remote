import Foundation
import SwiftUI
import TrustKit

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
        address = UserDefaults.standard.string(forKey: "address.\(target.rawValue)") ?? ""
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
    /// The hub's sentence for the last thermostat command it refused.
    @Published var climateError: String?
    @Published var shopping: [ShoppingItem] = []
    @Published var events: [HomeEvent] = []
    @Published var pending: Set<String> = []          // ids with a command in flight
    @Published var scanning = false

    private let file = "home"
    private let actions: ActionCenter

    init(link: Link, actions: ActionCenter) {
        self.link = link
        self.actions = actions
        if let snap = SnapshotFile.load(file, as: HomeSnapshot.self) {
            devices = snap.devices; shopping = snap.shopping; events = snap.events
            link.updatedAt = snap.updatedAt
        }
        // Everything below runs through ActionCenter, by name, so proposals and undo survive a relaunch.
        actions.register("home.power") { [weak self] p in await self?.doPower(p) ?? .failed }
        actions.register("home.key") { [weak self] p in await self?.doKey(p) ?? .failed }
        actions.register("home.climate") { [weak self] p in await self?.doClimate(p) ?? .failed }
        actions.register("home.list.add") { [weak self] p in await self?.doAdd(p) ?? .failed }
        actions.register("home.list.done") { [weak self] p in await self?.doDone(p) ?? .failed }
        actions.register("home.list.remove") { [weak self] p in await self?.doRemove(p) ?? .failed }
    }

    var lights: [Device] { devices.filter { $0.isLight } }
    var screens: [Device] { devices.filter { $0.isScreen } }
    var climates: [Device] { devices.filter { $0.isClimate } }
    var others: [Device] { devices.filter { !$0.isLight && !$0.isScreen && !$0.isClimate } }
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
            Notifier.shared.record("home.refresh", "Home hub", staleAfter: 6 * 3600, ok: true)
        } catch {
            link.fail(error)
            Notifier.shared.record("home.refresh", "Home hub", staleAfter: 6 * 3600, ok: false,
                                   note: (error as? APIError)?.message)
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
        await actions.submit(ActionRequest(
            kind: .deviceControl, action: "home.power", params: ["device": device.id, "on": on ? "1" : "0"],
            summary: "Turn \(device.name) \(on ? "on" : "off")", dataUsed: [SourceRef(kind: "device", id: device.id, label: device.name)]
        )).ok
    }

    /// Thermostat: set point ("target", in the units shown), mode ("mode"), or a live re-read ("refresh").
    func climate(_ device: Device, _ what: String, _ value: String) async -> (ok: Bool, error: String?) {
        let summary: String
        switch what {
        case "target": summary = "Set \(device.name) to \(value)°"
        case "mode": summary = "Set \(device.name) to \(value)"
        default: summary = "Refresh \(device.name)"
        }
        climateError = nil
        let ok = await actions.submit(ActionRequest(
            kind: .deviceControl, action: "home.climate", params: ["device": device.id, "what": what, "value": value],
            summary: summary, dataUsed: [SourceRef(kind: "device", id: device.id, label: device.name)]
        )).ok
        return (ok, climateError)
    }

    /// Remote keys aren't logged when you press them yourself.
    func press(_ device: Device, _ action: String) async -> Bool {
        await actions.submit(ActionRequest(
            kind: .deviceControl, action: "home.key", params: ["device": device.id, "key": action],
            summary: "Press \(action.replacingOccurrences(of: "_", with: " ")) on \(device.name)", quiet: true
        )).ok
    }

    private func doPower(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["device"], let device = devices.first(where: { $0.id == id }) else { return .failed }
        let on = p["on"] == "1"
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
        let undo = before.state.power.map { was in
            UndoRecipe(action: "home.power", params: ["device": id, "on": was ? "1" : "0"],
                       label: "Turn \(device.name) \(was ? "on" : "off")")
        }
        return .init(ok: ok, undo: undo)
    }

    private func doClimate(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["device"], let what = p["what"], let device = devices.first(where: { $0.id == id }) else { return .failed }
        let value = p["value"] ?? ""
        if what == "refresh" {
            pending.insert(id); defer { pending.remove(id) }
            guard let d: Device = try? await link.client.post("smarthome/devices/\(id)/refresh", nil, timeout: 20) else { return .failed }
            update(id) { $0 = d }; persist()
            return .init(ok: true)
        }
        let before = device
        var params: [String: Any] = [:]
        var undo: UndoRecipe?
        if what == "target", let v = Double(value) {
            let fahrenheit = (device.state.units ?? "F").uppercased() != "C"
            params = fahrenheit ? ["fahrenheit": v] : ["celsius": v]
            update(id) { d in
                var t = d.state.target ?? DeviceState.Temp()
                if fahrenheit { t.f = v; t.c = (v - 32) * 5 / 9 } else { t.c = v; t.f = v * 9 / 5 + 32 }
                d.state.target = t
            }
            if let old = fahrenheit ? before.state.target?.f : before.state.target?.c {
                undo = UndoRecipe(action: "home.climate", params: ["device": id, "what": "target", "value": String(old)],
                                  label: "Set \(device.name) back to \(Int(old.rounded()))°")
            }
        } else if what == "mode" {
            params = ["mode": value]
            update(id) { $0.state.mode = value; $0.state.power = value != "off" }
            if let old = before.state.mode {
                undo = UndoRecipe(action: "home.climate", params: ["device": id, "what": "mode", "value": old],
                                  label: "Set \(device.name) back to \(old)")
            }
        } else { return .failed }
        let r = await commandResult(device, what, params)
        if !r.ok { update(id) { $0 = before }; climateError = r.error }
        return .init(ok: r.ok, undo: r.ok ? undo : nil)
    }

    /// Like `command`, but keeps the hub's plain-sentence error ("this thermostat has no auto mode").
    private func commandResult(_ device: Device, _ action: String, _ params: [String: Any]) async -> (ok: Bool, error: String?) {
        pending.insert(device.id)
        defer { pending.remove(device.id) }
        do {
            let r: CommandResult = try await BackgroundGuard.run("omb.command") {
                try await link.client.post("smarthome/devices/\(device.id)/command", ["action": action, "params": params])
            }
            if let d = r.device { update(device.id) { $0 = d } }
            persist()
            return (r.ok, r.ok ? nil : r.error)
        } catch {
            link.fail(error)
            return (false, nil)
        }
    }

    private func doKey(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["device"], let key = p["key"], let device = devices.first(where: { $0.id == id }) else { return .failed }
        return .init(ok: await command(device, key, [:]))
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

    /// A device's name lives on the hub, so every screen sees it. An empty name goes back to the one the hub found.
    func rename(_ device: Device, to name: String) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != device.name else { return true }
        do {
            let renamed: Device = try await link.client.patch("smarthome/devices/\(device.id)", ["name": name])
            update(device.id) { $0.name = renamed.name }
            persist()
            return true
        } catch {
            link.fail(error)
            return false
        }
    }

    // Shopping list: optimistic, rolled back on failure. Each change can be undone.

    func addItem(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return await actions.submit(ActionRequest(
            kind: .listEdit, action: "home.list.add", params: ["name": trimmed], summary: "Add \(trimmed) to the list"
        )).ok
    }

    func setDone(_ item: ShoppingItem, _ done: Bool) async -> Bool {
        await actions.submit(ActionRequest(
            kind: .listEdit, action: "home.list.done", params: ["id": item.id, "done": done ? "1" : "0"],
            summary: done ? "Tick off \(item.name)" : "Untick \(item.name)"
        )).ok
    }

    func remove(_ item: ShoppingItem) async -> Bool {
        await actions.submit(ActionRequest(
            kind: .listEdit, action: "home.list.remove", params: ["id": item.id], summary: "Remove \(item.name) from the list"
        )).ok
    }

    private func doAdd(_ p: [String: String]) async -> ActionCenter.Result {
        guard let name = p["name"] else { return .failed }
        do {
            let item: ShoppingItem = try await BackgroundGuard.run("omb.shopping") {
                try await link.client.post("smarthome/shopping", ["name": name])
            }
            shopping.insert(item, at: 0)
            persist()
            return .init(ok: true, undo: UndoRecipe(action: "home.list.remove", params: ["id": item.id], label: "Remove \(name)"))
        } catch {
            link.fail(error)
            return .failed
        }
    }

    private func doDone(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let i = shopping.firstIndex(where: { $0.id == id }) else { return .failed }
        let done = p["done"] == "1"
        let name = shopping[i].name
        shopping[i].done = done
        do {
            let _: ShoppingItem = try await BackgroundGuard.run("omb.shopping") {
                try await link.client.patch("smarthome/shopping/\(id)", ["done": done])
            }
            persist()
            return .init(ok: true, undo: UndoRecipe(action: "home.list.done", params: ["id": id, "done": done ? "0" : "1"],
                                                    label: done ? "Untick \(name)" : "Tick off \(name)"))
        } catch {
            if let j = shopping.firstIndex(where: { $0.id == id }) { shopping[j].done = !done }
            link.fail(error)
            return .failed
        }
    }

    private func doRemove(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let i = shopping.firstIndex(where: { $0.id == id }) else { return .failed }
        let item = shopping.remove(at: i)
        do {
            try await BackgroundGuard.run("omb.shopping") { try await link.client.delete("smarthome/shopping/\(id)") }
            persist()
            return .init(ok: true, undo: UndoRecipe(action: "home.list.add", params: ["name": item.name], label: "Add \(item.name) back"))
        } catch {
            shopping.insert(item, at: min(i, shopping.count))
            link.fail(error)
            return .failed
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
    private let actions: ActionCenter

    init(link: Link, homeLink: Link, actions: ActionCenter) {
        self.link = link
        self.homeLink = homeLink
        self.actions = actions
        if let snap = SnapshotFile.load(file, as: VaultSnapshot.self) {
            metrics = snap.metrics; activity = snap.activity; notices = snap.notices
            unread = snap.unread; sync = snap.sync; link.updatedAt = snap.updatedAt
        }
        actions.register("vault.sync") { [weak self] _ in .init(ok: await self?.doSync() ?? false) }
        actions.register("vault.markRead") { [weak self] p in await self?.doMarkRead(p) ?? .failed }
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
            Notifier.shared.record("vault.refresh", "Vault", staleAfter: 6 * 3600, ok: true)
            await announce(notes.items)
        } catch {
            link.fail(error)
            Notifier.shared.record("vault.refresh", "Vault", staleAfter: 6 * 3600, ok: false,
                                   note: (error as? APIError)?.message)
        }
        if homeLink.signedIn {
            sync = try? await homeLink.client.get("sync/status") as SyncStatus
            if let sync, sync.configured, sync.enabled {
                // The hub syncs every few minutes; a day without a successful run is worth a line in the wrap-up.
                let last = Fmt.date(sync.last?.at)
                let fresh = last.map { Date().timeIntervalSince($0) < 86_400 } ?? false
                Notifier.shared.record("sync", "Home ⇄ Vault sync", staleAfter: 86_400, ok: fresh,
                                       note: fresh ? nil : "No successful sync in the last day")
            }
        }
        persist()
    }

    /// New unread Vault notifications go to the next digest (never interrupting).
    /// Their text is from the server: shown as information, never acted on.
    private func announce(_ items: [VaultNotice]) async {
        let n = Notifier.shared
        guard n.isPrimed else { n.prime(items.map { "vault.\($0.id)" }); return }
        for notice in items where !notice.isRead {
            await n.post(NotifyItem(id: "vault.\(notice.id)", title: notice.title, body: notice.body ?? "Vault",
                                    urgency: .normal, context: .personal, category: "vault"))
        }
    }

    func runSync() async -> Bool {
        await actions.submit(ActionRequest(kind: .sync, action: "vault.sync", summary: "Sync Home with Vault now")).ok
    }

    private func doSync() async -> Bool {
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
        guard !notice.isRead else { return }
        await actions.submit(ActionRequest(
            kind: .markRead, action: "vault.markRead", params: ["id": notice.id], summary: "Mark a Vault notification read",
            dataUsed: [SourceRef(kind: "notification", id: notice.id, label: "Vault notification")], quiet: true))
    }

    private func doMarkRead(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let i = notices.firstIndex(where: { $0.id == id }), !notices[i].isRead else { return .failed }
        let notice = notices[i]
        notices[i].isRead = true
        unread = max(0, unread - 1)
        do {
            let _: Empty = try await link.client.post("notifications/\(notice.id)/read")
            persist()
            return .init(ok: true)
        } catch {
            if let j = notices.firstIndex(where: { $0.id == notice.id }) { notices[j].isRead = false }
            unread += 1
            link.fail(error)
            return .failed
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
