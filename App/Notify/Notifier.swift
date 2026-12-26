import BackgroundTasks
import Foundation
import SwiftUI
import TrustKit
import UserNotifications

/// Calm notifications: safety and time-critical items interrupt; everything else waits for a digest
/// (morning brief, optional midday check, evening wrap-up). Also keeps "last ran / result" for every
/// automation so silent failures show up in the evening wrap-up.
@MainActor
final class Notifier: ObservableObject {
    static let shared = Notifier()
    static let refreshTaskID = "com.kyle.ombremote.refresh"

    struct Queued: Codable, Hashable {
        var item: NotifyItem
        var slot: DigestSlot
        /// When that digest fires; the item has been delivered once this passes.
        var due: Date
    }

    struct Stored: Codable {
        var settings = NotifySettings()
        var queue: [Queued] = []
        var runs: [String: AutomationRun] = [:]
        var seen: Set<String> = []
        var primed = false              // first load marks existing items seen instead of notifying
        var focusUntil: Date?
        var heldThisFocus = 0
        /// When each email's first reminder fires. Optional so settings saved by an older version still load.
        var mailTold: [String: Date]?
        /// The same, for texts.
        var textTold: [String: Date]?
    }

    @Published private(set) var stored: Stored
    @Published private(set) var authorized: UNAuthorizationStatus = .notDetermined
    /// Set when a Focus ends with items held, for a one-line note on Today.
    @Published var heldNote: String?
    /// Set by AppModel: what to do during a background refresh.
    var backgroundWork: (() async -> Void)?

    private let url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("notify.json")

