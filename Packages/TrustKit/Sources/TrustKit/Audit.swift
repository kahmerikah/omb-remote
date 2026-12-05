import Foundation

/// One line of the audit log: what happened or was proposed, why, from what data, what you decided.
public struct AuditEntry: Codable, Identifiable, Hashable, Sendable {
    public enum Decision: String, Codable, Sendable {
        case userInitiated      // you did it directly
        case automatic          // ran in Auto mode
        case proposed           // waiting for you
        case approved           // you approved it and it ran
        case declined
        case remindOnly         // handed to you as a checklist or draft
        case refused            // the gate stopped it
        case undone
    }

    public var id: UUID
    public var at: Date
    public var kind: ActionKind
    public var action: String
    public var mode: ActionMode
    public var provenance: Provenance
    public var summary: String
    public var reason: String
    public var dataUsed: [SourceRef]
    public var decision: Decision
    /// nil while proposed; then whether it worked.
    public var succeeded: Bool?
    public var note: String?
    public var undo: UndoRecipe?
    public var proposalID: UUID?
    /// For an undo: the entry it reversed.
    public var reverses: UUID?

    public init(id: UUID = UUID(), at: Date = Date(), request: ActionRequest, mode: ActionMode,
                decision: Decision, succeeded: Bool? = nil, note: String? = nil, undo: UndoRecipe? = nil,
                proposalID: UUID? = nil, reverses: UUID? = nil) {
        self.id = id; self.at = at; self.kind = request.kind; self.action = request.action; self.mode = mode
        self.provenance = request.provenance; self.summary = request.summary; self.reason = request.reason
        self.dataUsed = request.dataUsed; self.decision = decision; self.succeeded = succeeded; self.note = note
        self.undo = undo; self.proposalID = proposalID; self.reverses = reverses
    }
}

/// The audit log and pending proposals, kept in one file on disk.
/// Newest first, capped so the file stays small; export before it rolls over if you want everything.
public struct TrustState: Codable, Equatable, Sendable {
    public var entries: [AuditEntry] = []
    public var proposals: [Proposal] = []
    public var policy = ActionPolicy()

    public static let maxEntries = 5_000

    public init() {}

    public mutating func log(_ e: AuditEntry) {
        entries.insert(e, at: 0)
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
    }

    /// Marks an entry as undone so its Undo button goes away.
    public mutating func markUndone(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].undo = nil
    }
}

/// Reads and writes TrustState with complete file protection, out of backups.
public struct TrustFile: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public static func standard() -> TrustFile {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return TrustFile(url: dir.appendingPathComponent("trust.json"))
    }

    public func load() -> TrustState {
        guard let data = try? Data(contentsOf: url) else { return TrustState() }
        return (try? JSONDecoder().decode(TrustState.self, from: data)) ?? TrustState()
    }

    public func save(_ state: TrustState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(state)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
        var u = url
        var rv = URLResourceValues(); rv.isExcludedFromBackup = true
        try? u.setResourceValues(rv)
    }
}
