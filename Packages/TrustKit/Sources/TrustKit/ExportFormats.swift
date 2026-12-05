import Foundation

/// CSV per RFC 4180: fields with commas, quotes or line breaks are quoted; quotes are doubled.
/// Cells that start with = + - @ get a leading apostrophe so a spreadsheet won't run them as formulas.
public enum CSVWriter {
    public static func write(header: [String], rows: [[String]]) -> String {
        ([header] + rows).map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    static func field(_ raw: String) -> String {
        var s = raw
        if let f = s.first, "=+-@".contains(f) { s = "'" + s }
        if s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }
}

/// iCalendar (RFC 5545) for calendar exports.
public enum ICSWriter {
    public struct Event: Sendable {
        public var uid: String
        public var title: String
        public var start: Date
        public var end: Date?
        public var location: String?
        public init(uid: String, title: String, start: Date, end: Date? = nil, location: String? = nil) {
            self.uid = uid; self.title = title; self.start = start; self.end = end; self.location = location
        }
    }

    public static func write(_ events: [Event], name: String, now: Date = Date()) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//OMB//Remote//EN", "CALSCALE:GREGORIAN",
                     "X-WR-CALNAME:\(text(name))"]
        for e in events {
            lines += ["BEGIN:VEVENT", "UID:\(text(e.uid))@omb", "DTSTAMP:\(stamp(now))", "DTSTART:\(stamp(e.start))"]
            lines.append("DTEND:\(stamp(e.end ?? e.start.addingTimeInterval(3600)))")
            lines.append("SUMMARY:\(text(e.title))")
            if let l = e.location, !l.isEmpty { lines.append("LOCATION:\(text(l))") }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.flatMap(fold).joined(separator: "\r\n") + "\r\n"
    }

    /// TEXT escaping: backslash, semicolon, comma and newlines.
    static func text(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: d)
    }

    /// Lines longer than 75 octets continue on the next line after a space.
    static func fold(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        var size = 0
        for ch in line {
            let n = String(ch).utf8.count
            if size + n > (out.isEmpty ? 75 : 74) {
                out.append(current); current = ""; size = 0
            }
            current.append(ch); size += n
        }
        out.append(current)
        return out.enumerated().map { $0.offset == 0 ? $0.element : " " + $0.element }
    }
}

extension AuditEntry {
    public static let csvHeader = ["time", "summary", "kind", "mode", "from", "decision", "succeeded", "why", "based_on", "note"]

    public var csvRow: [String] {
        let iso = ISO8601DateFormatter()
        return [iso.string(from: at), summary, kind.rawValue, mode.title, provenance.label, decision.rawValue,
                succeeded.map { $0 ? "yes" : "no" } ?? "", reason, dataUsed.map(\.label).joined(separator: "; "), note ?? ""]
    }
}
