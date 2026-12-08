import Foundation
import TrustKit

/// Photo-session bookings (formerly simple_scheduler), run by the bookings module on $ØMB Home.
/// Payments, client email and SMS, calendar and reminders all stay on the hub; NODA is the admin's remote.
struct Booking: Codable, Identifiable, Hashable {
    struct Payment: Codable, Hashable {
        var status: String           // unpaid, pending, paid, cancelled
        var amountCents: Int
        var currency: String
    }
    let id: Int
    let ref: String
    var name: String
    var email: String?
    var phone: String?
    var department: String?
    var service: String              // headshot, grad
    var serviceTitle: String?
    var status: String               // pending, confirmed, completed, cancelled
    var notes: String?
    var start: String
    var end: String
    var payment: Payment?
    var hasReferenceImage: Bool?
    var createdAt: String?

    var startDate: Date? { Fmt.date(start) }
    var endDate: Date? { Fmt.date(end) }
    var title: String { serviceTitle ?? (service == "grad" ? "Graduation Photos" : "Professional Headshot") }
    var isOpen: Bool { status == "pending" || status == "confirmed" }
    var paid: Bool { payment?.status == "paid" }
    var price: String? {
        guard let p = payment else { return nil }
        return (Double(p.amountCents) / 100).formatted(.currency(code: p.currency.uppercased()))
    }
}

struct BookingSlot: Codable, Hashable, Identifiable {
    let value: String                // "09:00", local to the hub's timezone
    let label: String
    var id: String { value }
}

struct BookingDay: Codable, Hashable, Identifiable {
    var weekday: Int                 // 0 = Monday
    var start: String
    var end: String
    var active: Bool
    var id: Int { weekday }
    var name: String {
        // Calendar weekdaySymbols start on Sunday.
        Calendar.current.weekdaySymbols[(weekday + 1) % 7]
    }
}

struct BlockedDate: Codable, Hashable, Identifiable {
    let id: Int
    var date: String
    var reason: String?
}

struct BookingStats: Codable, Hashable {
    struct Slot: Codable, Hashable { let time: String; let count: Int }
    var confirmed: Int
    var completed: Int
    var cancelled: Int
    var unpaid: Int
    var revenueCents: Int
    var monthRevenueCents: Int
    var popularSlots: [Slot]
}

private struct BookingsEnvelope: Decodable { let bookings: [Booking] }
private struct OneBooking: Decodable { let booking: Booking; let checkoutUrl: String? }
private struct SlotsEnvelope: Decodable { let slots: [BookingSlot] }
private struct AvailabilityEnvelope: Decodable { let timezone: String?; let days: [BookingDay] }
private struct BlockedEnvelope: Decodable { let blocked: [BlockedDate] }
private struct OneBlocked: Decodable { let blocked: BlockedDate }

@MainActor
final class BookingStore: ObservableObject {
    enum Availability: Equatable { case unknown, ready, notSetUp, failed(String) }

    @Published private(set) var bookings: [Booking] = []
    @Published private(set) var stats: BookingStats?
    @Published private(set) var days: [BookingDay] = []
    @Published private(set) var blocked: [BlockedDate] = []
    @Published private(set) var timezone: String?
    @Published private(set) var state: Availability = .unknown
    @Published private(set) var loading = false

    let link: Link
    private let actions: ActionCenter
    private let primedKey = "bookings.primed"

    init(link: Link, actions: ActionCenter) {
        self.link = link
        self.actions = actions
        // Anything that emails or texts a client is outbound, so it goes through the gate by name.
        actions.register("bookings.status") { [weak self] p in await self?.doStatus(p) ?? .failed }
        actions.register("bookings.reschedule") { [weak self] p in await self?.doReschedule(p) ?? .failed }
        actions.register("bookings.create") { [weak self] p in await self?.doCreate(p) ?? .failed }
        actions.register("bookings.hours") { [weak self] p in await self?.doHours(p) ?? .failed }
        actions.register("bookings.block") { [weak self] p in await self?.doBlock(p) ?? .failed }
        actions.register("bookings.unblock") { [weak self] p in await self?.doUnblock(p) ?? .failed }
    }

    var upcoming: [Booking] {
        let now = Date()
        return bookings.filter { $0.isOpen && ($0.endDate ?? now) >= now }
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
    }
    var needsConfirming: [Booking] { upcoming.filter { $0.status == "pending" } }

