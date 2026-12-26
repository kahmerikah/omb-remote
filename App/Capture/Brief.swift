import Foundation
import TrustKit

/// The morning brief, built from what's already on the phone. One screen, and the 7:00 notification.
@MainActor
struct Brief {
    struct Line: Identifiable, Hashable {
        enum Kind { case event, task, approval, alert }
        /// Where it came from: sets the block colour and the #tag.
        enum Source: String { case calendar, home, booking, task }
        let id: String
        let kind: Kind
        let time: Date?
        let allDay: Bool
        let title: String
        let detail: String?
        var end: Date? = nil
        var source: Source = .calendar
    }

    var plan: [Line] = []            // fixed events and dated captures, in time order
    var topTasks: [CaptureItem] = []
    var firstTask: CaptureItem?        // chosen in last night's wrap-up
    var overdue: [CaptureItem] = []
    var approvals = 0
    var unsorted = 0
    var alerts: [String] = []        // failed or stale automations, things that need a look
    var vaultUnread = 0
    var fitness: String?             // the first meal and the workout

    static func build(model: AppModel?, calendar: CalendarReader, captures: CaptureStore, now: Date = Date()) -> Brief {
        var b = Brief()
        let events = Calendar.current.isDateInToday(now) ? calendar.today : calendar.events(on: now)
        var lines: [Line] = events.map {
            Line(id: "cal.\($0.id)", kind: .event, time: $0.start, allDay: $0.allDay, title: $0.title,
                 detail: $0.location?.isEmpty == false ? $0.location : nil, end: $0.end, source: .calendar)
        }
        for e in model?.home.events ?? [] {
            guard let d = e.date, Calendar.current.isDate(d, inSameDayAs: now) else { continue }
            if lines.contains(where: { $0.title == e.title && $0.time.map { abs($0.timeIntervalSince(d)) < 60 } == true }) { continue }
            lines.append(Line(id: "hub.\(e.id)", kind: .event, time: d, allDay: e.allDay ?? false, title: e.title,
                              detail: e.location, end: d.addingTimeInterval(3600), source: .home))
        }
        for s in model?.bookings.on(now).filter(\.isOpen) ?? [] {
            lines.append(Line(id: "book.\(s.id)", kind: .event, time: s.startDate, allDay: false,
                              title: "\(s.title): \(s.name)", detail: s.status == "pending" ? "Not confirmed yet" : nil,
                              end: s.endDate, source: .booking))
        }
        for c in captures.dueToday(now) {
            lines.append(Line(id: "cap.\(c.id)", kind: .task, time: c.hasTime ? c.due : nil, allDay: !c.hasTime,
                              title: c.text, detail: c.durationMinutes.map { Fmt.duration($0 * 60) },
                              end: c.hasTime ? c.due.map { $0.addingTimeInterval(Double(c.durationMinutes ?? 30) * 60) } : nil,
                              source: .task))
        }
        b.plan = lines.sorted { a, b in
            switch (a.time, b.time) {
            case let (x?, y?): return (a.allDay ? 0 : 1, x) < (b.allDay ? 0 : 1, y)
            case (nil, _?): return true
            case (_?, nil): return false
            default: return a.title < b.title
            }
        }
        // Last night's wrap-up picked a first task: it leads.
        var top = captures.openUndated
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now
        if let id = captures.day(yesterday).firstTaskTomorrow,
           let first = captures.items.first(where: { $0.id == id && $0.status == .open }) {
            b.firstTask = first
            top.removeAll { $0.id == id }
            if !first.isDue(on: now) { top.insert(first, at: 0) }
        }
        b.topTasks = Array(top.prefix(3))
        b.overdue = captures.overdue(now).filter { $0.id != b.firstTask?.id }
        b.approvals = model?.actions.proposals.filter { !$0.remindOnly }.count ?? 0
        b.unsorted = captures.unsorted.count
        b.vaultUnread = model?.vault.unread ?? 0
        b.fitness = model?.fitness.briefLine(on: now)
        b.alerts = Notifier.shared.runs.filter { $0.needsAttention(now: now) }.map { run in
            run.ok ? "\(run.title) hasn't updated since \(Fmt.ago(run.lastOK, now: now))" : "\(run.title) failed last time"
        }
        return b
    }

    /// Timed blocks only (what goes on the dial and counts against free time).
    var timed: [Line] { plan.filter { !$0.allDay && $0.time != nil } }

    /// Minutes of the waking day (7:00 to 22:00) not covered by a timed block.
    func freeMinutes(on day: Date, from: Date? = nil) -> Int {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        var lo = start.addingTimeInterval(7 * 3600)
        let hi = start.addingTimeInterval(22 * 3600)
        if let from, from > lo { lo = from }
        guard hi > lo else { return 0 }
        let spans = timed.compactMap { l -> (Date, Date)? in
            guard let a = l.time else { return nil }
            let b = l.end ?? a.addingTimeInterval(1800)
            return (max(a, lo), min(b, hi))
        }.filter { $0.0 < $0.1 }.sorted { $0.0 < $1.0 }
        var busy: TimeInterval = 0
        var cursor = lo
        for (a, b) in spans where b > cursor {
            busy += b.timeIntervalSince(max(a, cursor))
            cursor = b
        }
        return max(0, Int((hi.timeIntervalSince(lo) - busy) / 60))
    }

    /// What's running now, else the next thing coming up today.
    func current(now: Date = Date()) -> Line? {
        let t = timed
        if let running = t.last(where: { ($0.time ?? now) <= now && ($0.end ?? $0.time!.addingTimeInterval(1800)) > now }) {
            return running
        }
        return t.first(where: { ($0.time ?? now) > now })
    }

    /// "3 events · 2 tasks · 1 to approve"
    var summary: String {
        var parts: [String] = []
        let events = plan.filter { $0.kind == .event }.count
        let tasks = plan.filter { $0.kind == .task }.count + topTasks.count
        parts.append(events == 1 ? "1 event" : "\(events) events")
        if tasks > 0 { parts.append(tasks == 1 ? "1 task" : "\(tasks) tasks") }
        if approvals > 0 { parts.append("\(approvals) to approve") }
        return parts.joined(separator: " · ")
    }

    /// The body of the morning notification: a few lines, most important first.
    var notificationLines: [String] {
        var out: [String] = []
        if approvals > 0 { out.append(approvals == 1 ? "1 thing waiting for your OK" : "\(approvals) things waiting for your OK") }
        if let first = plan.first(where: { $0.time != nil && !$0.allDay }), let t = first.time {
            out.append("First: \(first.title) at \(t.formatted(date: .omitted, time: .shortened))")
        }
        if let fitness { out.append(fitness) }
        out.append(summary)
        if let task = firstTask ?? topTasks.first { out.append("Start with: \(task.text)") }
        if !overdue.isEmpty { out.append(overdue.count == 1 ? "1 overdue item" : "\(overdue.count) overdue items") }
        out += alerts.prefix(2)
        return out
    }
}
