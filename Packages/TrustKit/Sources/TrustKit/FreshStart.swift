import Foundation

/// Kind re-entry: after a few days away, show only today. Older overdue items are parked,
/// out of sight until the weekly review, instead of greeting you with a backlog.
public enum FreshStart {
    public static let awayDays = 3

    public static func isReturning(lastActive: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let lastActive else { return false }
        let a = calendar.startOfDay(for: lastActive), b = calendar.startOfDay(for: now)
        return (calendar.dateComponents([.day], from: a, to: b).day ?? 0) >= awayDays
    }

    /// Mondays, the first of the month and your birthday are natural fresh starts.
    public static func occasion(_ now: Date, birthday: DateComponents? = nil, calendar: Calendar = .current) -> String? {
        let c = calendar.dateComponents([.weekday, .day, .month], from: now)
        if let b = birthday, b.month == c.month, b.day == c.day { return "Happy birthday. A fresh year starts today." }
        if c.day == 1 { return "A new month starts today." }
        if c.weekday == 2 { return "A new week starts today." }
        return nil
    }

    /// Parks every open item that was due before today. Returns the new list and how many were parked.
    public static func park(_ items: [CaptureItem], now: Date, calendar: Calendar = .current) -> ([CaptureItem], Int) {
        var n = 0
        let out = items.map { item -> CaptureItem in
            guard item.isOverdue(asOf: now, calendar: calendar) else { return item }
            var i = item
            i.status = .parked
            n += 1
            return i
        }
        return (out, n)
    }
}
