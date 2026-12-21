import SwiftUI
import TrustKit

/// The Planner: one paper page per day, laid out like a pocket day planner. A big date and the week across the
/// top; the hours down the left on graph paper with the day's events drawn in like highlighter; the day's to-dos
/// and a free-writing memo on the right. Swipe sideways to turn the page.
struct PlannerScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var captures: CaptureStore
    @ObservedObject var calendar: CalendarReader
    let capture: () -> Void
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var turn: Edge = .trailing

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            ScrollView {
                PlannerPage(day: day, now: ctx.date, captures: captures, calendar: calendar,
                            brief: Brief.build(model: model, calendar: calendar, captures: captures,
                                               now: Calendar.current.isDate(day, inSameDayAs: ctx.date) ? ctx.date
                                                    : day.addingTimeInterval(12 * 3600)),
                            go: go)
                    .id(day)
                    .transition(.asymmetric(insertion: .move(edge: turn).combined(with: .opacity),
                                            removal: .opacity))
                    .padding(.horizontal, Space.m)
                    .padding(.top, Space.s)
                    .padding(.bottom, 80)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button { Haptics.tap(); capture() } label: {
                Image(systemName: Icon.add).font(.system(.title3, weight: .bold)).foregroundColor(.white)
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(PlannerInk.red))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quick capture")
            .padding(.trailing, Space.l).padding(.bottom, Space.l)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { g in
            guard abs(g.translation.width) > abs(g.translation.height) * 1.5 else { return }
            go(g.translation.width < 0 ? 1 : -1)
        })
        .onAppear { calendar.reload() }
    }

    private func go(_ by: Int) {
        Haptics.tap()
        turn = by > 0 ? .trailing : .leading
        withAnimation(Motion.enter) {
            day = by == 0 ? Calendar.current.startOfDay(for: Date())
                          : Calendar.current.date(byAdding: .day, value: by, to: day)!
        }
    }
}

/// Planner colours: cream paper, a faint blue grid, dark ink, and a red for Sundays and today, like a printed
/// pocket planner. Readable on their own, so the page doesn't depend on the glass behind it.
enum PlannerInk {
    static let paper = Color(l: 0.965, c: 0.018, h: 90)
    static let grid  = Color(l: 0.780, c: 0.050, h: 230).opacity(0.35)
    static let gridStrong = Color(l: 0.700, c: 0.060, h: 230).opacity(0.55)
    static let ink   = Color(l: 0.270, c: 0.020, h: 260)
    static let pencil = Color(l: 0.500, c: 0.020, h: 260)
    static let red   = Color(l: 0.600, c: 0.190, h: 25)
    static let blue  = Color(l: 0.520, c: 0.150, h: 255)
}

/// Graph paper: a square grid with every fourth line a touch stronger.
struct GraphPaper: View {
    var cell: CGFloat = 11
    var body: some View {
        Canvas { ctx, size in
            var thin = Path(), strong = Path()
            var i = 0
            var x: CGFloat = 0
            while x <= size.width {
                let r = CGRect(x: x, y: 0, width: 0.5, height: size.height)
                if i % 4 == 0 { strong.addRect(r) } else { thin.addRect(r) }
                x += cell; i += 1
            }
            i = 0
            var y: CGFloat = 0
            while y <= size.height {
                let r = CGRect(x: 0, y: y, width: size.width, height: 0.5)
                if i % 4 == 0 { strong.addRect(r) } else { thin.addRect(r) }
                y += cell; i += 1
            }
            ctx.fill(thin, with: .color(PlannerInk.grid))
            ctx.fill(strong, with: .color(PlannerInk.gridStrong))
        }
        .accessibilityHidden(true)
    }
}

struct PlannerPage: View {
    let day: Date
    let now: Date
    @ObservedObject var captures: CaptureStore
    @ObservedObject var calendar: CalendarReader
    let brief: Brief
    let go: (Int) -> Void
    @State private var memo = ""
    @State private var newTodo = ""
    @State private var openItem: UUID?
    @FocusState private var memoFocused: Bool

