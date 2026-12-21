import Foundation
import SwiftUI
import TrustKit
import UIKit

/// Captures and day logs on this iPhone: encrypted while locked, out of backups.
@MainActor
final class CaptureStore: ObservableObject {
    struct DayLog: Codable, Hashable {
        var day: String                     // yyyy-MM-dd
        var goodThings: [String] = []
        var firstTaskTomorrow: UUID?
        var closedAt: Date?
        /// The free-writing space on the Planner's day page.
        var memo: String?
    }

    private struct Stored: Codable {
        var items: [CaptureItem] = []
        var days: [String: DayLog] = [:]
        var lastActive: Date?
        var freshStartShownFor: String?
    }

    @Published private(set) var items: [CaptureItem] = []
    @Published private(set) var days: [String: DayLog] = [:]
    @Published private(set) var lastActive: Date?
    @Published var freshStartShownFor: String? { didSet { save() } }

    private let dir: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private var file: URL { dir.appendingPathComponent("captures.json") }
    var attachmentsDir: URL { dir.appendingPathComponent("captures", isDirectory: true) }

    /// One store per process, so Siri and the app never write over each other.
    static let shared = CaptureStore()

    private init() {
        if let s = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(Stored.self, from: $0) }) {
            items = s.items; days = s.days; lastActive = s.lastActive; freshStartShownFor = s.freshStartShownFor
        }
    }

    // MARK: adding

    /// Parses dates and durations out of the text ("dentist tomorrow 3pm", "fix sink Saturday 2 hours").
    @discardableResult
    func add(_ raw: String, kind: CaptureItem.Kind? = nil, source: String, attachments: [String] = [], detail: String? = nil) -> CaptureItem? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return nil }
        let p = CaptureParser.parse(trimmed)
        let k = kind ?? (p.due != nil || p.durationMinutes != nil ? .task : .inbox)
        let item = CaptureItem(text: trimmed.isEmpty ? "Photo" : p.title, detail: detail, kind: k, due: p.due,
                               hasTime: p.hasTime, durationMinutes: p.durationMinutes, attachments: attachments, source: source)
        items.insert(item, at: 0)
        save()
        return item
    }

    /// A task with its date already known (from a Noda request the phone handled).
    @discardableResult
    func addTask(_ title: String, due: Date?, hasTime: Bool, minutes: Int?, source: String) -> CaptureItem {
        let item = CaptureItem(text: title, kind: .task, due: due, hasTime: hasTime, durationMinutes: minutes, source: source)
        items.insert(item, at: 0)
        save()
        return item
    }

    /// One unsorted item per line.
    func addDump(_ raw: String, source: String) -> Int {
        let lines = CaptureParser.splitDump(raw)
        for l in lines.reversed() { add(l, kind: .inbox, source: source) }
        return lines.count
    }

    func saveImage(_ image: UIImage) -> String? {
        try? FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        var d = dir
        var rv = URLResourceValues(); rv.isExcludedFromBackup = true
        try? d.setResourceValues(rv)
        guard let data = image.jpegData(compressionQuality: 0.8) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: attachmentsDir.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
            return name
        } catch { return nil }
    }

    func image(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: attachmentsDir.appendingPathComponent(name).path)
    }

    // MARK: changing

    func update(_ id: UUID, _ change: (inout CaptureItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
        save()
    }

    func setDone(_ id: UUID, _ done: Bool) {
        update(id) { $0.status = done ? .done : .open; $0.completedAt = done ? Date() : nil }
    }

    func delete(_ id: UUID) {
        if let item = items.first(where: { $0.id == id }) {
            for a in item.attachments { try? FileManager.default.removeItem(at: attachmentsDir.appendingPathComponent(a)) }
        }
        items.removeAll { $0.id == id }
        save()
    }

    // MARK: views of the list

    var unsorted: [CaptureItem] { items.filter { $0.kind == .inbox && $0.status == .open } }
    var parked: [CaptureItem] { items.filter { $0.status == .parked } }

    func dueToday(_ now: Date = Date()) -> [CaptureItem] {
        items.filter { $0.status == .open && $0.isDue(on: now) }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }

    func overdue(_ now: Date = Date()) -> [CaptureItem] { items.filter { $0.isOverdue(asOf: now) } }

    /// Open tasks with no date, oldest first: candidates for "top tasks".
    var openUndated: [CaptureItem] {
        items.filter { $0.status == .open && $0.kind == .task && $0.due == nil }.sorted { $0.createdAt < $1.createdAt }
    }

    func doneOn(_ day: Date) -> [CaptureItem] {
        items.filter { $0.status == .done && ($0.completedAt.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false) }
    }

    // MARK: day logs

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func day(_ d: Date) -> DayLog { days[Self.key(d)] ?? DayLog(day: Self.key(d)) }

    func updateDay(_ d: Date, _ change: (inout DayLog) -> Void) {
        var log = day(d)
        change(&log)
        days[log.day] = log
        save()
    }

    /// Remembers the last time you opened the app (for fresh-start mode). Returns the previous value.
    @discardableResult
    func touch(_ now: Date = Date()) -> Date? {
        let before = lastActive
        lastActive = now
        save()
        return before
    }

    func replaceAll(_ items: [CaptureItem]) { self.items = items; save() }

    private func save() {
        let s = Stored(items: items, days: days, lastActive: lastActive, freshStartShownFor: freshStartShownFor)
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
    }
}
