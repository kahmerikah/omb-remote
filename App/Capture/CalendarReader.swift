import EventKit
import Foundation

/// Today's events from the calendars on this iPhone (iCloud, Google, Exchange, whatever iOS has). Read-only:
/// NODA never writes to your calendar without a proposal you approve (Phase 3).
@MainActor
final class CalendarReader: ObservableObject {
    struct Event: Identifiable, Hashable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let location: String?
        let calendar: String
    }

    @Published private(set) var today: [Event] = []
    @Published private(set) var access: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    private let store = EKEventStore()
    static let shared = CalendarReader()

    var allowed: Bool { access == .fullAccess }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        access = EKEventStore.authorizationStatus(for: .event)
        reload()
    }

    func reload(day: Date = Date()) {
        access = EKEventStore.authorizationStatus(for: .event)
        today = events(on: day)
    }

    /// Puts an event on the iPhone's default calendar. You asked for it in words, so it runs without a prompt;
    /// returns nil when calendar access is off or saving failed.
    func add(title: String, start: Date, hasTime: Bool, minutes: Int) async -> Event? {
        if access == .notDetermined { await requestAccess() }
        guard allowed, let cal = store.defaultCalendarForNewEvents else { return nil }
        let e = EKEvent(eventStore: store)
        e.calendar = cal
        e.title = title
        e.isAllDay = !hasTime
        e.startDate = hasTime ? start : Calendar.current.startOfDay(for: start)
        e.endDate = hasTime ? start.addingTimeInterval(Double(max(minutes, 5)) * 60)
                            : Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: start))!
        do { try store.save(e, span: .thisEvent, commit: true) } catch { return nil }
        reload()
        return Event(id: e.eventIdentifier ?? UUID().uuidString, title: title, start: e.startDate, end: e.endDate,
                     allDay: e.isAllDay, location: nil, calendar: cal.title)
    }

    /// Takes back an event this app just added (the Undo on Noda's reply).
    func remove(id: String) -> Bool {
        guard allowed, let e = store.event(withIdentifier: id) else { return false }
        do { try store.remove(e, span: .thisEvent, commit: true) } catch { return false }
        reload()
        return true
    }

    /// Days in a range that have at least one event, for the dots on the month calendar.
    func busyDays(from start: Date, days: Int) -> Set<String> {
        guard allowed, days > 0 else { return [] }
        let end = Calendar.current.date(byAdding: .day, value: days, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        var out = Set<String>()
        for e in store.events(matching: pred) where e.status != .canceled {
            var d = Calendar.current.startOfDay(for: max(e.startDate, start))
            let last = min(e.endDate.addingTimeInterval(-1), end)
            while d <= last { out.insert(CaptureStore.key(d)); d = Calendar.current.date(byAdding: .day, value: 1, to: d)! }
        }
        return out
    }

    /// Any day's events (the morning notification is scheduled the evening before).
    func events(on day: Date) -> [Event] {
        guard allowed else { return [] }
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: pred)
            .filter { $0.status != .canceled }
            .map { Event(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Busy", start: $0.startDate,
                         end: $0.endDate, allDay: $0.isAllDay, location: $0.location, calendar: $0.calendar.title) }
            .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }
}
