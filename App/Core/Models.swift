import Foundation

enum Target: String, CaseIterable, Codable, Identifiable {
    case home, vault
    var id: String { rawValue }
    var title: String { self == .home ? "Home" : "Vault" }
    var icon: String { self == .home ? Icon.home : Icon.vault }
    /// Address baked in at build time (see README); empty when the build had none.
    var defaultAddress: String {
        let key = self == .home ? "OMBDefaultHomeURL" : "OMBDefaultVaultURL"
        let v = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespaces)
        return v.hasPrefix("$(") ? "" : v
    }

    static var defaultUsername: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "OMBDefaultUsername") as? String ?? ""
        return v.hasPrefix("$(") ? "" : v
    }

    var placeholder: String {
        self == .home ? "http://your-pc.your-tailnet.ts.net:5000" : "https://your-vault.your-tailnet.ts.net"
    }
}

enum HomeMode: String, CaseIterable, Identifiable {
    case devices, remote, list, agenda
    var id: String { rawValue }
    var title: String {
        switch self { case .devices: return "Devices"; case .remote: return "Remote"; case .list: return "List"; case .agenda: return "Agenda" }
    }
    var icon: String {
        switch self { case .devices: return Icon.devices; case .remote: return Icon.remote; case .list: return Icon.list; case .agenda: return Icon.agenda }
    }
}

enum VaultMode: String, CaseIterable, Identifiable {
    case status, inbox, activity
    var id: String { rawValue }
    var title: String {
        switch self { case .status: return "Status"; case .inbox: return "Inbox"; case .activity: return "Activity" }
    }
    var icon: String {
        switch self { case .status: return Icon.status; case .inbox: return Icon.inbox; case .activity: return Icon.activity }
    }
}

// MARK: - API envelopes ({"status": 200, "data": {...}} / {"status": 4xx, "error": "..."})

struct Envelope<T: Decodable>: Decodable { let data: T }
struct Empty: Codable {}

struct TokenPair: Decodable {
    let accessToken: String
    let refreshToken: String
}

// MARK: - Home

/// Only the parts of a device's `state` the remote needs. Everything else the hub sends
/// (including driver secrets) is dropped at decode time and never cached.
struct DeviceState: Codable, Equatable {
    var power: Bool?
    init(power: Bool? = nil) { self.power = power }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        power = try? c.decodeIfPresent(Bool.self, forKey: .power)
    }
}

struct Device: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    let service: String          // lifx | roku | bravia | network
    let kind: String             // light | media | ...
    var online: Bool
    let controllable: Bool
    var state: DeviceState

    var isLight: Bool { service == "lifx" }
    var isScreen: Bool { controllable && (service == "roku" || service == "bravia") }
    var isOn: Bool { state.power ?? false }
}

struct HomeOverview: Decodable {
    let devices: [Device]
}

struct ShoppingItem: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var qty: String?
    var done: Bool
}

struct ShoppingEnvelope: Decodable { let items: [ShoppingItem] }

struct HomeEvent: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let when: String
    let location: String?
    var date: Date? { Fmt.date(when) }
}

struct EventsEnvelope: Decodable { let events: [HomeEvent] }

struct CommandResult: Decodable {
    let ok: Bool
    let device: Device?
}

struct DiscoverResult: Decodable {
    let discovered: Int
    let devices: [Device]
}

// MARK: - Vault

struct VaultMetrics: Codable, Equatable {
    var notificationsUnread: Int?
    var sessionsTotal: Int?
    var moduleCount: Int?
    var uptimeSeconds: Int?
    var usersTotal: Int?

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notificationsUnread = try? c.decodeIfPresent(Int.self, forKey: .notificationsUnread)
        sessionsTotal = try? c.decodeIfPresent(Int.self, forKey: .sessionsTotal)
        moduleCount = try? c.decodeIfPresent(Int.self, forKey: .moduleCount)
        uptimeSeconds = try? c.decodeIfPresent(Int.self, forKey: .uptimeSeconds)
        usersTotal = try? c.decodeIfPresent(Int.self, forKey: .usersTotal)
    }
}

struct ActivityItem: Codable, Identifiable, Equatable {
    let id: String
    let level: String
    let message: String
    let createdAt: String
}

struct DashboardOverview: Decodable {
    let metrics: VaultMetrics
    let activity: [ActivityItem]
}

struct VaultNotice: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let body: String?
    var isRead: Bool
    let createdAt: String
}

struct NoticesEnvelope: Decodable {
    let items: [VaultNotice]
    let unreadCount: Int
}

struct SyncStatus: Codable, Equatable {
    struct Last: Codable, Equatable { let at: String? }
    let configured: Bool
    let enabled: Bool
    let intervalS: Int?
    let pendingChanges: Int?
    let last: Last?
}

// MARK: - On-disk snapshots (shown instantly on launch, even days later, marked with their age)

struct HomeSnapshot: Codable {
    var devices: [Device] = []
    var shopping: [ShoppingItem] = []
    var events: [HomeEvent] = []
    var updatedAt: Date?
}

struct VaultSnapshot: Codable {
    var metrics = VaultMetrics()
    var activity: [ActivityItem] = []
    var notices: [VaultNotice] = []
    var unread = 0
    var sync: SyncStatus?
    var updatedAt: Date?
}
