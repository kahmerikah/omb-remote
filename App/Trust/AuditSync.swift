import Foundation
import TrustKit

/// Copies the audit log and automation status to the Home hub, which is the source of truth.
/// Uploads only what the hub hasn't stored yet; an older hub without /pda just gets skipped quietly.
@MainActor
final class AuditSync {
    private let actions: ActionCenter
    private let link: Link
    private var uploaded: Set<UUID>
    private var pending: Task<Void, Never>?
    private var unsupported = false

    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("audit-sync.json")

    init(actions: ActionCenter, link: Link) {
        self.actions = actions
        self.link = link
        uploaded = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Set<UUID>.self, from: $0) } ?? []
    }

    /// Batches changes: waits a few seconds after the last action before uploading.
    func schedule(after seconds: Double = 8) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    func run() async {
        guard !unsupported, link.isConfigured, link.signedIn else { return }
        let todo = actions.entries.filter { !uploaded.contains($0.id) }.reversed()     // oldest first
        do {
            for chunk in Array(todo).chunked(200) {
                let _: Stored = try await link.client.post("pda/audit", ["entries": chunk.map(Self.json)])
                uploaded.formUnion(chunk.map(\.id))
                save()
            }
            let runs = Notifier.shared.runs.map(Self.json)
            if !runs.isEmpty { let _: Empty = try await link.client.put("pda/automations", ["runs": runs]) }
            Notifier.shared.record("audit.sync", "Activity log backup to Home", staleAfter: 2 * 86_400, ok: true)
        } catch APIError.notFound {
            unsupported = true                       // this hub doesn't have /pda yet
        } catch {
            Notifier.shared.record("audit.sync", "Activity log backup to Home", staleAfter: 2 * 86_400, ok: false,
                                   note: (error as? APIError)?.message)
        }
    }

    private struct Stored: Decodable { let stored: Int }

    private func save() {
        // Only ids the hub has, never content; trimmed to entries still on the phone.
        let live = Set(actions.entries.map(\.id))
        uploaded = uploaded.intersection(live)
        if let data = try? JSONEncoder().encode(uploaded) {
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }

    static func json(_ e: AuditEntry) -> [String: Any] {
        var d: [String: Any] = [
            "id": e.id.uuidString, "at": e.at.timeIntervalSince1970, "kind": e.kind.rawValue, "action": e.action,
            "mode": e.mode.title, "provenance": e.provenance.label, "summary": e.summary, "reason": e.reason,
            "data_used": e.dataUsed.map { ["kind": $0.kind, "id": $0.id, "label": $0.label] },
            "decision": e.decision.rawValue,
        ]
        if let s = e.succeeded { d["succeeded"] = s }
        if let n = e.note { d["note"] = n }
        if let p = e.proposalID { d["proposal_id"] = p.uuidString }
        if let r = e.reverses { d["reverses"] = r.uuidString }
        return d
    }

    static func json(_ r: AutomationRun) -> [String: Any] {
        var d: [String: Any] = ["id": r.id, "title": r.title, "ok": r.ok, "stale_after": r.staleAfter]
        if let t = r.lastRan { d["last_ran"] = t.timeIntervalSince1970 }
        if let t = r.lastOK { d["last_ok"] = t.timeIntervalSince1970 }
        if let n = r.note { d["note"] = n }
        return d
    }
}

private extension Array {
    func chunked(_ n: Int) -> [[Element]] {
        stride(from: 0, to: count, by: n).map { Array(self[$0..<Swift.min($0 + n, count)]) }
    }
}
