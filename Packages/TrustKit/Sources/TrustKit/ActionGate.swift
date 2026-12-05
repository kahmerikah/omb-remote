import Foundation

/// The one decision every action goes through.
public enum GateDecision: Equatable, Sendable {
    case execute
    case propose          // becomes a proposal you approve
    case remindOnly       // becomes a checklist or draft; never runs
    case refuse(String)
}

public enum ActionGate {
    /// - A direct tap by you runs (the control itself confirms anything destructive).
    /// - An approval runs only if it covers this exact request.
    /// - Otherwise the policy's mode decides, and outside content can never run an outbound action.
    public static func decide(_ req: ActionRequest, policy: ActionPolicy, approval: ApprovalToken? = nil) -> GateDecision {
        let mode = policy.mode(for: req.kind)
        if let approval {
            guard approval.covers(req) else { return .refuse("The approval doesn't match this action.") }
            if mode == .remindOnly { return .refuse("Remind-only actions are done by you.") }
            return .execute
        }
        if req.provenance == .user { return .execute }
        switch mode {
        case .auto:
            if req.kind.isOutbound && req.provenance.isExternal { return .propose }
            return .execute
        case .askFirst: return .propose
        case .remindOnly: return .remindOnly
        }
    }
}
