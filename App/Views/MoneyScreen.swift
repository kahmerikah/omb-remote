import SwiftUI

/// The Finance tab. For now it shows Erykah, the paper-trading app on the PS4: equity, a chart you can scrub,
/// the day in three tiles, open positions as cards, Erykah's latest note, her agents and recent trades.
/// Its own look on purpose, after the reference shots: near-black stacks, lime for what matters, violet second,
/// big numbers with a raised "$". Read only: nothing on this screen trades.
struct MoneyScreen: View {
    @ObservedObject var store: MoneyStore
    @State private var range: MoneyRange = .week
    @State private var scrub: Int?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                hero
                if store.status.available {
                    chart
                    rangePills
                    tiles
                    positions
                    note
                    agents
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
        .task {
            // Every 30 seconds while the tab is open; the engine's feed is about that fresh.
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: Space.m) {
            ErykahBadge(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(subtitle).font(.system(size: 13)).foregroundColor(Money.dim).lineLimit(1)
                HStack(spacing: 6) {
                    Text("Erykah").font(.system(size: 22, weight: .semibold)).foregroundColor(.white)
                    if store.status.paper != false && store.status.available {
                        Text("PAPER").font(.system(size: 10, weight: .bold)).kerning(0.6)
                            .foregroundColor(Money.ink)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Money.lime))
                    }
                }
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

    private var subtitle: String {
        guard store.status.available else { return "Trading" }
        var parts: [String] = [store.status.account?.marketOpen == true ? "Market open" : "Market closed"]
        if let u = store.updated { parts.append("updated " + Fmt.ago(u).lowercased()) }
        if store.status.stale == true { parts.append("feed is behind") }
        return parts.joined(separator: " · ")
    }

    // MARK: hero numbers

    private var hero: some View {
        let points = store.series(range)
        let shown = scrub.flatMap { points.indices.contains($0) ? points[$0] : nil }
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                BigAmount(value: shown?.value ?? store.equity, size: 46, known: store.status.available)
                HStack(spacing: 6) {
                    Text(shown.map { $0.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) }
                         ?? "Equity")
                        .font(.system(size: 14)).foregroundColor(Money.dim)
                    if shown == nil, let c = store.change(range) { ChangeChip(percent: c) }
                }
            }
            Spacer(minLength: Space.s)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(store.positions.count)").font(.system(size: 46, weight: .medium)).kerning(-1)
                    .foregroundColor(.white).monospacedDigit()
                Text("Positions").font(.system(size: 14)).foregroundColor(Money.dim)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: chart

    private var chart: some View {
        let points = store.series(range)
        let values = points.map(\.value)
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let span = max(hi - lo, max(abs(hi) * 0.002, 1))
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
        .accessibilityLabel("Equity over \(range.rawValue)")
        .accessibilityValue(store.change(range).map { String(format: "%+.2f percent", $0) } ?? "no change")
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

    // MARK: the day, as three tiles

    private var tiles: some View {
        let a = store.status.account
        return HStack(spacing: Space.s) {
            MoneyTile(icon: "chart.line.uptrend.xyaxis", title: "Today",
                      text: a?.dayPnl.map { MoneyStore.signed($0, cents: false) } ?? "—", fill: Money.card, ink: .white)
            MoneyTile(icon: "banknote", title: "Cash",
                      text: a?.cash.map { "$" + MoneyStore.money($0, cents: false) } ?? "—", fill: Money.violet, ink: .white)
            MoneyTile(icon: "bolt", title: "Buying power",
                      text: a?.buyingPower.map { "$" + MoneyStore.money($0, cents: false) } ?? "—", fill: Money.lime, ink: Money.ink)
        }
    }

    // MARK: positions, as cards that scroll sideways

    private var positions: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Holding", trailing: store.positions.isEmpty ? nil : "\(store.positions.count) open")
            if store.positions.isEmpty {
                Text("No open positions. Erykah's agents are in cash.").font(.system(size: 14)).foregroundColor(Money.dim)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.m) {
                        ForEach(Array(store.positions.enumerated()), id: \.element.id) { i, p in
                            PositionCard(position: p, highlighted: i == 0)
                        }
                    }
                    .padding(.trailing, Space.l)
                }
                .padding(.trailing, -Space.l)
            }
        }
    }

    // MARK: Erykah's note

    @ViewBuilder private var note: some View {
        if let text = store.status.note, !text.isEmpty {
            HStack(alignment: .top, spacing: Space.m) {
                ErykahBadge(size: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Erykah").font(.system(size: 13, weight: .semibold)).foregroundColor(Money.lime)
                    Text(text).font(.system(size: 15)).foregroundColor(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Money.card))
        }
    }

    // MARK: agents

    @ViewBuilder private var agents: some View {
        if !store.agents.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                sectionTitle("Agents", trailing: "\(store.agents.filter { $0.enabled != false }.count) on")
                ForEach(store.agents) { a in AgentRow(agent: a) }
            }
        }
    }

    // MARK: recent trades

    private var recent: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            sectionTitle("Recent trades", trailing: nil)
            if store.trades.isEmpty {
                Text("No trades yet.").font(.system(size: 14)).foregroundColor(Money.dim)
            }
            ForEach(store.trades.prefix(15)) { t in TradeRow(trade: t) }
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
        case .loading, .idle: return "Checking on Erykah"
        case .signedOut: return "Sign in to Home first"
        case .failed: return "Can't reach Erykah"
        default: return "Erykah isn't reporting"
        }
    }

    private var emptyBody: String {
        switch store.state {
        case .loading, .idle: return "Asking the hub for Erykah's account."
        case .signedOut: return "Erykah reports through your Home hub. Sign in on the Home tab, then come back."
        case .failed(let m): return m
        default: return "The hub hasn't heard from Erykah yet. She runs on the PS4 next to the hub; once her feed starts, her account shows up here."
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

/// Erykah's mark: an "E" on a dark coin in a dashed lime ring.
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

/// "99,813 $" with the dollar sign raised, as in the reference.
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
        Text((up ? "▲" : "▼") + String(format: "%.2f%%", abs(percent)))
            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
            .foregroundColor(up ? Money.lime : Money.red)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .overlay(Capsule().stroke(up ? Money.lime : Money.red, lineWidth: 1))
    }
}

