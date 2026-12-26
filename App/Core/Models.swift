import Foundation

enum Target: String, CaseIterable, Codable, Identifiable {
    case home, vault
    var id: String { rawValue }
    var title: String { self == .home ? "Home" : "Vault" }
    var icon: String { self == .home ? Icon.home : Icon.vault }
    /// Username from the last $ØMB Home pairing link, used to prefill sign-in.
    static var defaultUsername: String { UserDefaults.standard.string(forKey: "pair.username") ?? "" }

    var placeholder: String {
        self == .home ? "http://your-pc.your-tailnet.ts.net:5000" : "https://your-vault.your-tailnet.ts.net"
    }
}

/// The tab bar: Glance (your day), Noda, and the two servers. Glance keeps the raw value "today" so saved state
/// and `ombremote://today` links still land there.
enum AppTab: String, CaseIterable, Identifiable {
    case glance = "today", noda, planner, money, home, vault
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glance: return "Glance"; case .noda: return "Noda"; case .planner: return "Planner"
        case .money: return "Finance"
        case .home: return "Home"; case .vault: return "Vault"
        }
    }
    var icon: String {
        switch self {
        case .glance: return Icon.glance; case .noda: return Icon.noda; case .planner: return Icon.planner
        case .money: return Icon.money
        case .home: return Icon.home; case .vault: return Icon.vault
        }
    }
    var server: Target? { self == .home ? .home : self == .vault ? .vault : nil }
}

enum HomeMode: String, CaseIterable, Identifiable {
    case devices, remote, list, agenda, bookings, fitness
    var id: String { rawValue }
    var title: String {
        switch self {
        case .devices: return "Devices"; case .remote: return "Remote"; case .list: return "List"
        case .agenda: return "Agenda"; case .bookings: return "Book"; case .fitness: return "Fitness"
        }
    }
    var icon: String {
        switch self {
        case .devices: return Icon.devices; case .remote: return Icon.remote; case .list: return Icon.list
        case .agenda: return Icon.agenda; case .bookings: return Icon.bookings; case .fitness: return Icon.fitness
        }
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

/// GET /api/v1/remote/config on the Home hub: where the remote should find each server.
struct RemoteConfig: Decodable {
    let homeUrl: String?
    let vaultUrl: String?
    let username: String?
}

/// Addresses from an `ombremote://pair?home=…&vault=…&user=…` link (the QR code on $ØMB Home).
struct PairRequest: Equatable {
    var home: String?
    var vault: String?
    var user: String?

    /// Only tailnet addresses are accepted, so a stray QR code can't point the remote at someone else's server.
    init?(url: URL) {
        guard url.scheme?.lowercased() == "ombremote", url.host?.lowercased() == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ k: String) -> String? {
            let v = items.first(where: { $0.name == k })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (v?.isEmpty ?? true) ? nil : v
        }
        home = value("home").flatMap(PairRequest.tailnetURL)
        vault = value("vault").flatMap(PairRequest.tailnetURL)
        user = value("user").map { String($0.prefix(64)) }
        if home == nil && vault == nil { return nil }
    }

    static func tailnetURL(_ raw: String) -> String? {
        guard let url = try? APIClient.normalize(raw), let host = url.host, Tailnet.isTailnetHost(host) else { return nil }
        var c = URLComponents()
        c.scheme = url.scheme; c.host = host; c.port = url.port
        return c.string
    }
}

struct TokenPair: Decodable {
    let accessToken: String
    let refreshToken: String
}

// MARK: - Home

/// Only the parts of a device's `state` the remote needs. Everything else the hub sends
/// (including driver secrets) is dropped at decode time and never cached.
struct DeviceState: Codable, Equatable {
    /// A temperature in both scales, as the hub sends it.
    struct Temp: Codable, Equatable { var c: Double?; var f: Double? }
    struct TempRange: Codable, Equatable { var min: Temp?; var max: Temp?; var step_c: Double? }

    var power: Bool?
    // Thermostats (kind "climate"): everything optional, so lights and TVs decode the same as before.
    var temperature: Temp?
    var humidity: Int?
    var action: String?          // idle | heating | cooling
    var mode: String?            // off | heat | cool
    var target: Temp?
    var units: String?           // F | C, what the thermostat's own screen shows
    var modes: [String]?
    var range: TempRange?

    init(power: Bool? = nil) { self.power = power }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        power = try? c.decodeIfPresent(Bool.self, forKey: .power)
        temperature = try? c.decodeIfPresent(Temp.self, forKey: .temperature)
        humidity = (try? c.decodeIfPresent(Int.self, forKey: .humidity))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .humidity)).map { Int($0.rounded()) }
        action = try? c.decodeIfPresent(String.self, forKey: .action)
        mode = try? c.decodeIfPresent(String.self, forKey: .mode)
        target = try? c.decodeIfPresent(Temp.self, forKey: .target)
        units = try? c.decodeIfPresent(String.self, forKey: .units)
        modes = try? c.decodeIfPresent([String].self, forKey: .modes)
        range = try? c.decodeIfPresent(TempRange.self, forKey: .range)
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
    /// A thermostat (the hub reports HomeKit thermostats as kind "climate").
    var isClimate: Bool { kind == "climate" || kind == "thermostat" || state.temperature != nil }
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
    var allDay: Bool? = nil       // from a Gmail or Outlook calendar on the hub
    var date: Date? { Fmt.date(when) }
}

struct EventsEnvelope: Decodable { let events: [HomeEvent] }

struct CommandResult: Decodable {
    let ok: Bool
    let device: Device?
    var error: String? = nil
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
