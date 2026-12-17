import Foundation
import TrustKit

/// Does what a PhoneIntent asks, and says what it did in one sentence.
@MainActor
enum PhoneActions {
    static func run(_ intent: PhoneIntent) async -> String {
        switch intent {
        case let .calendarEvent(title, start, hasTime, minutes):
            let when = hasTime
                ? start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
                : start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + ", all day"
            if let e = await CalendarReader.shared.add(title: title, start: start, hasTime: hasTime, minutes: minutes) {
                let length = hasTime ? " for \(Fmt.duration(minutes * 60))" : ""
                return "Added “\(e.title)” to your \(e.calendar) calendar: \(when)\(length)."
            }
            // No calendar access: keep it as a dated task so it still shows on Glance.
            CaptureStore.shared.addTask(title, due: start, hasTime: hasTime, minutes: hasTime ? minutes : nil, source: "noda")
            return "I can't reach your calendar (turn on Full Access for NODA in Settings → Privacy → Calendars), so I saved “\(title)” as a task for \(when)."
        case let .todo(text):
            let item = CaptureStore.shared.add(text, kind: .task, source: "noda")
            let due = item?.due.map { " for " + $0.formatted(date: .abbreviated, time: item?.hasTime == true ? .shortened : .omitted) } ?? ""
            return "Added “\(item?.text ?? text)” to your to-do list\(due)."
        }
    }
}
