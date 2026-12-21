import SwiftUI
import TrustKit

/// The month at a glance: weekday header, a grid of days, a dot under any day with something on it, today ringed
/// in orange and the chosen day filled blue. Arrows (or a sideways swipe) change month.
struct MonthCalendar: View {
    @Binding var selected: Date
    /// First day of the month on show; nil follows the chosen day.
    @Binding var month: Date?
    let now: Date
    let busy: Set<String>

    private var cal: Calendar { Calendar.current }
    private var shown: Date { cal.dateInterval(of: .month, for: month ?? selected)?.start ?? selected }

    var body: some View {
        let days = gridDays()
        VStack(spacing: Space.s) {
            HStack {
                Text(shown.formatted(.dateTime.month(.wide).year()))
                    .font(.system(.headline, design: .serif)).foregroundColor(Palette.text)
                Spacer()
                step(Icon.left, "Previous month", -1)
                step(Icon.right, "Next month", 1)
            }
            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.system(.caption2, weight: .semibold)).foregroundColor(Palette.faint)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(days, id: \.self) { d in dayCell(d) }
            }
        }
        .padding(Space.m + 2)
        .background(RoundedRectangle(cornerRadius: Glass.stack, style: .continuous).fill(Palette.screen))
        .overlay(RoundedRectangle(cornerRadius: Glass.stack, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.08)],
                                         startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .gesture(DragGesture(minimumDistance: 30).onEnded { g in
            guard abs(g.translation.width) > abs(g.translation.height) else { return }
            move(g.translation.width < 0 ? 1 : -1)
        })
    }

    private func dayCell(_ d: Date) -> some View {
        let inMonth = cal.isDate(d, equalTo: shown, toGranularity: .month)
        let isSel = cal.isDate(d, inSameDayAs: selected)
        let isToday = cal.isDate(d, inSameDayAs: now)
        let hasItems = busy.contains(CaptureStore.key(d))
        return Button { Haptics.tap(); selected = d; if !inMonth { month = cal.dateInterval(of: .month, for: d)?.start } } label: {
            VStack(spacing: 2) {
                Text("\(cal.component(.day, from: d))")
                    .font(.system(.subheadline, weight: isSel || isToday ? .bold : .regular)).monospacedDigit()
                    .foregroundColor(isSel ? Palette.shell : isToday ? Palette.now : inMonth ? Palette.text : Palette.faint.opacity(0.6))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(isSel ? Palette.accent : Color.clear))
                    .overlay(Circle().stroke(isToday && !isSel ? Palette.now : Color.clear, lineWidth: 1.5))
                Circle().fill(hasItems ? (isSel ? Palette.accent : Palette.Block.calendar) : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(.dateTime.weekday(.wide).month(.wide).day()) + (hasItems ? ", has events" : ""))
        .accessibilityAddTraits(isSel ? .isSelected : [])
    }

    private func step(_ icon: String, _ label: String, _ by: Int) -> some View {
        Button { move(by) } label: {
            Image(systemName: icon).font(.system(.footnote, weight: .semibold)).foregroundColor(Palette.textDim)
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func move(_ by: Int) {
        Haptics.tap()
        withAnimation(Motion.enter) { month = cal.date(byAdding: .month, value: by, to: shown) }
    }

    private var weekdaySymbols: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    /// Whole weeks covering the month (5 or 6 rows).
    private func gridDays() -> [Date] {
        let start = shown
        let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: start)?.count ?? 30
        let cells = Int(ceil(Double(lead + count) / 7)) * 7
        let first = cal.date(byAdding: .day, value: -lead, to: start)!
        return (0..<cells).map { cal.date(byAdding: .day, value: $0, to: first)! }
    }
}

/// The to-do list: a box to add one, then what's open (overdue first, then today, then later, then undated),
/// and what you ticked off today.
struct TodoList: View {
    @ObservedObject var captures: CaptureStore
    let now: Date
    let openItem: (UUID) -> Void
    @SceneStorage("draft.todo") private var draft = ""
    @State private var showAll = false
    @FocusState private var focused: Bool

    var body: some View {
        let open = todos
        let done = captures.doneOn(now)
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text("To-do").font(TypeScale.title).foregroundColor(Palette.textDim).accessibilityAddTraits(.isHeader)
                if !open.isEmpty {
                    Text("\(open.count)").font(TypeScale.caption).monospacedDigit().foregroundColor(Palette.faint)
                }
                Spacer()
            }
            HStack(spacing: Space.s) {
                Image(systemName: Icon.add).font(.system(.footnote, weight: .semibold)).foregroundColor(Palette.accent)
                TextField("Add a to-do (\"call bank Friday 2pm\")", text: $draft)
                    .focused($focused)
                    .font(TypeScale.body).foregroundColor(Palette.text)
                    .submitLabel(.done)
                    .onSubmit(add)
                if !draft.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Add", action: add).font(TypeScale.title).foregroundColor(Palette.accent)
                }
            }
            .padding(.horizontal, Space.m).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Glass.tile, style: .continuous).fill(Palette.panel))

            if open.isEmpty && done.isEmpty {
                Text("Nothing to do. Add one above, or ask Noda.").font(TypeScale.body).foregroundColor(Palette.faint)
                    .padding(.vertical, Space.s)
            }
            ForEach(showAll ? open : Array(open.prefix(8))) { item in
                CaptureRow(item: item, onToggle: { captures.setDone(item.id, true) }, onOpen: { openItem(item.id) })
            }
            if open.count > 8 {
                Button(showAll ? "Show fewer" : "Show all \(open.count)") { showAll.toggle() }
                    .font(TypeScale.body).foregroundColor(Palette.accent).frame(minHeight: 44)
            }
            ForEach(done.prefix(5)) { item in
                CaptureRow(item: item, onToggle: { captures.setDone(item.id, false) }, onOpen: { openItem(item.id) })
            }
        }
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Haptics.success()
        captures.add(t, kind: .task, source: "typed")
        draft = ""
    }

    /// Open tasks and unsorted captures, overdue first, then by date, undated last (oldest first).
    private var todos: [CaptureItem] {
        let today = Calendar.current.startOfDay(for: now)
        return captures.items.filter { $0.status == .open && ($0.kind == .task || $0.kind == .inbox) }
            .sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.createdAt < b.createdAt
                }
            }
            .filter { $0.due.map { $0 < today.addingTimeInterval(86400 * 60) } ?? true }
    }
}
