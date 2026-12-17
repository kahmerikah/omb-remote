import Foundation

/// Requests the phone handles itself instead of sending them to Noda on the hub: putting something on your
/// calendar, and adding to your to-do list. Both only touch your own data, so they run without asking.
public enum PhoneIntent: Equatable, Sendable {
    case calendarEvent(title: String, start: Date, hasTime: Bool, durationMinutes: Int)
    case todo(text: String)

    /// Reads "add dentist to my calendar tomorrow at 3pm", "put lunch with Sam on my calendar Friday noon",
    /// "schedule haircut Saturday 10am", "add milk to my to-do list", "remind me to call mom". Anything else is nil.
    public static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> PhoneIntent? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()

        // To-do list first: "add X to my to-do list", "add X to my todos", "remind me to X".
        let todoTarget = #"(?i)\s*(?:to|on|onto|in)\s+(?:my\s+|the\s+)?(?:to-?do|todo|task)(?:\s*list|s)?\b"#
        let todoVerb = #"^(?:please\s+)?(?:can you\s+|could you\s+)?(?:add|put|create|make|new)\s+"#
        if lower.range(of: todoTarget, options: .regularExpression) != nil,
           lower.range(of: todoVerb, options: .regularExpression) != nil {
            text = text.replacingOccurrences(of: todoTarget, with: " ", options: .regularExpression)
            text = strip(text, #"^(?i)\s*(?:please\s+)?(?:can you\s+|could you\s+)?(?:add|put|create|make|new)\s+(?:a\s+)?(?:to-?do|task)?\s*:?\s*"#)
            text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            return text.isEmpty ? nil : .todo(text: text)
        }
        if lower.range(of: #"^(?:please\s+)?remind me to\s+"#, options: .regularExpression) != nil {
            text = strip(text, #"^(?i)(?:please\s+)?remind me to\s+"#)
            return text.isEmpty ? nil : .todo(text: text)
        }

        // Calendar: says "calendar", or starts with "schedule" / "book a slot" / "block off".
        let calTarget = #"(?i)\s*(?:to|on|onto|in|into)\s+(?:my\s+|the\s+)?(?:google\s+|icloud\s+)?calendar\b"#
        let mentionsCalendar = lower.range(of: calTarget, options: .regularExpression) != nil
        let verb = #"^(?:please\s+)?(?:can you\s+|could you\s+|would you\s+)?(?:add|put|create|make|set up|new|schedule|block off|block out|book)\s+"#
        let startsWithVerb = lower.range(of: verb, options: .regularExpression) != nil
        let schedules = lower.range(of: #"^(?:please\s+)?(?:can you\s+|could you\s+)?(?:schedule|block off|block out)\s+"#, options: .regularExpression) != nil
        let createsEvent = lower.range(of: #"\b(?:event|appointment)\b"#, options: .regularExpression) != nil
        guard startsWithVerb, mentionsCalendar || schedules || createsEvent else { return nil }

        text = text.replacingOccurrences(of: calTarget, with: " ", options: .regularExpression)
        text = strip(text, #"^(?i)\s*(?:please\s+)?(?:can you\s+|could you\s+)?(?:add|put|create|make|set up|new|schedule|block off|block out|book)\s+(?:an?\s+)?(?:new\s+)?(?:(?:event|appointment)\b\s*(?:(?:for|called|named)\s+)?)?:?\s*"#)
        let p = CaptureParser.parse(text, now: now, calendar: calendar)
        var title = p.title
            .replacingOccurrences(of: #"(?i)^(?:an?\s+)?(?:event|appointment)\s+(?:for|called)\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+(?:today|tonight)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if title.isEmpty { title = "Event" }
        let start = p.due ?? calendar.startOfDay(for: now)
        return .calendarEvent(title: title, start: start, hasTime: p.hasTime, durationMinutes: p.durationMinutes ?? 60)
    }

    private static func strip(_ s: String, _ pattern: String) -> String {
        s.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
