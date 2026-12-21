import SwiftUI

/// The Money tab: Erykah, Noda's money crew member, showing your accounts. Its own look on purpose, after the
/// reference shots: near-black stacks, lime for what matters, violet as the second colour, big numbers with a
/// raised "$". Read only: nothing on this screen moves money.
struct MoneyScreen: View {
    @ObservedObject var store: MoneyStore
    @State private var range: MoneyRange = .month
    @State private var scrub: Int?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                hero
                if store.state == .ok || !store.accounts.isEmpty {
                    chart
                    rangePills
                    tiles
                    accounts
                    note
                    recent
                } else {
                    emptyCard
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.l)
            .padding(.bottom, Space.xl)
        }
        .background(
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Money.ink)
                // The soft lime glow behind the header, like the reference's top wash.
                Ellipse().fill(Money.lime.opacity(0.10)).frame(height: 260).blur(radius: 60).offset(y: -90)
            }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        )
        .padding(.horizontal, Space.s)
        .padding(.bottom, Space.s)
        .refreshable { await store.refresh() }
        .task { await store.refresh() }
        .environment(\.colorScheme, .dark)
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: Space.m) {
            ErykahBadge(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("Hello, I'm").font(.system(size: 13)).foregroundColor(Money.dim)
                Text("Erykah").font(.system(size: 22, weight: .semibold)).foregroundColor(.white)
            }
            Spacer()
            Button { Haptics.tap(); Task { await store.refresh() } } label: {
                Image(systemName: store.state == .loading ? "ellipsis" : "arrow.clockwise")
                    .font(.system(size: 17, weight: .medium)).foregroundColor(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Money.card))
                    .overlay(Circle().stroke(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain).accessibilityLabel("Refresh")
        }
    }

    // MARK: hero numbers

    private var hero: some View {
        let points = store.series(range)
        let shown = scrub.flatMap { points.indices.contains($0) ? points[$0] : nil }
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                BigAmount(value: shown?.value ?? store.total, size: 46, known: !store.accounts.isEmpty)
                HStack(spacing: 6) {
                    Text(shown.map { $0.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
                         ?? "Total balance")
                        .font(.system(size: 14)).foregroundColor(Money.dim)
                    if shown == nil, let c = store.change(range) { ChangeChip(percent: c) }
                }
            }
            Spacer(minLength: Space.s)
            VStack(alignment: .leading, spacing: 6) {
                (Text("\(store.accounts.count)").font(.system(size: 46, weight: .medium)).kerning(-1)
                 + Text(" accts").font(.system(size: 13)).foregroundColor(Money.dim).baselineOffset(22))
                    .foregroundColor(.white).monospacedDigit()
                Text("Linked").font(.system(size: 14)).foregroundColor(Money.dim)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: chart

    private var chart: some View {
        let points = store.series(range)
        let values = points.map(\.value)
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let span = max(hi - lo, max(abs(hi) * 0.02, 1))
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let step = points.count > 1 ? w / CGFloat(points.count - 1) : w
            let y: (Double) -> CGFloat = { v in h * 0.08 + (h * 0.80) * CGFloat(1 - (v - lo) / span) }
            let line = Path { p in
                for (i, v) in values.enumerated() {
                    let pt = CGPoint(x: CGFloat(i) * step, y: y(v))
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
            }
            ZStack(alignment: .topLeading) {
                // Fill under the line, fading to the ink.
                Path { p in
                    p.addPath(line)
                    p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.0)],
                                     startPoint: .top, endPoint: .bottom))
                line.stroke(Money.lime, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .shadow(color: Money.lime.opacity(0.45), radius: 6)

                let i = scrub ?? (points.count - 1)
                if points.indices.contains(i) {
                    let x = CGFloat(i) * step, py = y(values[i])
                    Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1.5, height: h - 8)
                        .position(x: x, y: h / 2)
                    Circle().fill(Color.white).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Money.lime, lineWidth: 3))
                        .position(x: x, y: py)
                    if scrub == nil {
                        (Text(MoneyStore.money(values[i])).font(.system(size: 18, weight: .medium))
                         + Text(" $").font(.system(size: 10)).baselineOffset(8))
                            .foregroundColor(.white).monospacedDigit()
                            .fixedSize()
                            .position(x: max(min(x - 70, w - 70), 60), y: min(py + 28, h - 12))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard points.count > 1 else { return }
                    let idx = Int((g.location.x / step).rounded())
                    let clamped = min(max(idx, 0), points.count - 1)
                    if clamped != scrub { scrub = clamped; UISelectionFeedbackGenerator().selectionChanged() }
                }
                .onEnded { _ in withAnimation(Motion.release) { scrub = nil } })
        }
        .frame(height: 190)
        .accessibilityElement()
        .accessibilityLabel("Balance over \(range.rawValue)")
        .accessibilityValue(store.change(range).map { String(format: "%+.1f percent", $0) } ?? "no change")
    }

    private var rangePills: some View {
        HStack(spacing: Space.s) {
            ForEach(MoneyRange.allCases) { r in
                let on = r == range
                Button { Haptics.tap(); withAnimation(Motion.enter) { range = r } } label: {
                    Text(r.rawValue).font(.system(size: 15, weight: on ? .semibold : .regular))
                        .foregroundColor(on ? Money.ink : .white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Capsule().fill(on ? Money.lime : Money.card))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    // MARK: this month, as three tiles

    private var tiles: some View {
        HStack(spacing: Space.s) {
            MoneyTile(icon: "arrow.up.right", title: "Spent", value: store.monthOut, fill: Money.card, ink: .white)
            MoneyTile(icon: "arrow.down.left", title: "Came in", value: store.monthIn, fill: Money.violet, ink: .white)
            MoneyTile(icon: "creditcard", title: "Owed", value: store.debt, fill: Money.lime, ink: Money.ink)
        }
    }

    // MARK: accounts, as cards that scroll sideways

    private var accounts: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Accounts", trailing: store.source.map { "from \($0.title)" })
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.m) {
                    ForEach(Array(store.accounts.enumerated()), id: \.element.id) { i, a in
                        AccountCard(account: a, highlighted: i == 0)
                    }
                }
                .padding(.trailing, Space.l)
            }
            .padding(.trailing, -Space.l)
        }
    }

    // MARK: Erykah's note

    private var note: some View {
        HStack(alignment: .top, spacing: Space.m) {
            ErykahBadge(size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text("Erykah").font(.system(size: 13, weight: .semibold)).foregroundColor(Money.lime)
                Text(noteText).font(.system(size: 15)).foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Money.card))
    }

    private var noteText: String {
        let out = store.monthOut, inn = store.monthIn
        if out == 0 && inn == 0 { return "Nothing has moved this month yet. I'll keep an eye on it." }
        var s = "This month $\(MoneyStore.money(out, cents: false)) went out and $\(MoneyStore.money(inn, cents: false)) came in"
        if let top = store.topCategories.first { s += ". Most of it went to \(top.name.lowercased())" }
        s += "."
        if store.debt > 0 { s += " You owe $\(MoneyStore.money(store.debt, cents: false)) across your cards and loans." }
        return s
    }

    // MARK: recent transactions

    private var recent: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Recent", trailing: nil)
            if store.transactions.isEmpty {
                Text("No transactions yet.").font(.system(size: 14)).foregroundColor(Money.dim)
            }
            ForEach(store.transactions.prefix(12)) { t in TransactionRow(tx: t) }
        }
    }

    private func sectionTitle(_ title: String, trailing: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 13)).foregroundColor(Money.dim) }
        }
    }

    // MARK: nothing to show yet

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text(emptyTitle).font(.system(size: 20, weight: .semibold)).foregroundColor(Money.ink)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Money.ink).frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.10)))
            }
            Text(emptyBody).font(.system(size: 15)).foregroundColor(Money.ink.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            if store.state == .loading { ProgressView().tint(Money.ink) }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Money.lime))
    }

    private var emptyTitle: String {
        switch store.state {
        case .loading, .idle: return "Checking your accounts"
        case .signedOut: return "Sign in first"
        case .failed: return "Can't reach your money"
        default: return "No accounts yet"
        }
    }

    private var emptyBody: String {
        switch store.state {
        case .loading, .idle: return "Erykah is asking the Vault for your balances."
        case .signedOut: return "Erykah reads your accounts from the Vault or the Home hub. Sign in to either one on its tab, then come back."
        case .failed(let m): return m
        default: return "Link a bank in the Vault's Financial page (Plaid), or add an account there, and Erykah will show it here."
        }
    }
}

