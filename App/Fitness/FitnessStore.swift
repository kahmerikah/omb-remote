import Foundation
import SwiftUI
import TrustKit
import UserNotifications

/// One meal in today's plan, as the hub sends it (`GET /api/v1/fitness/phone`).
struct FitnessMeal: Codable, Equatable, Identifiable {
    struct Food: Codable, Equatable { var name: String; var amount: String }
    struct Logged: Codable, Equatable { var how: String; var at: String?; var kcal: Double? }
    var slot: String
    var label: String
    var name: String
    var recipe: String?
    var how: String?
    var foods: [Food]?
    /// Missing when the hub keeps numbers off for health reasons.
    var kcal: Double?
    var protein: Double?
    var when: String
    var moved: Int?
    var needsPortable: Bool?
    var beforeWorkout: Bool?
    var logged: Logged?

    var id: String { slot }
    var date: Date? { Fmt.date(when) }
    var title: String { recipe == nil ? label : name }
}

struct FitnessExercise: Codable, Equatable, Identifiable {
    struct Next: Codable, Equatable { var weight: Double?; var why: String }
    var name: String
    var move: String?
    var sets: Int
    var low: Int
    var high: Int
    var rest: Int?
    var how: String?
    var bodyweight: Bool?
    var next: Next?

    var id: String { name }
    var timed: Bool { move == "carry" }
}

/// The short version of a workout, for after a bad night.
struct FitnessShort: Codable, Equatable {
    var name: String
    var minutes: Int?
    var warmup: [String]?
    var exercises: [FitnessExercise]?
}

struct FitnessWorkout: Codable, Equatable {
    var name: String
    var when: String
    var minutes: Int?
    var done: Bool?
    var warmup: [String]?
    var cardioHow: String?
    var exercises: [FitnessExercise]?
    var short: FitnessShort?

    var date: Date? { Fmt.date(when) }
}

/// A small daily habit: a walk, B12, the day's tea. The hub decides which ones show.
struct FitnessHabit: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var detail: String
    var done: Bool
}

struct FitnessDay: Codable, Equatable {
    var day: String
    var planned: Bool
    var flexible: Bool?
    var meals: [FitnessMeal]
    var next: String?
    /// When the kitchen closes, as "20:00".
    var closed: String?
    var workout: FitnessWorkout?
    var units: String?
    var steps: String?
    /// Missing on a hub from before habits.
    var habits: [FitnessHabit]?

    var unit: String { units == "metric" ? "kg" : "lb" }
}

/// A meal or workout time. The phone keeps these itself, so they go off with the hub out of reach.
struct FitnessAlert: Codable, Equatable, Identifiable {
    var id: String
    var at: String
    var title: String
    var body: String
    var date: Date? { Fmt.date(at) }
}

struct FitnessFeed: Codable, Equatable {
    var setup: Bool
    var alerts: [FitnessAlert]
    var today: FitnessDay?
}

/// A set as you typed it.
struct SetDraft: Codable, Equatable {
    var weight = ""
    var reps = ""
}

private struct FitnessSnapshot: Codable {
    var feed: FitnessFeed
    var fetchedAt: Date?
    var draftDay: String?
    var drafts: [String: [SetDraft]]?
}

private struct WorkoutReply: Decodable { let stop: Bool; let reply: String }

