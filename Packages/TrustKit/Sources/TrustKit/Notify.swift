import Foundation

/// How much something deserves your attention right now.
public enum Urgency: String, Codable, Comparable, Sendable {
    case low            // promotions, FYI: once a day
    case normal         // most things: the next digest
    case timeCritical   // a bill due today with low funds, leave now
    case safety         // leak, smoke, CO, a door or freezer left open

    private var rank: Int { switch self { case .low: 0; case .normal: 1; case .timeCritical: 2; case .safety: 3 } }
    public static func < (a: Urgency, b: Urgency) -> Bool { a.rank < b.rank }

    /// Only these may interrupt you.
    public var interrupts: Bool { self >= .timeCritical }
}

public enum LifeContext: String, Codable, Sendable { case personal, work }

public enum DigestSlot: String, Codable, CaseIterable, Sendable {
    case morning, midday, evening
    public var title: String {
        switch self { case .morning: "Morning brief"; case .midday: "Midday check"; case .evening: "Evening wrap-up" }
    }
}

/// Something that might become a notification.
public struct NotifyItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var body: String
    public var urgency: Urgency
    public var context: LifeContext
    /// Groups notifications in Notification Summary and Notification Center (home, vault, money, inbox, system).
    public var category: String
    public var createdAt: Date
    /// Set when a Focus held it back, so the app can say how many were held.
    public var heldByFocus: Bool

    public init(id: String, title: String, body: String, urgency: Urgency = .normal, context: LifeContext = .personal,
                category: String, createdAt: Date = Date(), heldByFocus: Bool = false) {
        self.id = id; self.title = title; self.body = body; self.urgency = urgency; self.context = context
        self.category = category; self.createdAt = createdAt; self.heldByFocus = heldByFocus
    }
}

/// Clock time without a date.
public struct ClockTime: Codable, Hashable, Comparable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(_ hour: Int, _ minute: Int = 0) { self.hour = hour; self.minute = minute }
    public var minutes: Int { hour * 60 + minute }
    public static func < (a: ClockTime, b: ClockTime) -> Bool { a.minutes < b.minutes }
    public var label: String { String(format: "%d:%02d", hour, minute) }
}

public struct NotifySettings: Codable, Equatable, Sendable {
    public var morning = ClockTime(7)
    public var midday = ClockTime(12, 30)
    public var middayOn = false
    public var evening = ClockTime(20)
    public var eveningOn = true
    /// Off-hours guard: work items wait for the next morning brief outside these hours and days.
    public var offHoursOn = true
    public var workStart = ClockTime(9)
    public var workEnd = ClockTime(18)
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday.
    public var workDays: Set<Int> = [2, 3, 4, 5, 6]

    public init() {}

    public func time(of slot: DigestSlot) -> ClockTime {
        switch slot { case .morning: morning; case .midday: midday; case .evening: evening }
    }

    public func isOn(_ slot: DigestSlot) -> Bool {
        switch slot { case .morning: true; case .midday: middayOn; case .evening: eveningOn }
    }
}

public enum Route: Equatable, Sendable {
    /// Notify now. Time-sensitive breaks through Focus and Notification Summary.
    case interrupt(timeSensitive: Bool)
    /// Hold for this digest.
    case digest(DigestSlot)
}

public enum NotificationRouter {
    /// Decides when you hear about something:
    /// - safety and time-critical items interrupt, always;
    /// - work items outside work hours wait for the morning brief;
    /// - during a Focus, everything else waits for the next digest (and is counted as held);
    /// - low-priority items go in the morning brief; the rest in the next digest.
    public static func route(_ item: NotifyItem, settings: NotifySettings, focusActive: Bool,
                             now: Date = Date(), calendar: Calendar = .current) -> Route {
        if item.urgency.interrupts { return .interrupt(timeSensitive: true) }
        if item.context == .work, settings.offHoursOn, !isWorkTime(now, settings: settings, calendar: calendar) {
            return .digest(.morning)
        }
        if item.urgency == .low { return .digest(.morning) }
        return .digest(nextSlot(after: now, settings: settings, calendar: calendar))
    }

    public static func isWorkTime(_ date: Date, settings: NotifySettings, calendar: Calendar = .current) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        guard settings.workDays.contains(weekday) else { return false }
        let m = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return m >= settings.workStart.minutes && m < settings.workEnd.minutes
    }

    /// The next enabled digest after `date` (the morning brief comes round again after the evening).
    public static func nextSlot(after date: Date, settings: NotifySettings, calendar: Calendar = .current) -> DigestSlot {
        let m = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        for slot in DigestSlot.allCases where settings.isOn(slot) && settings.time(of: slot).minutes > m {
            return slot
        }
        return .morning
    }

    /// When a slot next fires after `date`.
    public static func nextFire(_ slot: DigestSlot, after date: Date, settings: NotifySettings,
                                calendar: Calendar = .current) -> Date {
        let t = settings.time(of: slot)
        var c = calendar.dateComponents([.year, .month, .day], from: date)
        c.hour = t.hour; c.minute = t.minute
        let today = calendar.date(from: c) ?? date
        return today > date ? today : (calendar.date(byAdding: .day, value: 1, to: today) ?? today)
    }

    /// What a digest shows. The evening wrap-up leaves work out unless it's urgent (off-hours guard).
    public static func digestItems(_ queue: [NotifyItem], slot: DigestSlot, settings: NotifySettings) -> [NotifyItem] {
        queue.filter { item in
            if slot == .evening, settings.offHoursOn, item.context == .work, !item.urgency.interrupts { return false }
            return true
        }
    }
}

/// "Last ran / result" for every automation, so a silent failure shows up in the evening wrap-up.
public struct AutomationRun: Codable, Identifiable, Hashable, Sendable {
    public var id: String          // stable name, e.g. "home.refresh"
    public var title: String
    public var lastRan: Date?
    public var lastOK: Date?
    public var ok: Bool
    public var note: String?
    /// Considered stale when it hasn't succeeded for this long.
    public var staleAfter: TimeInterval

    public init(id: String, title: String, staleAfter: TimeInterval) {
        self.id = id; self.title = title; self.staleAfter = staleAfter; self.ok = true
    }

    public mutating func record(ok: Bool, note: String? = nil, at: Date = Date()) {
        lastRan = at; self.ok = ok; self.note = note
        if ok { lastOK = at }
    }

    public func isStale(now: Date = Date()) -> Bool {
        guard let lastOK else { return lastRan != nil }
        return now.timeIntervalSince(lastOK) > staleAfter
    }

    /// Needs a line in the evening wrap-up.
    public func needsAttention(now: Date = Date()) -> Bool { !ok || isStale(now: now) }
}