    func on(_ day: Date) -> [Booking] {
        bookings.filter { b in b.startDate.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
    }

    // MARK: loading

    func refresh() async {
        guard link.isConfigured, link.signedIn, !loading else { return }
        loading = true
        defer { loading = false }
        let c = link.client
        let from = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        let to = Calendar.current.date(byAdding: .day, value: 60, to: Date()) ?? Date()
        let month = Self.monthKey(Date())
        do {
            async let b: BookingsEnvelope = c.get("bookings?from=\(Self.iso(from))&to=\(Self.iso(to))")
            async let s: BookingStats = c.get("bookings/stats?month=\(month)")
            let (list, st) = try await (b, s)
            bookings = list.bookings
            stats = st
            state = .ready
            await announce(list.bookings)
            Notifier.shared.record("bookings.refresh", "Bookings", staleAfter: 12 * 3600, ok: true)
        } catch APIError.notFound {
            state = .notSetUp
        } catch {
            let msg = (error as? APIError)?.message ?? "Couldn't load bookings."
            state = .failed(msg)
            Notifier.shared.record("bookings.refresh", "Bookings", staleAfter: 12 * 3600, ok: false, note: msg)
        }
    }

    func loadSettings() async {
        let c = link.client
        if let a: AvailabilityEnvelope = try? await c.get("bookings/availability") {
            days = a.days.sorted { $0.weekday < $1.weekday }
            timezone = a.timezone
        }
        if let b: BlockedEnvelope = try? await c.get("bookings/blocked") {
            blocked = b.blocked.sorted { $0.date < $1.date }
        }
    }

    func slots(on day: Date, excluding id: Int? = nil) async -> [BookingSlot] {
        var path = "bookings/slots?date=\(Self.dayKey(day))"
        if let id { path += "&exclude=\(id)" }
        let s: SlotsEnvelope? = try? await link.client.get(path)
        return s?.slots ?? []
    }

    /// New bookings notify once. The first load only marks what's already there as seen.
    private func announce(_ list: [Booking]) async {
        let n = Notifier.shared
        let ids = list.map { "booking.\($0.id)" }
        guard UserDefaults.standard.bool(forKey: primedKey) else {
            n.markSeen(ids)
            UserDefaults.standard.set(true, forKey: primedKey)
            return
        }
        for b in list where b.status == "pending" {
            let when = b.startDate.map { $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) } ?? ""
            await n.post(NotifyItem(id: "booking.\(b.id)", title: "New booking: \(b.name)",
                                    body: "\(b.title) · \(when)", urgency: .normal, context: .work, category: "bookings"))
        }
    }

    // MARK: actions (through the gate)

    /// Confirm, complete or cancel. Each one emails the client from the hub, so it's an outbound action.
    func setStatus(_ b: Booking, _ status: String) async -> Bool {
        let verb = ["confirmed": "Confirm", "completed": "Mark complete", "cancelled": "Cancel"][status] ?? status
        let kind: ActionKind = status == "cancelled" ? .cancel : .send
        return await actions.submit(ActionRequest(
            kind: kind, action: "bookings.status", params: ["id": String(b.id), "status": status],
            summary: "\(verb) \(b.name)'s \(b.title.lowercased()) (\(b.ref))",
            details: [status == "cancelled" ? "Emails \(b.name) and removes the calendar event." : "Emails \(b.name) the update."],
            dataUsed: [SourceRef(kind: "booking", id: String(b.id), label: b.ref)]
        )).ok
    }

    func reschedule(_ b: Booking, day: Date, slot: BookingSlot) async -> Bool {
        let dayText = day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return await actions.submit(ActionRequest(
            kind: .reschedule, action: "bookings.reschedule",
            params: ["id": String(b.id), "date": Self.dayKey(day), "time": slot.value],
            summary: "Move \(b.name)'s session to \(dayText) at \(slot.label)",
            details: ["Emails and texts \(b.name) the new time."],
            dataUsed: [SourceRef(kind: "booking", id: String(b.id), label: b.ref)]
        )).ok
    }

    struct NewBooking {
        var name = "", email = "", phone = "", department = "", notes = ""
        var service = "headshot"
        var day = Date()
        var slot: BookingSlot?
        var sendPaymentLink = true
    }

    func create(_ n: NewBooking) async -> Bool {
        guard let slot = n.slot else { return false }
        return await actions.submit(ActionRequest(
            kind: .book, action: "bookings.create",
            params: ["name": n.name, "email": n.email, "phone": n.phone, "department": n.department, "notes": n.notes,
                     "service": n.service, "date": Self.dayKey(n.day), "time": slot.value,
                     "pay": n.sendPaymentLink ? "1" : "0"],
            summary: "Book \(n.name) for \(n.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) at \(slot.label)",
            details: n.sendPaymentLink ? ["Emails \(n.email) a payment link."] : ["Saved unpaid; no payment link."]
        )).ok
    }

