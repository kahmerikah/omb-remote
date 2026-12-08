import Foundation
import TrustKit

/// The morning brief, built from what's already on the phone. One screen, and the 7:00 notification.
@MainActor
struct Brief {
    struct Line: Identifiable, Hashable {
        enum Kind { case event, task, approval, alert }
        let id: String
        let kind: Kind
        let time: Date?
        let allDay: Bool
        let title: String
        let detail: String?
    }

    var plan: [Line] = []            // fixed events and dated captures, in time order
    var topTasks: [CaptureItem] = []
    var firstTask: CaptureItem?        // chosen in last night's wrap-up
    var overdue: [CaptureItem] = []
    var approvals = 0
    var unsorted = 0
    var alerts: [String] = []        // failed or stale automations, things that need a look
    var vaultUnread = 0

    static func build(model: AppModel?, calendar: CalendarReader, captures: CaptureStore, now: Date = Date()) -> Brief {
        var b = Brief()
        let events = Calendar.current.isDateInToday(now) ? calendar.today : calendar.events(on: now)
        var lines: [Line] = events.map {
            Line(id: "cal.\($0.id)", kind: .event, time: $0.start, allDay: $0.allDay, title: $0.title,
                 detail: $0.location?.isEmpty == false ? $0.location : nil)
        }
        for e in model?.home.events ?? [] {
            guard let d = e.date, Calendar.current.isDate(d, inSameDayAs: now) else { continue }
            if lines.contains(where: { $0.title == e.title && $0.time.map { abs($0.timeIntervalSince(d)) < 60 } == true }) { continue }
            lines.append(Line(id: "hub.\(e.id)", kind: .event, time: d, allDay: false, title: e.title, detail: e.location))
        }
        for s in model?.bookings.on(now).filter(\.isOpen) ?? [] {
            lines.append(Line(id: "book.\(s.id)", kind: .event, time: s.startDate, allDay: false,
                              title: "\(s.title): \(s.name)", detail: s.status == "pending" ? "Not confirmed yet" : nil))
        }
        for c in captures.dueToday(now) {
            lines.append(Line(id: "cap.\(c.id)", kind: .task, time: c.hasTime ? c.due : nil, allDay: !c.hasTime,
                              title: c.text, detail: c.durationMinutes.map { Fmt.duration($0 * 60) }))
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
        b.alerts = Notifier.shared.runs.filter { $0.needsAttention(now: now) }.map { run in
            run.ok ? "\(run.title) hasn't updated since \(Fmt.ago(run.lastOK, now: now))" : "\(run.title) failed last time"
        }
        return b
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
        out.append(summary)
        if let task = firstTask ?? topTasks.first { out.append("Start with: \(task.text)") }
        if !overdue.isEmpty { out.append(overdue.count == 1 ? "1 overdue item" : "\(overdue.count) overdue items") }
        out += alerts.prefix(2)
        return out
    }
}
