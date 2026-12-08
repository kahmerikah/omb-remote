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