// MARK: - Pieces

enum Money {
    static let ink = Color(hex: 0x0B0B0C)
    static let card = Color(hex: 0x232325)
    static let cardHi = Color(hex: 0x2E2E31)
    static let lime = Color(hex: 0xDDF94E)
    static let violet = Color(hex: 0x6A2CF5)
    static let red = Color(hex: 0xFF6B5E)
    static let dim = Color.white.opacity(0.62)
}

/// Erykah's mark: a lime coin with an "E", in a thin lime ring.
struct ErykahBadge: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(Money.card)
            Circle().stroke(Money.lime.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                .padding(size * 0.12)
            Text("E").font(.system(size: size * 0.38, weight: .semibold, design: .rounded)).foregroundColor(Money.lime)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Erykah")
    }
}

/// "148,486 $" with the dollar sign raised, as in the reference.
struct BigAmount: View {
    let value: Double
    var size: CGFloat
    var known = true
    var color: Color = .white
    var body: some View {
        (Text(known ? (value < 0 ? "−" : "") + MoneyStore.money(abs(value), cents: false) : "—")
            .font(.system(size: size, weight: .medium)).kerning(-1)
         + Text(" $").font(.system(size: size * 0.32, weight: .medium)).baselineOffset(size * 0.45))
            .foregroundColor(color).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText()).animation(Motion.enter, value: value)
    }
}