    private var cal: Calendar { Calendar.current }
    private var isToday: Bool { cal.isDate(day, inSameDayAs: now) }
    private let hourHeight: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            weekStrip.padding(.top, Space.s)
            Rectangle().fill(PlannerInk.ink.opacity(0.7)).frame(height: 1.5).padding(.vertical, Space.s)
            allDay
            HStack(alignment: .top, spacing: Space.m) {
                timeline.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: Space.l) {
                    todos
                    memoBox
                }
                .frame(width: 150)
            }
            footer.padding(.top, Space.m)
        }
        .padding(Space.m + 2)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(PlannerInk.paper)
                GraphPaper().clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).opacity(0.55)
            }
        )
        .environment(\.colorScheme, .light)
        .onAppear { memo = captures.day(day).memo ?? "" }
        .onChange(of: memoFocused) { f in if !f { saveMemo() } }
        .onDisappear { saveMemo() }
        .sheet(item: Binding(get: { openItem.map(IDBox.init) }, set: { openItem = $0?.id })) {
            CaptureDetailSheet(store: captures, id: $0.id)
        }
    }

    // MARK: top

    private var header: some View {
        let sunday = cal.component(.weekday, from: day) == 1
        return HStack(alignment: .lastTextBaseline, spacing: Space.m) {
            Text(day.formatted(.dateTime.day()))
                .font(.system(size: 64, weight: .regular, design: .serif)).monospacedDigit()
                .foregroundColor(sunday || isToday ? PlannerInk.red : PlannerInk.ink)
            VStack(alignment: .leading, spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.wide)).uppercased())
                    .font(.system(.subheadline, weight: .bold)).kerning(1.5)
                    .foregroundColor(sunday ? PlannerInk.red : PlannerInk.ink)
                Text(day.formatted(.dateTime.month(.wide).year()))
                    .font(.system(.footnote, design: .serif)).foregroundColor(PlannerInk.pencil)
                Text(dayOfYear).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundColor(PlannerInk.pencil)
            }
            Spacer()
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    pageButton("chevron.left", "Previous day") { go(-1) }
                    pageButton("chevron.right", "Next day") { go(1) }
                }
                if !isToday {
                    Button("Today") { go(0) }.font(.system(.caption, weight: .semibold)).foregroundColor(PlannerInk.red)
                        .frame(minHeight: 28)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var dayOfYear: String {
        let n = cal.ordinality(of: .day, in: .year, for: day) ?? 0
        let total = cal.range(of: .day, in: .year, for: day)?.count ?? 365
        return "Day \(n) · \(total - n) to go"
    }

    private func pageButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(.callout, weight: .semibold)).foregroundColor(PlannerInk.ink)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private var weekStrip: some View {
        let start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i, to: start)!
                let sel = cal.isDate(d, inSameDayAs: day)
                let sunday = cal.component(.weekday, from: d) == 1
                Button {
                    let delta = cal.dateComponents([.day], from: day, to: d).day ?? 0
                    if delta != 0 { go(delta) }
                } label: {
                    VStack(spacing: 1) {
                        Text(d.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 10, weight: .semibold)).foregroundColor(sunday ? PlannerInk.red : PlannerInk.pencil)
                        Text(d.formatted(.dateTime.day())).font(.system(.callout, weight: sel ? .bold : .regular)).monospacedDigit()
                            .foregroundColor(sel ? .white : (cal.isDate(d, inSameDayAs: now) ? PlannerInk.red : PlannerInk.ink))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(sel ? PlannerInk.ink : Color.clear))
                            .overlay(Circle().stroke(cal.isDate(d, inSameDayAs: now) && !sel ? PlannerInk.red : Color.clear))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.formatted(.dateTime.weekday(.wide).day()))
                .accessibilityAddTraits(sel ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var allDay: some View {
        let items = brief.plan.filter { $0.allDay || $0.time == nil }.filter { $0.kind != .task }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { l in
                    HStack(spacing: 6) {
                        Text("ALL DAY").font(.system(size: 9, weight: .bold)).kerning(1).foregroundColor(PlannerInk.pencil)
                        Text(l.title).font(.system(.footnote, weight: .semibold)).foregroundColor(PlannerInk.ink).lineLimit(1)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 4).fill(PlanStyle.color(l.source).opacity(0.35)))
                }
            }
            .padding(.bottom, Space.s)
        }
    }

    // MARK: the hours

    private var range: ClosedRange<Int> {
        let starts = brief.timed.compactMap { $0.time }.filter { cal.isDate($0, inSameDayAs: day) }
            .map { cal.component(.hour, from: $0) }
        return min(6, starts.min() ?? 6)...23
    }

    private var timeline: some View {
        let hours = Array(range)
        let first = hours.first ?? 6
        let height = CGFloat(hours.count) * hourHeight
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(hours, id: \.self) { h in
                    HStack(alignment: .top, spacing: 4) {
                        Text(h == 12 ? "12" : "\(h % 12 == 0 ? 12 : h % 12)")
                            .font(.system(.callout, design: .serif)).monospacedDigit()
                            .foregroundColor(h >= 12 && h < 13 ? PlannerInk.red : PlannerInk.ink)
                            .frame(width: 22, alignment: .trailing)
                        Text(h < 12 ? "am" : "pm").font(.system(size: 8, weight: .medium)).foregroundColor(PlannerInk.pencil)
                            .padding(.top, 3)
                        Spacer(minLength: 0)
                    }
                    .frame(height: hourHeight, alignment: .top)
                    .overlay(alignment: .top) {
                        Rectangle().fill(PlannerInk.ink.opacity(0.25)).frame(height: 0.75).padding(.leading, 40)
                    }
                    .overlay(alignment: .center) {
                        Rectangle().fill(PlannerInk.ink.opacity(0.10)).frame(height: 0.5).padding(.leading, 40)
                    }
                }
            }
            GeometryReader { geo in
                let placed = laidOut(first: first)
                let lanes = CGFloat(max(1, placed.map(\.lanes).max() ?? 1))
                let w = (geo.size.width - 42) / lanes
                ForEach(placed) { p in
                    block(p.line, height: p.height)
                        .frame(width: w - 2, height: p.height)
                        .offset(x: 42 + CGFloat(p.lane) * w, y: p.top)
                }
            }
            if isToday {
                let y = offset(for: now, first: first)
                if y >= 0 && y <= height {
                    HStack(spacing: 0) {
                        Circle().fill(PlannerInk.red).frame(width: 7, height: 7)
                        Rectangle().fill(PlannerInk.red).frame(height: 1.5)
                    }
                    .padding(.leading, 36)
                    .offset(y: y - 3.5)
                    .accessibilityLabel("Now")
                }
            }
        }
        .frame(height: height, alignment: .top)
    }

    private func offset(for d: Date, first: Int) -> CGFloat {
        let base = cal.date(bySettingHour: first, minute: 0, second: 0, of: day)!
        return CGFloat(d.timeIntervalSince(base) / 3600) * hourHeight
    }

    private struct Placed: Identifiable {
        let line: Brief.Line
        let top: CGFloat
        let height: CGFloat
        let lane: Int
        let lanes: Int
        var id: String { line.id }
    }

    /// Timed lines with their top, height and lane (overlaps sit side by side, up to three).
    private func laidOut(first: Int) -> [Placed] {
        let lines = brief.timed.filter { $0.time.map { cal.isDate($0, inSameDayAs: day) } ?? false }
            .sorted { ($0.time ?? .distantPast) < ($1.time ?? .distantPast) }
        var laneEnds: [Date] = []
        var out: [(Brief.Line, CGFloat, CGFloat, Int)] = []
        for l in lines {
            guard let a = l.time else { continue }
            let b = max(l.end ?? a.addingTimeInterval(1800), a.addingTimeInterval(900))
            let lane = laneEnds.firstIndex(where: { $0 <= a }) ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(b) } else { laneEnds[lane] = b }
            let top = max(0, offset(for: a, first: first))
            out.append((l, top, max(20, offset(for: b, first: first) - top - 1), lane))
        }
        let lanes = max(1, min(laneEnds.count, 3))
        return out.map { Placed(line: $0.0, top: $0.1, height: $0.2, lane: min($0.3, lanes - 1), lanes: lanes) }
    }

    private func block(_ l: Brief.Line, height: CGFloat) -> some View {
        let color = PlanStyle.color(l.source)
        let past = (l.end ?? l.time ?? now) < now
        return HStack(spacing: 0) {
            Rectangle().fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(l.title).font(.system(size: 12, weight: .semibold)).foregroundColor(PlannerInk.ink).lineLimit(height > 34 ? 2 : 1)
                if height > 30, let t = l.time {
                    Text(Fmt.range(t, l.end)).font(.system(size: 10)).monospacedDigit().foregroundColor(PlannerInk.pencil).lineLimit(1)
                }
            }
            .padding(.horizontal, 5).padding(.vertical, 2)
            Spacer(minLength: 0)
        }
        .frame(height: height, alignment: .top)
        .background(color.opacity(past ? 0.18 : 0.33))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityElement(children: .combine)
    }

    // MARK: the right column

    private var dayTodos: [CaptureItem] {
        var out: [CaptureItem] = isToday ? captures.overdue(now) : []
        let due: [CaptureItem] = captures.items.filter {
            $0.isDue(on: day) && ($0.status == .open || $0.status == .done) && $0.kind != .note && $0.kind != .idea
        }
        out += due.sorted { a, b in
            let x = a.status == .done ? 1 : 0, y = b.status == .done ? 1 : 0
            if x != y { return x < y }
            return (a.due ?? .distantFuture) < (b.due ?? .distantFuture)
        }
        if isToday {
            out += captures.items.filter { $0.status == .open && $0.kind == .task && $0.due == nil }.prefix(5)
        }
        return out
    }

    private var todos: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("To do")
            ForEach(dayTodos) { item in
                HStack(alignment: .top, spacing: 6) {
                    Button {
                        Haptics.tap(); captures.setDone(item.id, item.status != .done)
                    } label: {
                        Image(systemName: item.status == .done ? "checkmark.square.fill" : "square")
                            .font(.system(size: 17)).foregroundColor(item.status == .done ? PlannerInk.blue : PlannerInk.ink)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.status == .done ? "Mark not done" : "Mark done")
                    Button { openItem = item.id } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.text).font(.system(size: 13)).foregroundColor(item.status == .done ? PlannerInk.pencil : PlannerInk.ink)
                                .strikethrough(item.status == .done).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if item.isOverdue(asOf: now) {
                                Text("from \(item.due!.formatted(.dateTime.month(.abbreviated).day()))")
                                    .font(.system(size: 9, weight: .semibold)).foregroundColor(PlannerInk.red)
                            } else if item.hasTime, let d = item.due {
                                Text(d.formatted(date: .omitted, time: .shortened)).font(.system(size: 9)).foregroundColor(PlannerInk.pencil)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "square").font(.system(size: 17)).foregroundColor(PlannerInk.pencil.opacity(0.6)).frame(width: 26, height: 26)
                TextField("", text: $newTodo, prompt: Text("Add…").foregroundColor(PlannerInk.pencil))
                    .font(.system(size: 13)).foregroundColor(PlannerInk.ink)
                    .submitLabel(.done)
                    .onSubmit(addTodo)
            }
        }
    }

    private func addTodo() {
        let t = newTodo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Haptics.success()
        let p = CaptureParser.parse(t)
        captures.addTask(p.title, due: p.due ?? day, hasTime: p.due != nil && p.hasTime,
                         minutes: p.durationMinutes, source: "planner")
        newTodo = ""
    }

    private var memoBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionTitle("Memo")
            ZStack(alignment: .topLeading) {
                if memo.isEmpty && !memoFocused {
                    Text("Notes, thoughts, a line about the day…").font(.system(size: 13, design: .serif).italic())
                        .foregroundColor(PlannerInk.pencil.opacity(0.8)).padding(.top, 8).padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $memo)
                    .focused($memoFocused)
                    .font(.system(size: 14, design: .serif))
                    .foregroundColor(PlannerInk.ink)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 220)
            }
            .background(RuledLines().allowsHitTesting(false))
            if memoFocused {
                Button("Done") { memoFocused = false }.font(.system(.caption, weight: .semibold)).foregroundColor(PlannerInk.blue)
            }
        }
    }

    private func saveMemo() {
        let text = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (captures.day(day).memo ?? "") != text else { return }
        captures.updateDay(day) { $0.memo = text.isEmpty ? nil : text }
    }

    private func sectionTitle(_ t: String) -> some View {
        HStack(spacing: 6) {
            Text(t.uppercased()).font(.system(size: 10, weight: .bold)).kerning(1.5).foregroundColor(PlannerInk.ink)
            Rectangle().fill(PlannerInk.ink.opacity(0.5)).frame(height: 0.75)
        }
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: bottom

    @ViewBuilder private var footer: some View {
        let log = captures.day(day)
        let done = captures.doneOn(day).count
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                if !log.goodThings.isEmpty {
                    Text("Good things").font(.system(size: 10, weight: .bold)).kerning(1).foregroundColor(PlannerInk.pencil)
                    ForEach(log.goodThings, id: \.self) { g in
                        Text("· " + g).font(.system(size: 12, design: .serif)).foregroundColor(PlannerInk.ink)
                    }
                }
            }
            Spacer()
            Text(done == 0 ? "" : "\(done) done")
                .font(.system(size: 11, weight: .semibold, design: .serif).italic()).foregroundColor(PlannerInk.blue)
        }
    }
}

/// Horizontal ruled lines behind the memo, spaced to the text.
struct RuledLines: View {
    var spacing: CGFloat = 22
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            var y: CGFloat = 30
            while y < size.height { p.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.75)); y += spacing }
            ctx.fill(p, with: .color(PlannerInk.blue.opacity(0.28)))
        }
    }
}
