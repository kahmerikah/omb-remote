import Foundation

/// Anything you put into $ØMB: typed, spoken, photographed, scanned, shared or asked of Siri.
public struct CaptureItem: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case inbox      // not sorted yet (brain dump)
        case task
        case idea
        case note
        public var title: String {
            switch self { case .inbox: "Unsorted"; case .task: "Task"; case .idea: "Idea"; case .note: "Note" }
        }
    }

    public enum Status: String, Codable, Sendable {
        case open, done
        case parked       // set aside by fresh-start mode until the weekly review
        case dropped      // you let it go
    }

    public var id: UUID
    public var createdAt: Date
    public var text: String
    public var detail: String?
    public var kind: Kind
    public var status: Status
    /// A day (and time, if one was given).
    public var due: Date?
    public var hasTime: Bool
    public var durationMinutes: Int?
    /// File names of photos or scans, stored next to the capture store.
    public var attachments: [String]
    public var source: String         // typed, voice, photo, scan, share, siri
    public var completedAt: Date?
    /// How many times the evening wrap-up rolled it to another day.
    public var rolledOver: Int

    public init(id: UUID = UUID(), createdAt: Date = Date(), text: String, detail: String? = nil, kind: Kind = .inbox,
                status: Status = .open, due: Date? = nil, hasTime: Bool = false, durationMinutes: Int? = nil,
                attachments: [String] = [], source: String = "typed") {
        self.id = id; self.createdAt = createdAt; self.text = text; self.detail = detail; self.kind = kind
        self.status = status; self.due = due; self.hasTime = hasTime; self.durationMinutes = durationMinutes
        self.attachments = attachments; self.source = source; self.completedAt = nil; self.rolledOver = 0
    }

    public func isDue(on day: Date, calendar: Calendar = .current) -> Bool {
        guard let due else { return false }
        return calendar.isDate(due, inSameDayAs: day)
    }

    public func isOverdue(asOf day: Date, calendar: Calendar = .current) -> Bool {
        guard let due, status == .open else { return false }
        return due < calendar.startOfDay(for: day)
    }
}

/// Reads "Fix sink Saturday 2 hours" or "dentist tomorrow at 3pm" into a title, a date and a duration.
/// Runs on the phone; nothing is sent anywhere.
public enum CaptureParser {
    public struct Result: Equatable, Sendable {
        public var title: String
        public var due: Date?
        public var hasTime: Bool
        public var durationMinutes: Int?
    }

    public static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> Result {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var duration: Int?

        // Durations: "2 hours", "90 min", "1.5h", "30m"
        let durationPattern = #"(?i)\b(?:for\s+)?(\d+(?:\.\d+)?)\s*(hours|hour|hrs|hr|h|minutes|minute|mins|min|m)\b"#
        if let re = try? NSRegularExpression(pattern: durationPattern),
           let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let numR = Range(m.range(at: 1), in: text), let unitR = Range(m.range(at: 2), in: text),
           let value = Double(text[numR]) {
            let unit = text[unitR].lowercased()
            duration = Int((unit.hasPrefix("h") ? value * 60 : value).rounded())
            if let whole = Range(m.range, in: text) { text.removeSubrange(whole) }
        }

        // Dates and times, via the system's on-device date detector.
        var due: Date?
        var hasTime = false
        if let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let m = det.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let d = m.date {
            due = d
            hasTime = Self.mentionsTime(text, m.range)
            if !hasTime { due = calendar.startOfDay(for: d) }
            if let r = Range(m.range, in: text) { text.removeSubrange(r) }
        }

        let title = text
            .replacingOccurrences(of: #"\s+(on|at|by|for)\s*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return Result(title: title.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : title,
                      due: due, hasTime: hasTime, durationMinutes: duration)
    }

    /// The matched date text includes a clock time ("3pm", "15:00", "noon").
    static func mentionsTime(_ text: String, _ range: NSRange) -> Bool {
        guard let r = Range(range, in: text) else { return false }
        let s = text[r].lowercased()
        return s.range(of: #"\d\s*(am|pm)|\d:\d\d|noon|midnight"#, options: .regularExpression) != nil
    }

    /// One line per item for a brain dump; bullets and numbering are stripped.
    public static func splitDump(_ raw: String) -> [String] {
        raw.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"^\s*([-*•]|\d+[.)])\s*"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