    func saveHours(_ days: [BookingDay]) async -> Bool {
        guard let data = try? JSONEncoder().encode(days), let json = String(data: data, encoding: .utf8) else { return false }
        return await actions.submit(ActionRequest(
            kind: .listEdit, action: "bookings.hours", params: ["days": json], summary: "Change booking hours")).ok
    }

    func block(_ day: Date, reason: String) async -> Bool {
        await actions.submit(ActionRequest(
            kind: .listEdit, action: "bookings.block", params: ["date": Self.dayKey(day), "reason": reason],
            summary: "Block bookings on \(day.formatted(date: .abbreviated, time: .omitted))")).ok
    }

    func unblock(_ b: BlockedDate) async -> Bool {
        await actions.submit(ActionRequest(
            kind: .listEdit, action: "bookings.unblock", params: ["id": String(b.id), "date": b.date],
            summary: "Allow bookings on \(b.date) again")).ok
    }

    // MARK: handlers

    private func doStatus(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let status = p["status"] else { return .failed }
        do {
            let r: OneBooking = try await link.client.patch("bookings/\(id)", ["status": status])
            replace(r.booking)
            return .init(ok: true)
        } catch { return .init(ok: false, note: (error as? APIError)?.message) }
    }

    private func doReschedule(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let date = p["date"], let time = p["time"] else { return .failed }
        do {
            let r: OneBooking = try await link.client.post("bookings/\(id)/reschedule", ["date": date, "time": time])
            replace(r.booking)
            return .init(ok: true)
        } catch APIError.server(409) {
            return .init(ok: false, note: "That time was just taken. Pick another.")
        } catch { return .init(ok: false, note: (error as? APIError)?.message) }
    }

    private func doCreate(_ p: [String: String]) async -> ActionCenter.Result {
        var body: [String: Any] = [:]
        for k in ["name", "email", "phone", "department", "notes", "service", "date", "time"] { body[k] = p[k] ?? "" }
        body["sendPaymentLink"] = p["pay"] == "1"
        do {
            let r: OneBooking = try await link.client.post("bookings", body)
            bookings.append(r.booking)
            Notifier.shared.markSeen(["booking.\(r.booking.id)"])
            return .init(ok: true)
        } catch APIError.server(409) {
            return .init(ok: false, note: "That time was just taken. Pick another.")
        } catch { return .init(ok: false, note: (error as? APIError)?.message) }
    }

    private func doHours(_ p: [String: String]) async -> ActionCenter.Result {
        guard let json = p["days"]?.data(using: .utf8), let new = try? JSONDecoder().decode([BookingDay].self, from: json),
              let body = try? JSONSerialization.jsonObject(with: json) else { return .failed }
        let before = days
        do {
            let r: AvailabilityEnvelope = try await link.client.put("bookings/availability", ["days": body])
            days = r.days.sorted { $0.weekday < $1.weekday }
            let undo = (try? JSONEncoder().encode(before)).flatMap { String(data: $0, encoding: .utf8) }
                .map { UndoRecipe(action: "bookings.hours", params: ["days": $0], label: "Put the old hours back") }
            _ = new
            return .init(ok: true, undo: before.isEmpty ? nil : undo)
        } catch { return .init(ok: false, note: (error as? APIError)?.message) }
    }

    private func doBlock(_ p: [String: String]) async -> ActionCenter.Result {
        guard let date = p["date"] else { return .failed }
        do {
            let r: OneBlocked = try await link.client.post("bookings/blocked", ["date": date, "reason": p["reason"] ?? ""])
            blocked = (blocked + [r.blocked]).sorted { $0.date < $1.date }
            return .init(ok: true, undo: UndoRecipe(action: "bookings.unblock", params: ["id": String(r.blocked.id), "date": date],
                                                    label: "Allow bookings on \(date) again"))
        } catch { return .init(ok: false, note: (error as? APIError)?.message) }
    }

    private func doUnblock(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"] else { return .failed }
        do {
            try await link.client.delete("bookings/blocked/\(id)")
            let gone = blocked.first { String($0.id) == id }
            blocked.removeAll { String($0.id) == id }
            let undo = gone.map { UndoRecipe(action: "bookings.block", params: ["date": $0.date, "reason": $0.reason ?? ""],
                                             label: "Block \($0.date) again") }
            return .init(ok: true, undo: undo)
        } catch { return .init(ok: false, note: (error as? APIError)?.message) }
    }

    private func replace(_ b: Booking) {
        if let i = bookings.firstIndex(where: { $0.id == b.id }) { bookings[i] = b } else { bookings.append(b) }
    }

    func clear() {
        bookings = []; stats = nil; days = []; blocked = []; state = .unknown
    }

    // MARK: formats

    static func iso(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }

    static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func monthKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    static func money(_ cents: Int) -> String { (Double(cents) / 100).formatted(.currency(code: "USD")) }
}
