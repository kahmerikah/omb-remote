import Foundation
import SwiftUI
import TrustKit

/// The only way anything in the app acts. Every request goes through ActionGate:
/// it runs, becomes a proposal you approve, or becomes a remind-only card. Every outcome is logged.
/// Handlers are registered by name so proposals and undos survive the app being killed.
@MainActor
final class ActionCenter: ObservableObject {
    struct Result {
        var ok: Bool
        var undo: UndoRecipe? = nil
        var note: String? = nil
        static let failed = Result(ok: false)
    }

    enum Outcome: Equatable {
        case done(Bool)
        case proposed(UUID)
        case remindOnly(UUID)
        case refused(String)
        var ok: Bool { if case .done(let ok) = self { return ok } else { return false } }
    }

    typealias Handler = @MainActor ([String: String]) async -> Result

    @Published private(set) var state: TrustState
    /// The last undoable action you just did, for a short-lived Undo toast.
    @Published var recentUndo: AuditEntry?

    private var handlers: [String: Handler] = [:]
    private let file: TrustFile

    init(file: TrustFile = .standard()) {
        self.file = file
        state = file.load()
    }

    var policy: ActionPolicy { state.policy }
    var proposals: [Proposal] { state.proposals }
    var entries: [AuditEntry] { state.entries }

    func register(_ action: String, _ handler: @escaping Handler) { handlers[action] = handler }

    // MARK: submitting

    @discardableResult
    func submit(_ req: ActionRequest) async -> Outcome {
        let mode = state.policy.mode(for: req.kind)
        switch ActionGate.decide(req, policy: state.policy) {
        case .execute:
            return await run(req, mode: mode, decision: req.provenance == .user ? .userInitiated : .automatic)
        case .propose:
            let p = Proposal(request: req, remindOnly: false)
            state.proposals.insert(p, at: 0)
            log(AuditEntry(request: req, mode: mode, decision: .proposed, proposalID: p.id))
            return .proposed(p.id)
        case .remindOnly:
            let p = Proposal(request: req, remindOnly: true)
            state.proposals.insert(p, at: 0)
            log(AuditEntry(request: req, mode: mode, decision: .remindOnly, proposalID: p.id))
            return .remindOnly(p.id)
        case .refuse(let why):
            log(AuditEntry(request: req, mode: mode, decision: .refused, succeeded: false, note: why))
            return .refused(why)
        }
    }

    // MARK: proposals

    /// Called only from the approval sheet's Approve button.
    @discardableResult
    func approve(_ proposal: Proposal) async -> Outcome {
        guard let token = ApprovalToken.userApproved(proposal) else { return .refused("Remind-only items are done by you.") }
        let req = proposal.request
        let mode = state.policy.mode(for: req.kind)
        removeProposal(proposal.id)
        guard ActionGate.decide(req, policy: state.policy, approval: token) == .execute else {
            log(AuditEntry(request: req, mode: mode, decision: .refused, succeeded: false,
                           note: "The approval didn't match.", proposalID: proposal.id))
            return .refused("The approval didn't match.")
        }
        return await run(req, mode: mode, decision: .approved, proposalID: proposal.id)
    }

    func decline(_ proposal: Proposal) {
        removeProposal(proposal.id)
        log(AuditEntry(request: proposal.request, mode: state.policy.mode(for: proposal.request.kind),
                       decision: .declined, proposalID: proposal.id))
    }

    /// Remind-only: you did it yourself (or dropped it).
    func dismissReminder(_ proposal: Proposal, done: Bool) {
        removeProposal(proposal.id)
        log(AuditEntry(request: proposal.request, mode: .remindOnly, decision: .remindOnly, succeeded: done,
                       note: done ? "You marked it done." : "You dismissed it.", proposalID: proposal.id))
    }

    private func removeProposal(_ id: UUID) {
        state.proposals.removeAll { $0.id == id }
        persist()
    }

    // MARK: undo

    @discardableResult
    func undo(_ entry: AuditEntry) async -> Bool {
        guard let recipe = entry.undo, let handler = handlers[recipe.action] else { return false }
        let req = ActionRequest(kind: entry.kind, action: recipe.action, params: recipe.params,
                                summary: recipe.label, reason: "Undo: \(entry.summary)", provenance: .user)
        let r = await handler(recipe.params)
        if r.ok { state.markUndone(entry.id) }
        if recentUndo?.id == entry.id { recentUndo = nil }
        log(AuditEntry(request: req, mode: .auto, decision: .undone, succeeded: r.ok, note: r.note, reverses: entry.id))
        return r.ok
    }

    // MARK: settings

    func setMode(_ mode: ActionMode, for kind: ActionKind) {
        try? state.policy.set(mode, for: kind)   // refused below the floor; Settings never offers that
        persist()
    }

    func clearLog() {
        state.entries = []
        persist()
    }

    // MARK: internals

    private func run(_ req: ActionRequest, mode: ActionMode, decision: AuditEntry.Decision, proposalID: UUID? = nil) async -> Outcome {
        guard let handler = handlers[req.action] else {
            log(AuditEntry(request: req, mode: mode, decision: .refused, succeeded: false,
                           note: "Nothing in the app handles this action.", proposalID: proposalID))
            return .refused("Nothing in the app handles this action.")
        }
        let r = await handler(req.params)
        let entry = AuditEntry(request: req, mode: mode, decision: decision, succeeded: r.ok, note: r.note,
                               undo: r.ok ? r.undo : nil, proposalID: proposalID)
        if !(req.quiet && decision == .userInitiated) { log(entry) }
        if r.ok, r.undo != nil, !req.quiet { recentUndo = entry }
        return .done(r.ok)
    }

    private func log(_ e: AuditEntry) {
        state.log(e)
        persist()
    }

    private func persist() { try? file.save(state) }
}