struct ChangeChip: View {
    let percent: Double
    var body: some View {
        let up = percent >= 0
        Text((up ? "▲" : "▼") + String(format: "%.1f%%", abs(percent)))
            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundColor(up ? Money.lime : Money.red)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .overlay(Capsule().stroke(up ? Money.lime : Money.red, lineWidth: 1))
    }
}

private struct MoneyTile: View {
    let icon: String
    let title: String
    let value: Double
    let fill: Color
    let ink: Color
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Spacer(minLength: 0)
            Text("$" + MoneyStore.money(value, cents: false)).font(.system(size: 17, weight: .semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.system(size: 12)).opacity(0.75)
        }
        .foregroundColor(ink)
        .padding(Space.m)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(fill))
        .accessibilityElement(children: .combine)
    }
}

private struct AccountCard: View {
    let account: MoneyAccount
    let highlighted: Bool
    var body: some View {
        let ink = highlighted ? Money.ink : Color.white
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top) {
                Text(account.title).font(.system(size: 19, weight: .medium)).lineLimit(1)
                Spacer(minLength: Space.s)
                Image(systemName: "arrow.up.right").font(.system(size: 15, weight: .medium))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(highlighted ? Color.black.opacity(0.08) : Money.cardHi))
            }
            Text(account.detail).font(.system(size: 13)).opacity(0.7).lineLimit(1)
            BigAmount(value: account.signedBalance, size: 34, color: ink)
            HStack {
                Text(account.isDebt ? "Owed" : "Available").font(.system(size: 14, weight: .semibold))
                Spacer()
                Image(systemName: account.isDebt ? "creditcard" : "checkmark")
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .foregroundColor(ink)
        .padding(Space.l)
        .frame(width: 230, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(highlighted ? Money.lime : Money.card))
        .accessibilityElement(children: .combine)
    }
}

private struct TransactionRow: View {
    let tx: MoneyTransaction
    var body: some View {
        let out = tx.value < 0
        HStack(spacing: Space.m) {
            Text(String(tx.title.prefix(1)).uppercased())
                .font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Money.cardHi))
            VStack(alignment: .leading, spacing: 2) {
                Text(tx.title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                Text([tx.category?.capitalized, tx.pending == true ? "Pending" : nil].compactMap { $0 }
                        .joined(separator: " · ").ifEmpty("Transaction"))
                    .font(.system(size: 12)).foregroundColor(Money.dim).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text((out ? "−$" : "+$") + MoneyStore.money(abs(tx.value)))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundColor(out ? .white : Money.lime)
                Text(tx.date.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "")
                    .font(.system(size: 12)).foregroundColor(Money.dim)
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Money.card))
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