    private init() {
        stored = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    var settings: NotifySettings { stored.settings }
    var queue: [Queued] { stored.queue }
    var runs: [AutomationRun] { stored.runs.values.sorted { $0.title < $1.title } }

    // MARK: permission

    func refreshAuthorization() async {
        authorized = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Asked once, the first time a server is signed in, never on cold launch.
    func requestAuthorization() async {
        await refreshAuthorization()
        guard authorized == .notDetermined else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshAuthorization()
        await rescheduleDigests()
    }

    // MARK: focus

    /// A Focus Filter (Settings → Focus → NODA) or a focus block started here.
    var focusActive: Bool {
        if UserDefaults.standard.bool(forKey: FocusKeys.filterHold) { return true }
        if let until = stored.focusUntil, until > Date() { return true }
        return false
    }

    func startFocus(minutes: Int) {
        stored.focusUntil = Date().addingTimeInterval(Double(minutes) * 60)
        stored.heldThisFocus = 0
        save()
        Task { await scheduleFocusEnd() }
    }

    func endFocus() {
        stored.focusUntil = nil
        save()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["focus.end"])
        focusEnded()
    }

    /// Called by the Focus Filter when your iOS Focus turns on or off.
    func focusFilterChanged(hold: Bool) {
        if hold { stored.heldThisFocus = 0; save() } else { focusEnded() }
        objectWillChange.send()
    }

    /// Checks whether a timed focus block ran out while the app was closed.
    func checkFocusExpiry() {
        if let until = stored.focusUntil, until <= Date() {
            stored.focusUntil = nil
            save()
            focusEnded()
        }
    }

    private func focusEnded() {
        let n = stored.heldThisFocus
        stored.heldThisFocus = 0
        save()
        heldNote = n == 0 ? nil : "While you focused, NODA held \(n) item\(n == 1 ? "" : "s") for your next digest."
    }

    private func scheduleFocusEnd() async {
        guard let until = stored.focusUntil else { return }
        let c = UNMutableNotificationContent()
        c.title = "Focus block done"
        c.body = stored.heldThisFocus > 0 ? "NODA held some items for your next digest." : "Nothing came up while you focused."
        c.interruptionLevel = .passive
        c.threadIdentifier = "focus"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, until.timeIntervalSinceNow), repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "focus.end", content: c, trigger: trigger))
    }

    // MARK: posting

    /// The single way anything reaches your lock screen.
    func post(_ item: NotifyItem) async {
        if stored.seen.contains(item.id) { return }
        stored.seen.insert(item.id)
        var item = item
        switch NotificationRouter.route(item, settings: stored.settings, focusActive: focusActive) {
        case .interrupt(let timeSensitive):
            let c = UNMutableNotificationContent()
            c.title = item.title
            c.body = item.body
            c.sound = .default
            c.interruptionLevel = timeSensitive ? .timeSensitive : .active
            c.threadIdentifier = item.category
            c.categoryIdentifier = item.category
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id, content: c, trigger: nil))
        case .digest(let slot):
            if focusActive { item.heldByFocus = true; stored.heldThisFocus += 1 }
            let due = NotificationRouter.nextFire(slot, after: Date(), settings: stored.settings)
            stored.queue.append(Queued(item: item, slot: slot, due: due))
        }
        save()
        await rescheduleDigests()
    }

    /// The first time a feed is loaded, its existing items are marked seen instead of notified.
    func prime(_ ids: [String]) {
        guard !stored.primed else { return }
        stored.seen.formUnion(ids)
        stored.primed = true
        save()
    }

    var isPrimed: Bool { stored.primed }

    /// Marks items as already seen without notifying (a feature's first load).
    func markSeen(_ ids: [String]) {
        stored.seen.formUnion(ids)
        save()
    }

    // MARK: reply reminders

    /// Reminders to answer an email. The hub picks the time (daytime only); they're set on the phone ahead of time, so
    /// they show up even when the hub can't be reached. An answered email's reminder is taken away.
    func remindToReply(_ waiting: [NodaMail], now: Date = Date()) async {
        let told = await remind(waiting, kind: "mail", told: stored.mailTold ?? [:], now: now)
        if told != (stored.mailTold ?? [:]) { stored.mailTold = told; save() }
    }

    /// The same, for texts.
    func remindToText(_ waiting: [NodaText], now: Date = Date()) async {
        let told = await remind(waiting, kind: "text", told: stored.textTold ?? [:], now: now)
        if told != (stored.textTold ?? [:]) { stored.textTold = told; save() }
    }

    private func remind(_ waiting: [some ReplyWaiting], kind: String, told old: [String: Date], now: Date) async -> [String: Date] {
        let center = UNUserNotificationCenter.current()
        let ids = Set(waiting.map(\.id))
        let gone = old.keys.filter { !ids.contains($0) } + waiting.filter { $0.due == nil }.map(\.id)
        center.removePendingNotificationRequests(withIdentifiers: gone.map { "\(kind).\($0)" })
        var told = old.filter { ids.contains($0.key) }

        for m in waiting {
            var fire = m.due
            if told[m.id] == nil, (m.reminded ?? 0) > 0 { fire = now.addingTimeInterval(5) }   // came due before the phone knew
            guard let fire, fire > now else { continue }
            let c = UNMutableNotificationContent()
            c.title = "Reply to \(m.who)"
            c.body = m.about
            c.sound = .default
            c.interruptionLevel = .active
            c.threadIdentifier = kind
            c.categoryIdentifier = kind
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "\(kind).\(m.id)", content: c, trigger: trigger))
            if told[m.id] == nil { told[m.id] = fire }
        }
        return told
    }

    // MARK: meals and workouts

    /// Meal and workout times, kept on the phone so they go off with the hub out of reach. Anything not in the list is
    /// taken away. iOS keeps at most 64 pending notifications per app, so the soonest 40 leave room for the rest.
    func setMealAlerts(_ alerts: [FitnessAlert], now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let soon = alerts.compactMap { a in a.date.map { (a, $0) } }.filter { $0.1 > now }.sorted { $0.1 < $1.1 }.prefix(40)
        let keep = Set(soon.map { "fit.\($0.0.id)" })
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.hasPrefix("fit.") && !keep.contains($0) })
        for (a, fire) in soon {
            let c = UNMutableNotificationContent()
            c.title = a.title
            c.body = a.body
            c.sound = .default
            c.interruptionLevel = .active
            c.threadIdentifier = "fitness"
            c.categoryIdentifier = "fitness"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fire.timeIntervalSince(now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "fit.\(a.id)", content: c, trigger: trigger))
        }
    }

    // MARK: digests

    /// Rebuilds the next morning, midday and evening digests from what's queued.
    func rescheduleDigests() async {
        let now = Date()
        stored.queue.removeAll { $0.due <= now }           // already went out in a digest
        if stored.seen.count > 5_000 { stored.seen = Set(stored.seen.suffix(2_000)) }
        save()

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: DigestSlot.allCases.map { "digest.\($0.rawValue)" })
        guard authorized == .authorized || authorized == .provisional else { return }

        for slot in DigestSlot.allCases where stored.settings.isOn(slot) {
            let fire = NotificationRouter.nextFire(slot, after: now, settings: stored.settings)
            let items = NotificationRouter.digestItems(stored.queue.filter { $0.due <= fire }.map(\.item),
                                                       slot: slot, settings: stored.settings)
            let c = UNMutableNotificationContent()
            c.title = slot.title
            c.body = body(for: slot, items: items, now: fire)
            c.interruptionLevel = .active
            c.threadIdentifier = "digest"
            c.categoryIdentifier = "digest"
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let req = UNNotificationRequest(identifier: "digest.\(slot.rawValue)", content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(req)
        }
    }

    /// Supplies the morning brief (AppModel sets it). Runs when the digest is scheduled.
    var briefLines: (@MainActor (Date) -> [String])?

    private func body(for slot: DigestSlot, items: [NotifyItem], now: Date) -> String {
        var lines: [String] = []
        if slot == .morning, let brief = briefLines?(now), !brief.isEmpty {
            lines += brief.prefix(4)
        }
        if !items.isEmpty {
            lines += items.prefix(3).map(\.title)
            if items.count > 3 { lines.append("and \(items.count - 3) more") }
        }
        if slot == .evening {
            let attention = runs.filter { $0.needsAttention(now: now) }
            lines += attention.map { run in
                run.ok ? "\(run.title) hasn't updated since \(Fmt.ago(run.lastOK, now: now))" : "\(run.title) failed"
            }
        }
        if lines.isEmpty {
            return slot == .evening ? "Nothing needs you tonight. Close the day in NODA." : "Nothing new. Your day is in NODA."
        }
        return lines.joined(separator: "\n")
    }

    func update(_ change: (inout NotifySettings) -> Void) {
        change(&stored.settings)
        save()
        Task { await rescheduleDigests() }
    }

    // MARK: automations

    func record(_ id: String, _ title: String, staleAfter: TimeInterval, ok: Bool, note: String? = nil) {
        var r = stored.runs[id] ?? AutomationRun(id: id, title: title, staleAfter: staleAfter)
        r.title = title
        r.record(ok: ok, note: note)
        stored.runs[id] = r
        save()
    }

    // MARK: background refresh

    static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            Task { @MainActor in
                Notifier.shared.scheduleBackgroundRefresh()
                let work = Task { @MainActor in
                    await Notifier.shared.backgroundWork?()
                    await Notifier.shared.rescheduleDigests()
                    Notifier.shared.record("background", "Background refresh", staleAfter: 86_400, ok: true)
                }
                task.expirationHandler = { work.cancel() }
                await work.value
                task.setTaskCompleted(success: !work.isCancelled)
            }
        }
    }

    /// iOS decides the exact time; this asks for roughly every 30 minutes.
    func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        req.earliestBeginDate = Date().addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    func clearQueue() {
        stored.queue = []
        save()
        Task { await rescheduleDigests() }
    }

    private func save() {
        objectWillChange.send()
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

enum FocusKeys {
    static let filterHold = "focus.filterHold"
}
