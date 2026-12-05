import CryptoKit
import Foundation

/// A pointer to the item an action was based on (a notification, an event, an email, a device).
public struct SourceRef: Codable, Hashable, Sendable {
    public var kind: String
    public var id: String
    public var label: String
    public init(kind: String, id: String, label: String) { self.kind = kind; self.id = id; self.label = label }
}

/// How to reverse an action: another registered action with its parameters.
public struct UndoRecipe: Codable, Hashable, Sendable {
    public var action: String
    public var params: [String: String]
    public var label: String
    public init(action: String, params: [String: String], label: String) {
        self.action = action; self.params = params; self.label = label
    }
}

/// Something the app wants to do. Runs through ActionGate.
public struct ActionRequest: Codable, Hashable, Sendable {
    public var kind: ActionKind
    /// The registered handler name, e.g. "home.power".
    public var action: String
    public var params: [String: String]
    /// What will happen, in one plain sentence: who, what, how much, when.
    public var summary: String
    /// Extra lines shown on the approval sheet (the message text, the amount, a before/after).
    public var details: [String]
    public var reason: String
    public var dataUsed: [SourceRef]
    public var provenance: Provenance
    /// Not logged when you do it directly (TV remote key presses).
    public var quiet: Bool

    public init(kind: ActionKind, action: String, params: [String: String] = [:], summary: String,
                details: [String] = [], reason: String = "", dataUsed: [SourceRef] = [],
                provenance: Provenance = .user, quiet: Bool = false) {
        self.kind = kind; self.action = action; self.params = params; self.summary = summary
        self.details = details; self.reason = reason; self.dataUsed = dataUsed
        self.provenance = provenance; self.quiet = quiet
    }

    /// A fingerprint of everything that would happen. An approval is bound to it,
    /// so a proposal changed after you approved it needs a new approval.
    public var digest: String {
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        let data = (try? enc.encode(Fingerprint(kind: kind, action: action, params: params, summary: summary, details: details))) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private struct Fingerprint: Codable {
        let kind: ActionKind; let action: String; let params: [String: String]; let summary: String; let details: [String]
    }
}

/// A request waiting for you.
public struct Proposal: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var request: ActionRequest
    /// Remind-only items are a checklist or draft for you to act on; they never run.
    public var remindOnly: Bool

    public init(id: UUID = UUID(), createdAt: Date = Date(), request: ActionRequest, remindOnly: Bool) {
        self.id = id; self.createdAt = createdAt; self.request = request; self.remindOnly = remindOnly
    }
}

/// Proof that you tapped Approve on this exact proposal. Only `ApprovalToken.userApproved` makes one,
/// and the app calls it from the approval sheet's button and nowhere else.
public struct ApprovalToken: Hashable, Sendable {
    public let proposalID: UUID
    public let digest: String
    public let at: Date

    private init(proposalID: UUID, digest: String, at: Date) {
        self.proposalID = proposalID; self.digest = digest; self.at = at
    }

    public static func userApproved(_ proposal: Proposal, at: Date = Date()) -> ApprovalToken? {
        guard !proposal.remindOnly else { return nil }
        return ApprovalToken(proposalID: proposal.id, digest: proposal.request.digest, at: at)
    }

    public func covers(_ request: ActionRequest) -> Bool { digest == request.digest }
}