/// Today's meals and workout from the hub. The plan is made on the hub; the phone shows it, logs to it and keeps the
/// alert times. What you eat, weigh and lift stays out of the phone's activity log.
@MainActor
final class FitnessStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, ok, notOnHub, signedOut, failed(String) }

    @Published private(set) var feed: FitnessFeed?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var busy = false
    /// What happened with the last thing you logged.
    @Published var note: String?
    /// What happened with the shopping list button.
    @Published var listNote: String?
    /// Set when you report a warning sign: the hub's advice, shown until you close it.
    @Published var stop: String?
    @Published var drafts: [String: [SetDraft]] = [:]
    @Published var alertsOn: Bool {
        didSet {
            UserDefaults.standard.set(alertsOn, forKey: Self.alertsKey)
            Task { await schedule() }
        }
    }

    private static let alertsKey = "fitness.alerts"
    /// The hub works out eight days for this, so it isn't asked on every 15-second poll.
    private static let every: TimeInterval = 10 * 60
    private let link: Link
    private let actions: ActionCenter
    private let file = "fitness"
    private var draftDay: String?
    private var generation = 0          // a sign-out makes any reply still on its way stale
    private var outgoing: (path: String, body: [String: Any])?

    init(link: Link, actions: ActionCenter) {
        self.link = link
        self.actions = actions
        alertsOn = UserDefaults.standard.object(forKey: Self.alertsKey) as? Bool ?? true
        if let s = SnapshotFile.load(file, as: FitnessSnapshot.self) {
            feed = s.feed; fetchedAt = s.fetchedAt; draftDay = s.draftDay; drafts = s.drafts ?? [:]
            phase = .ok
        }
        actions.register("fitness.log") { [weak self] _ in await self?.send() ?? .failed }
    }

    var isSetUp: Bool { feed?.setup == true }

    /// Today's plan, or nil when the copy on the phone is from another day.
    func today(now: Date = Date()) -> FitnessDay? {
        guard let d = feed?.today, d.planned else { return nil }
        if d.day == CaptureStore.key(now) { return d }
        // After midnight and before bed still counts as the day you woke up.
        let before = CaptureStore.key(now.addingTimeInterval(-86_400))
        let sameNight = fetchedAt.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false
        return d.day == before && sameNight ? d : nil
    }

    /// The next meal you haven't logged, unless it's more than 90 minutes past.
    func nextMeal(now: Date = Date()) -> FitnessMeal? {
        today(now: now)?.meals.first { $0.logged == nil && ($0.date ?? .distantPast) > now.addingTimeInterval(-90 * 60) }
    }

    /// One line for the morning brief: the first meal and the workout.
    func briefLine(on day: Date) -> String? {
        let mine = (feed?.alerts ?? []).filter { a in a.date.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
        func clock(_ a: FitnessAlert) -> String { a.date?.formatted(date: .omitted, time: .shortened) ?? "" }
        let meal = mine.first { !$0.id.hasSuffix(".workout") }
        let workout = mine.first { $0.id.hasSuffix(".workout") }
        var parts: [String] = []
        if let meal { parts.append("\(meal.title) at \(clock(meal))") }
        if let workout { parts.append("\(workout.title) at \(clock(workout))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: loading

    func refresh(force: Bool = false) async {
        guard link.isConfigured, link.signedIn else { if feed == nil { phase = .signedOut }; return }
        guard phase != .loading else { return }
        if !force, let at = fetchedAt, Date().timeIntervalSince(at) < Self.every, today() != nil || feed?.today?.planned != true { return }
        let g = generation
        if feed == nil { phase = .loading }
        do {
            let f: FitnessFeed = try await link.client.get("fitness/phone")
            guard g == generation else { return }
            if feed != f { feed = f }
            fetchedAt = Date()
            phase = .ok
            startDay(f.today?.day)
            persist()
            await schedule()
        } catch APIError.notFound {
            guard g == generation else { return }
            phase = .notOnHub            // a hub from before this feature
            fetchedAt = Date()           // don't ask again for a while
        } catch {
            guard g == generation else { return }
            let e = (error as? APIError) ?? .unreachable
            if e == .signedOut { link.fail(e) }
            phase = feed == nil ? .failed(e.message) : .ok       // keep showing what's on the phone
        }
    }

    /// Sets typed for another day's workout don't carry over.
    private func startDay(_ day: String?) {
        guard let day, day != draftDay else { return }
        draftDay = day
        drafts = [:]
    }

    func persist() {
        guard let feed else { return }
        SnapshotFile.save(FitnessSnapshot(feed: feed, fetchedAt: fetchedAt, draftDay: draftDay, drafts: drafts), file)
    }

    func clear() {
        generation += 1
        feed = nil; fetchedAt = nil; drafts = [:]; draftDay = nil; note = nil; listNote = nil; stop = nil; phase = .idle
        SnapshotFile.remove(file)
        Task { await schedule() }
    }

    // MARK: alerts

    private func schedule() async {
        await Notifier.shared.setMealAlerts(alertsOn && isSetUp ? feed?.alerts ?? [] : [])
    }

    // MARK: logging

    /// how: "ate" (as planned), "other" or "skipped".
    func log(_ meal: FitnessMeal, _ how: String, kcal: Int? = nil) async {
        var body: [String: Any] = ["slot": meal.slot, "how": how]
        if let kcal { body["kcal"] = kcal }
        await submit("fitness/meal", body, "Log a meal", done: how == "skipped" ? "\(meal.label) skipped." : "\(meal.label) logged.")
    }

    func tick(_ habit: FitnessHabit) async {
        await submit("fitness/habit", ["id": habit.id, "done": !habit.done], "Tick a habit", done: habit.done ? "Unticked." : "Done.")
    }

    /// Puts this week's food on Noda's shopping list. What you've ticked off stays ticked and isn't added again.
    func buildList() async {
        listNote = nil
        await submit("fitness/shopping", [:], "Build the shopping list", done: "Noda's shopping list has this week's food. It's under Home, List.")
        // Said next to the button, since the usual place is at the top of the screen.
        listNote = note
        note = nil
    }

    /// Only the numbers you filled in, in the units your plan uses.
    func measure(_ values: [String: Double]) async -> Bool {
        guard !values.isEmpty else { return false }
        return await submit("fitness/measure", values, "Log a measurement", done: "Saved.")
    }

    func finishWorkout() async {
        var sets: [String: [[String: Double]]] = [:]
        for (name, rows) in drafts {
            let kept = rows.compactMap { r -> [String: Double]? in
                guard let reps = Self.number(r.reps), reps > 0 else { return nil }
                return ["reps": reps, "weight": Self.number(r.weight) ?? 0]
            }
            if !kept.isEmpty { sets[name] = kept }
        }
        if await submit("fitness/workout", ["sets": sets], "Log a workout", done: "Workout logged.") {
            drafts = [:]
            persist()
        }
    }

    /// Chest pain, faint, or a sharp pain: end the workout. The advice shows even when the hub can't be reached.
    func warningSign() {
        stop = "Stop the workout now. If you have chest pain or pressure, trouble breathing, or you fainted, call 911 "
            + "(or your local emergency number). For a sharp joint pain, rest it, and see a doctor before you load it again."
    }

    @discardableResult
    private func submit(_ path: String, _ body: [String: Any], _ summary: String, done: String) async -> Bool {
        guard !busy else { return false }
        busy = true
        note = nil
        defer { busy = false }
        // The entry itself is handed over here and not in the params, so it can't end up in the activity log.
        outgoing = (path, body)
        let r = await actions.submit(ActionRequest(kind: .listEdit, action: "fitness.log", summary: summary, quiet: true))
        outgoing = nil
        if r.ok { note = done; await refresh(force: true) }
        return r.ok
    }

    private func send() async -> ActionCenter.Result {
        guard let (path, body) = outgoing else { return .failed }
        do {
            let _: Empty = try await BackgroundGuard.run("omb.fitness") { try await link.client.post(path, body) }
            return .init(ok: true)
        } catch APIError.server(400) {
            note = path == "fitness/measure"
                ? "That didn't save. If it's right but a big change, log it on the hub's Fitness page and tick the box there."
                : path == "fitness/shopping"
                ? "There's no week to shop for yet. Plan your week and start it on the hub's Fitness page first."
                : "The hub didn't accept that. Pull down to refresh, then try again."
        } catch {
            note = ((error as? APIError) ?? .unreachable).message
        }
        return .failed
    }

    static func number(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }
}
