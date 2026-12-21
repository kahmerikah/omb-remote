import SwiftUI
import UIKit

/// The day as a 24-hour dial: midnight at the top, noon at the bottom, each block of the plan an arc in its
/// colour, and one orange hand for now. The centre reads out the time, the date and what's running; the four
/// corners count what's waiting. Swipe sideways (or use the arrows) to look at other days.
struct DayDialView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var captures: CaptureStore
    @ObservedObject var calendar: CalendarReader
    @ObservedObject var noda: NodaStore
    @ObservedObject var vault: VaultStore
    var openTab: (AppTab) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var offset = 0          // days from today

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let now = ctx.date
            let day = Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: now))!
            let brief = Brief.build(model: model, calendar: calendar, captures: captures,
                                    now: offset == 0 ? now : day.addingTimeInterval(12 * 3600))
            GeometryReader { geo in
                let side = min(geo.size.width - 24, geo.size.height - 230)
                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: Space.s)
                    ZStack {
                        DialFace(lines: brief.timed, day: day, now: offset == 0 ? now : nil)
                            .frame(width: side, height: side)
                        centre(brief: brief, day: day, now: now)
                            .frame(width: side * 0.56)
                    }
                    .frame(maxWidth: .infinity)
                    .overlay { complications(now: now) }
                    Spacer(minLength: Space.s)
                    summary(brief: brief, day: day, now: now)
                        .padding(.horizontal, Space.l)
                        .padding(.bottom, Space.s)
                }
            }
        }
        .background(Palette.shell.ignoresSafeArea())
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 30).onEnded { g in
            guard abs(g.translation.width) > abs(g.translation.height) else { return }
            Haptics.tap()
            withAnimation(Motion.enter) { offset += g.translation.width < 0 ? 1 : -1 }
        })
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; calendar.reload() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .preferredColorScheme(.dark)
    }

    // MARK: pieces

    private var topBar: some View {
        HStack {
            Wordmark(size: 20)
            Spacer()
            if offset != 0 {
                Button("Today") { Haptics.tap(); withAnimation(Motion.enter) { offset = 0 } }
                    .font(TypeScale.title).foregroundColor(Palette.accent).frame(minHeight: 44)
                    .padding(.trailing, Space.s)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(.body, weight: .semibold)).foregroundColor(Palette.textDim)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close the dial")
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.s)
    }

    private func centre(brief: Brief, day: Date, now: Date) -> some View {
        let current = offset == 0 ? brief.current(now: now) : brief.timed.first
        return VStack(spacing: 6) {
            if offset == 0 {
                Text(now.formatted(date: .omitted, time: .shortened))
                    .font(.system(.title3, weight: .regular)).monospacedDigit().foregroundColor(Palette.textDim)
            }
            HStack(spacing: Space.m) {
                arrow(Icon.left, "Previous day") { offset -= 1 }
                Text(day.formatted(.dateTime.weekday(.wide)).uppercased())
                    .font(.system(.caption, weight: .semibold)).kerning(3).foregroundColor(Palette.faint)
                arrow(Icon.right, "Next day") { offset += 1 }
            }
            Text(day.formatted(.dateTime.month(.wide).day()))
                .font(.system(size: 34, weight: .regular, design: .serif)).foregroundColor(Palette.text)
                .minimumScaleFactor(0.6).lineLimit(1)
            Rectangle().fill(Palette.line).frame(width: 60, height: 1).padding(.vertical, 2)
            if let c = current, let t = c.time {
                Text(c.title).font(TypeScale.title).foregroundColor(Palette.text)
                    .multilineTextAlignment(.center).lineLimit(2)
                Text("#" + PlanStyle.tag(c.source)).font(.system(.caption).italic()).foregroundColor(Palette.faint)
                Text(readout(c, start: t, now: now)).font(TypeScale.caption).monospacedDigit()
                    .foregroundColor(Palette.textDim).multilineTextAlignment(.center)
            } else {
                Text(brief.plan.isEmpty ? "Nothing planned" : "Clear from here")
                    .font(TypeScale.body).foregroundColor(Palette.faint)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func readout(_ c: Brief.Line, start: Date, now: Date) -> String {
        let end = c.end ?? start.addingTimeInterval(1800)
        if offset == 0 && start <= now {
            return "until \(end.formatted(date: .omitted, time: .shortened)) · \(Fmt.duration(Int(end.timeIntervalSince(now)) + 59)) left"
        }
        if offset == 0 { return "next, \(Fmt.relative(start: start, end: c.end, now: now))" }
        return "first, \(Fmt.range(start, c.end))"
    }

    private func arrow(_ icon: String, _ label: String, _ go: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); withAnimation(Motion.enter) { go() } } label: {
            Image(systemName: icon).font(.system(.caption, weight: .semibold)).foregroundColor(Palette.faint)
                .frame(width: 32, height: 32).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func complications(now: Date) -> some View {
        let oks = noda.approvals.count + model.actions.proposals.filter { !$0.remindOnly }.count
        let replies = noda.mail.count + noda.texts.count
        let done = captures.doneOn(now).count
        let due = captures.dueToday(now).filter { $0.status == .open }.count
        return VStack {
            HStack(alignment: .top) {
                Subdial(value: "\(oks)", label: "OKs", tint: oks > 0 ? Palette.Block.approval : Palette.faint) { go(.noda) }
                Spacer()
                Subdial(value: "\(replies)", label: "Replies", tint: replies > 0 ? Palette.Block.home : Palette.faint) { go(.noda) }
            }
            Spacer()
            HStack(alignment: .bottom) {
                Subdial(value: "\(done)", label: "Done", tint: Palette.Block.task,
                        fraction: done + due > 0 ? Double(done) / Double(done + due) : nil, action: nil)
                Spacer()
                Subdial(value: "\(vault.unread)", label: "Vault", tint: vault.unread > 0 ? Palette.accent : Palette.faint) { go(.vault) }
            }
        }
        .padding(.horizontal, Space.m)
        .opacity(offset == 0 ? 1 : 0)       // these count today; other days hide them
        .allowsHitTesting(offset == 0)
    }

    private func go(_ tab: AppTab) { dismiss(); openTab(tab) }

    private func summary(brief: Brief, day: Date, now: Date) -> some View {
        let booked = brief.timed.reduce(0) { sum, l in
            guard let a = l.time else { return sum }
            return sum + Int(((l.end ?? a.addingTimeInterval(1800)).timeIntervalSince(a)) / 60)
        }
        let free = brief.freeMinutes(on: day, from: offset == 0 ? now : nil)
        return HStack(spacing: 0) {
            fact("calendar", "Booked", Fmt.duration(booked * 60))
            fact("circle.dashed", offset == 0 ? "Free now on" : "Free", Fmt.duration(free * 60))
            fact("calendar.badge.clock", "Events", "\(brief.plan.filter { $0.kind == .event }.count)")
            fact(Icon.checkCircle, "Tasks", "\(brief.plan.filter { $0.kind == .task }.count)")
        }
        .padding(.vertical, Space.s)
        .background(RoundedRectangle(cornerRadius: Radius.row + 2, style: .continuous).fill(Palette.screen))
    }

    private func fact(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(.caption)).foregroundColor(Palette.accent)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.system(.caption2)).foregroundColor(Palette.faint).lineLimit(1)
                Text(value).font(TypeScale.caption).monospacedDigit().foregroundColor(Palette.text)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// A recessed watch-style readout in a corner of the dial.
struct Subdial: View {
    let value: String
    let label: String
    var tint: Color = Palette.faint
    var fraction: Double? = nil
    var action: (() -> Void)?

    var body: some View {
        Button { Haptics.tap(); action?() } label: {
            VStack(spacing: 3) {
                ZStack {
                    Circle().fill(Palette.shell)
                    Circle().stroke(Palette.line, lineWidth: 2)
                    if let fraction {
                        Circle().trim(from: 0, to: fraction)
                            .stroke(fraction >= 1 ? Palette.ok : tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Text(value).font(.system(.callout, weight: .semibold)).monospacedDigit().foregroundColor(Palette.text)
                }
                .frame(width: 42, height: 42)
                Text(label.uppercased()).font(.system(size: 9, weight: .semibold)).kerning(1.2).foregroundColor(tint)
            }
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// The face itself, drawn in one Canvas: ticks, hour labels, block arcs (split into lanes where they overlap)
/// and the now-hand.
struct DialFace: View {
    let lines: [Brief.Line]
    let day: Date
    let now: Date?

    private struct Arc { let start: Double; let end: Double; let color: Color; let past: Bool; let lane: Int }

    var body: some View {
        let arcs = layout()
        let lanes = max(1, (arcs.map(\.lane).max() ?? 0) + 1)
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let R = min(size.width, size.height) / 2
            let rimOut = R * 0.86, rimIn = R * 0.80
            let ringOut = R * 0.78, ringIn = R * 0.62

            // Track for the blocks.
            var track = Path()
            track.addArc(center: c, radius: (ringOut + ringIn) / 2, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            ctx.stroke(track, with: .color(Palette.screen), lineWidth: ringOut - ringIn)

            // Ticks every 15 minutes, longer on the hour, labels every 3 hours.
            for i in 0..<96 {
                let hour = i % 4 == 0
                let a = Double(i) / 96
                let inner = hour ? rimIn : rimOut - (rimOut - rimIn) * 0.45
                var p = Path()
                p.move(to: point(c, inner, a)); p.addLine(to: point(c, rimOut, a))
                ctx.stroke(p, with: .color(hour ? Palette.textDim.opacity(0.7) : Palette.line), lineWidth: hour ? 1.5 : 1)
                if hour && (i / 4) % 3 == 0 {
                    let h = i / 4
                    let label = h == 0 ? "12 AM" : h == 12 ? "12 PM" : h < 12 ? "\(h) AM" : "\(h - 12) PM"
                    ctx.draw(Text(label).font(.system(size: max(9, R * 0.05), weight: .medium)).foregroundColor(Palette.faint),
                             at: point(c, R * 0.94, a))
                }
            }

            // Blocks.
            let laneW = (ringOut - ringIn) / CGFloat(lanes)
            for arc in arcs {
                let outer = ringOut - CGFloat(arc.lane) * laneW
                let mid = outer - laneW / 2
                var p = Path()
                p.addArc(center: c, radius: mid, startAngle: angle(arc.start), endAngle: angle(max(arc.end, arc.start + 0.004)),
                         clockwise: false)
                ctx.stroke(p, with: .color(arc.color.opacity(arc.past ? 0.28 : 0.6)), style: StrokeStyle(lineWidth: laneW - 2, lineCap: .butt))
                var rim = Path()
                rim.addArc(center: c, radius: outer - 1, startAngle: angle(arc.start), endAngle: angle(max(arc.end, arc.start + 0.004)),
                           clockwise: false)
                ctx.stroke(rim, with: .color(arc.color.opacity(arc.past ? 0.45 : 1)), lineWidth: 2)
            }

            // Now.
            if let now {
                let a = fraction(now)
                var hand = Path()
                hand.move(to: point(c, ringIn * 0.92, a)); hand.addLine(to: point(c, rimOut, a))
                ctx.stroke(hand, with: .color(Palette.now), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                let dot = point(c, ringOut, a)
                ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 4, y: dot.y - 4, width: 8, height: 8)), with: .color(Palette.now))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    // Angles: 0 is midnight at the top, going clockwise.
    private func fraction(_ d: Date) -> Double {
        min(max(d.timeIntervalSince(Calendar.current.startOfDay(for: day)) / 86400, 0), 1)
    }
    private func angle(_ f: Double) -> Angle { .radians(f * 2 * .pi - .pi / 2) }
    private func point(_ c: CGPoint, _ r: CGFloat, _ f: Double) -> CGPoint {
        let t = f * 2 * .pi
        return CGPoint(x: c.x + r * CGFloat(sin(t)), y: c.y - r * CGFloat(cos(t)))
    }

    private func layout() -> [Arc] {
        var laneEnds: [Double] = []
        var out: [Arc] = []
        let sorted = lines.compactMap { l -> (Brief.Line, Date, Date)? in
            guard let a = l.time else { return nil }
            return (l, a, l.end ?? a.addingTimeInterval(1800))
        }.sorted { $0.1 < $1.1 }
        for (l, a, b) in sorted {
            let s = fraction(a), e = fraction(b)
            guard e > s else { continue }
            let lane = laneEnds.firstIndex(where: { $0 <= s }) ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(e) } else { laneEnds[lane] = e }
            out.append(Arc(start: s, end: e, color: PlanStyle.color(l.source),
                           past: now.map { b < $0 } ?? false, lane: min(lane, 2)))
        }
        return out
    }

    private var accessibilitySummary: String {
        if lines.isEmpty { return "Day dial, nothing scheduled" }
        let items = lines.prefix(8).compactMap { l -> String? in
            guard let t = l.time else { return nil }
            return "\(l.title), \(Fmt.range(t, l.end))"
        }
        return "Day dial. " + items.joined(separator: "; ")
    }
}
