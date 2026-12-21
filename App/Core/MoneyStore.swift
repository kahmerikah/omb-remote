import Foundation
import SwiftUI

/// Erykah, the paper-trading app that runs next to the hub on the PS4, as the hub reports it
/// (`GET /api/v1/erykah/status`, read only). Nothing in NODA places, changes or closes an order.
struct ErykahStatus: Codable, Equatable {
    struct Account: Codable, Equatable {
        var equity: Double?
        var cash: Double?
        var buyingPower: Double?
        var dayPnl: Double?
        var marketOpen: Bool?
    }
    struct Position: Codable, Equatable, Identifiable {
        var symbol: String
        var qty: Double
        var avgEntryPrice: Double?
        var currentPrice: Double?
        var agent: String?
        var id: String { symbol }
        var value: Double { qty * (currentPrice ?? avgEntryPrice ?? 0) }
        var pnl: Double? {
            guard let c = currentPrice, let a = avgEntryPrice else { return nil }
            return (c - a) * qty
        }
        var pnlPercent: Double? {
            guard let c = currentPrice, let a = avgEntryPrice, a != 0 else { return nil }
            return (c - a) / a * 100 * (qty < 0 ? -1 : 1)
        }
    }
    struct Agent: Codable, Equatable, Identifiable {
        var name: String
        var enabled: Bool?
        var state: String?
        var doing: String?
        var capital: Double?
        var todayPnl: Double?
        var totalPnl: Double?
        var id: String { name }
    }
    struct Trade: Codable, Equatable, Identifiable {
        var symbol: String
        var side: String?
        var qty: Double?
        var price: Double?
        var pnl: Double?
        var agent: String?
        var at: String?
        var id: String { "\(symbol)|\(at ?? "")|\(side ?? "")|\(qty ?? 0)" }
        var isBuy: Bool { (side ?? "").lowercased().hasPrefix("b") }
        var date: Date? { Fmt.date(at) }
    }
    struct Point: Codable, Equatable {
        var t: String
        var equity: Double
        var date: Date? { Fmt.date(t) }
    }

    var available: Bool = false
    var updatedAt: String?
    var stale: Bool?
    var paper: Bool?
    var account: Account?
    var note: String?
    var positions: [Position]?
    var agents: [Agent]?
    var recentTrades: [Trade]?
    var history: [Point]?
}

/// The chart's time range, as on the pills under it.
enum MoneyRange: String, CaseIterable, Identifiable {
    case day = "1D", week = "1W", month = "1M", all = "All"
    var id: String { rawValue }
    var seconds: TimeInterval? {
        switch self {
        case .day: return 86_400
        case .week: return 7 * 86_400
        case .month: return 30 * 86_400
        case .all: return nil
        }
    }
}

private struct ErykahSnapshot: Codable {
    var status: ErykahStatus
    var fetchedAt: Date?
}

@MainActor
final class MoneyStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, ok, notSetUp, signedOut, failed(String) }

    let link: Link
    @Published var status = ErykahStatus()
    @Published var state: Phase = .idle
    @Published var fetchedAt: Date?

    private let file = "erykah"

    init(link: Link) {
        self.link = link
        if let snap = SnapshotFile.load(file, as: ErykahSnapshot.self) {
            status = snap.status; fetchedAt = snap.fetchedAt
            if snap.status.available { state = .ok }
        }
    }

    var equity: Double { status.account?.equity ?? 0 }
    var positions: [ErykahStatus.Position] { status.positions ?? [] }
    var agents: [ErykahStatus.Agent] { status.agents ?? [] }
    var trades: [ErykahStatus.Trade] { status.recentTrades ?? [] }
    var updated: Date? { Fmt.date(status.updatedAt) }

    /// Day P&L as a percent of yesterday's close.
    var dayPercent: Double? {
        guard let pnl = status.account?.dayPnl, let eq = status.account?.equity, eq - pnl != 0 else { return nil }
        return pnl / (eq - pnl) * 100
    }

    /// Equity over the range, oldest first, ending at the current equity.
    func series(_ range: MoneyRange, now: Date = Date()) -> [(date: Date, value: Double)] {
        var pts: [(Date, Double)] = (status.history ?? [])
            .compactMap { p -> (Date, Double)? in p.date.map { ($0, p.equity) } }
            .sorted { $0.0 < $1.0 }
        if let s = range.seconds {
            let from = now.addingTimeInterval(-s)
            let before = pts.last { $0.0 < from }
            pts = pts.filter { $0.0 >= from }
            if let before { pts.insert((from, before.1), at: 0) }      // carry the level into the window
        }
        if status.available, let eq = status.account?.equity { pts.append((updated ?? now, eq)) }
        if pts.count == 1 { pts.insert((pts[0].0.addingTimeInterval(-3600), pts[0].1), at: 0) }
        return pts.map { (date: $0.0, value: $0.1) }
    }

    func change(_ range: MoneyRange) -> Double? {
        let s = series(range)
        guard s.count > 1, let first = s.first?.value, let last = s.last?.value, first != 0 else { return nil }
        return (last - first) / abs(first) * 100
    }

    func refresh() async {
        guard state != .loading else { return }
        guard link.isConfigured, link.signedIn else { state = .signedOut; return }
        if !status.available { state = .loading }
        do {
            let s: ErykahStatus = try await link.client.get("erykah/status")
            status = s; fetchedAt = Date()
            state = s.available ? .ok : .notSetUp
            SnapshotFile.save(ErykahSnapshot(status: s, fetchedAt: fetchedAt), file)
        } catch {
            let e = (error as? APIError) ?? .unreachable
            if status.available { state = .ok; return }      // keep the last good numbers on screen
            if e == .cancelled { state = .idle; return }
            state = e == .notFound ? .notSetUp : .failed(e.message)
        }
    }

    static func money(_ v: Double, cents: Bool = true) -> String {
        v.formatted(.number.precision(.fractionLength(cents ? 2 : 0)).grouping(.automatic))
    }
    static func signed(_ v: Double, cents: Bool = true) -> String {
        (v < 0 ? "−$" : "+$") + money(abs(v), cents: cents)
    }
}