private struct MoneyTile: View {
    let icon: String
    let title: String
    let text: String
    let fill: Color
    let ink: Color
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
            Spacer(minLength: 0)
            Text(text).font(.system(size: 17, weight: .semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.system(size: 12)).opacity(0.75).lineLimit(1)
        }
        .foregroundColor(ink)
        .padding(Space.m)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(fill))
        .accessibilityElement(children: .combine)
    }
}

private struct PositionCard: View {
    let position: ErykahStatus.Position
    let highlighted: Bool
    var body: some View {
        let ink = highlighted ? Money.ink : Color.white
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top) {
                Text(position.symbol).font(.system(size: 22, weight: .semibold)).kerning(1).lineLimit(1)
                Spacer(minLength: Space.s)
                Image(systemName: position.qty < 0 ? "arrow.down.right" : "arrow.up.right")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(highlighted ? Color.black.opacity(0.08) : Money.cardHi))
            }
            Text(qtyLine).font(.system(size: 13)).opacity(0.7).lineLimit(1)
            BigAmount(value: position.value, size: 34, color: ink)
            HStack(spacing: 6) {
                Text(position.agent?.replacingOccurrences(of: "-", with: " ").capitalized ?? "Erykah")
                    .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer()
                if let pct = position.pnlPercent {
                    Text((pct >= 0 ? "▲" : "▼") + String(format: "%.1f%%", abs(pct)))
                        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .foregroundColor(highlighted ? Money.ink : (pct >= 0 ? Money.lime : Money.red))
                }
            }
        }
        .foregroundColor(ink)
        .padding(Space.l)
        .frame(width: 230, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(highlighted ? Money.lime : Money.card))
        .accessibilityElement(children: .combine)
    }

    private var qtyLine: String {
        let q = position.qty.formatted(.number.precision(.fractionLength(0...4)))
        if let a = position.avgEntryPrice { return "\(q) @ $\(MoneyStore.money(a))" }
        return "\(q) shares"
    }
}

private struct AgentRow: View {
    let agent: ErykahStatus.Agent
    var body: some View {
        let on = agent.enabled != false
        HStack(spacing: Space.m) {
            Circle().fill(on ? Money.lime : Color.white.opacity(0.25)).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name.replacingOccurrences(of: "-", with: " ").capitalized)
                    .font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                Text(agent.doing ?? agent.state ?? (on ? "On" : "Off"))
                    .font(.system(size: 12)).foregroundColor(Money.dim).lineLimit(2)
            }
            Spacer(minLength: Space.s)
            VStack(alignment: .trailing, spacing: 2) {
                if let p = agent.todayPnl {
                    Text(MoneyStore.signed(p)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundColor(p >= 0 ? Money.lime : Money.red)
                }
                if let t = agent.totalPnl {
                    Text("total " + MoneyStore.signed(t, cents: false)).font(.system(size: 12)).monospacedDigit()
                        .foregroundColor(Money.dim)
                }
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Money.card))
        .opacity(on ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }
}

private struct TradeRow: View {
    let trade: ErykahStatus.Trade
    var body: some View {
        HStack(spacing: Space.m) {
            Text(trade.isBuy ? "B" : "S")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(trade.isBuy ? Money.ink : .white)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(trade.isBuy ? Money.lime : Money.violet))
            VStack(alignment: .leading, spacing: 2) {
                Text(trade.symbol).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                Text(detail).font(.system(size: 12)).foregroundColor(Money.dim).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            VStack(alignment: .trailing, spacing: 2) {
                if let p = trade.pnl {
                    Text(MoneyStore.signed(p)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundColor(p >= 0 ? Money.lime : Money.red)
                } else if let px = trade.price {
                    Text("$" + MoneyStore.money(px)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundColor(.white)
                }
                Text(trade.date.map { $0.formatted(.dateTime.month(.abbreviated).day().hour().minute()) } ?? "")
                    .font(.system(size: 12)).foregroundColor(Money.dim)
            }
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Money.card))
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        let side = trade.isBuy ? "Bought" : "Sold"
        if let q = trade.qty {
            var s = "\(side) \(q.formatted(.number.precision(.fractionLength(0...4))))"
            if let px = trade.price, trade.pnl != nil { s += " @ $\(MoneyStore.money(px))" }
            parts.append(s)
        } else { parts.append(side) }
        if let a = trade.agent { parts.append(a.replacingOccurrences(of: "-", with: " ")) }
        return parts.joined(separator: " · ")
    }
}
