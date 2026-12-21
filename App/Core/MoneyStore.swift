import Foundation
import SwiftUI

/// One account from the Vault's Financial OS (`GET /api/v1/financial/accounts`). Amounts arrive as strings.
struct MoneyAccount: Codable, Identifiable, Equatable {
    let id: String
    let accountName: String
    let accountType: String?
    let accountSubtype: String?
    let institutionName: String?
    let mask: String?
    let currency: String?
    let balanceAvailable: String?
    let balanceCurrent: String?
    let createdAt: String?

    var balance: Double { Double(balanceCurrent ?? balanceAvailable ?? "") ?? 0 }
    /// Cards and loans count against the total.
    var isDebt: Bool { ["credit", "loan"].contains((accountType ?? "").lowercased()) }
    var signedBalance: Double { isDebt ? -abs(balance) : balance }
    var title: String { institutionName?.isEmpty == false ? institutionName! : accountName }
    var detail: String {
        let kind = (accountSubtype ?? accountType ?? "account").capitalized
        if let mask, !mask.isEmpty { return "\(kind) ·· \(mask)" }
        return kind
    }
}

/// One transaction (`GET /api/v1/financial/transactions`). Negative amounts are money going out.
struct MoneyTransaction: Codable, Identifiable, Equatable {
    let id: String
    let name: String?
    let merchantName: String?
    let amount: String
    let currency: String?
    let category: String?
    let transactionDate: String?
    let pending: Bool?

    var value: Double { Double(amount) ?? 0 }
    var title: String { merchantName?.isEmpty == false ? merchantName! : (name ?? "Transaction") }
    var date: Date? {
        guard let s = transactionDate else { return nil }
        return MoneyStore.day.date(from: String(s.prefix(10)))
    }
}

struct MoneyAccountsEnvelope: Decodable { let items: [MoneyAccount] }
struct MoneyTransactionsEnvelope: Decodable { let items: [MoneyTransaction] }

private struct MoneySnapshot: Codable {
    var accounts: [MoneyAccount]
    var transactions: [MoneyTransaction]
    var source: String?
    var updatedAt: Date?
}

/// The chart's time range, as on the pills under it.
enum MoneyRange: String, CaseIterable, Identifiable {
    case week = "1W", month = "1M", quarter = "3M", all = "All"
    var id: String { rawValue }
    var days: Int? {
        switch self { case .week: return 7; case .month: return 30; case .quarter: return 90; case .all: return nil }
    }
}

/// Erykah's ledger: accounts and recent transactions from the Financial OS, read only. It reads from the Vault
/// first and falls back to the Home hub, since both run the same backend. Nothing here moves money.
@MainActor
final class MoneyStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, ok, notSetUp, signedOut, failed(String) }

    let vaultLink: Link
    let homeLink: Link
    @Published var accounts: [MoneyAccount] = []
    @Published var transactions: [MoneyTransaction] = []
    @Published var state: Phase = .idle
    @Published var source: Target?
    @Published var updatedAt: Date?

    private let file = "money"

    static let day: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    init(vaultLink: Link, homeLink: Link) {
        self.vaultLink = vaultLink
        self.homeLink = homeLink
        if let snap = SnapshotFile.load(file, as: MoneySnapshot.self) {
            accounts = snap.accounts; transactions = snap.transactions
            source = snap.source.flatMap(Target.init(rawValue:)); updatedAt = snap.updatedAt
            if !accounts.isEmpty { state = .ok }
        }
    }

    var total: Double { accounts.reduce(0) { $0 + $1.signedBalance } }
    var cash: Double { accounts.filter { !$0.isDebt }.reduce(0) { $0 + $1.balance } }
    var debt: Double { accounts.filter(\.isDebt).reduce(0) { $0 + abs($1.balance) } }

    /// Money out and in since the first of this month.
    var monthOut: Double { thisMonth.filter { $0.value < 0 }.reduce(0) { $0 - $1.value } }
    var monthIn: Double { thisMonth.filter { $0.value > 0 }.reduce(0) { $0 + $1.value } }
    private var thisMonth: [MoneyTransaction] {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .month, for: Date())?.start else { return [] }
        return transactions.filter { ($0.date ?? .distantPast) >= start }
    }

    /// Where the month's spending went, biggest first.
    var topCategories: [(name: String, amount: Double)] {
        var by: [String: Double] = [:]
        for t in thisMonth where t.value < 0 { by[(t.category ?? "Other").capitalized, default: 0] -= t.value }
        return by.sorted { $0.value > $1.value }.prefix(3).map { ($0.key, $0.value) }
    }

    /// The total walked back through the transactions, one point per day, oldest first.
    func series(_ range: MoneyRange, now: Date = Date()) -> [(date: Date, value: Double)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let dated = transactions.compactMap { t in t.date.map { (cal.startOfDay(for: $0), t.value) } }
        let earliest = dated.map(\.0).min() ?? today
        let days = range.days ?? max(cal.dateComponents([.day], from: earliest, to: today).day ?? 0, 7)
        var byDay: [Date: Double] = [:]
        for (d, v) in dated { byDay[d, default: 0] += v }
        var points: [(Date, Double)] = []
        var balance = total
        for i in 0...days {
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            points.append((d, balance))
            balance -= byDay[d] ?? 0          // the balance before that day's activity
        }
        return points.reversed()
    }

    func change(_ range: MoneyRange) -> Double? {
        let s = series(range)
        guard let first = s.first?.value, let last = s.last?.value, first != 0 else { return nil }
        return (last - first) / abs(first) * 100
    }

    func refresh() async {
        guard state != .loading else { return }
        let links = [vaultLink, homeLink].filter { $0.isConfigured && $0.signedIn }
        guard !links.isEmpty else { state = .signedOut; return }
        if accounts.isEmpty { state = .loading }
        var lastError: APIError?
        var sawNotFound = false
        for link in links {
            do {
                let c = link.client
                async let a: MoneyAccountsEnvelope = c.get("financial/accounts")
                async let t: MoneyTransactionsEnvelope = c.get("financial/transactions?limit=100")
                let (acc, tx) = try await (a, t)
                // An empty ledger on the Vault may mean it lives on the hub; try the next one before settling.
                if acc.items.isEmpty && link !== links.last { continue }
                accounts = acc.items; transactions = tx.items
                source = link.target; updatedAt = Date()
                state = acc.items.isEmpty ? .notSetUp : .ok
                persist()
                return
            } catch {
                let e = (error as? APIError) ?? .unreachable
                if e == .cancelled { return }
                if e == .notFound { sawNotFound = true } else { lastError = e }
            }
        }
        if !accounts.isEmpty { state = .ok; return }      // keep the last good numbers on screen
        if let lastError, !sawNotFound { state = .failed(lastError.message) } else { state = .notSetUp }
    }

    private func persist() {
        SnapshotFile.save(MoneySnapshot(accounts: accounts, transactions: transactions,
                                        source: source?.rawValue, updatedAt: updatedAt), file)
    }

    static func money(_ v: Double, cents: Bool = true) -> String {
        v.formatted(.number.precision(.fractionLength(cents ? 2 : 0)).grouping(.automatic))
    }
}
