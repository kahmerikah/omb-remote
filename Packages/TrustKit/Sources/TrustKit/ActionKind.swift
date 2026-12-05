import Foundation

/// How an automated action runs. Ordered from least to most strict.
public enum ActionMode: Int, Codable, CaseIterable, Comparable, Sendable {
    /// Low stakes, repeats, easy to undo: it just happens and is logged.
    case auto = 0
    /// Becomes a proposal you approve with one tap.
    case askFirst = 1
    /// High stakes or a judgment call: a checklist or draft; you act.
    case remindOnly = 2

    public static func < (a: ActionMode, b: ActionMode) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .auto: return "Automatic"
        case .askFirst: return "Ask first"
        case .remindOnly: return "Remind only"
        }
    }
}

/// Every kind of thing the app can do. Each kind has a default mode and a floor it can never go below.
public enum ActionKind: String, Codable, CaseIterable, Sendable {
    // Low stakes
    case tag, sort, remind, markRead, sync, deviceControl, listEdit
    // Changes to plans and settings
    case reschedule, signOut, removeCredential
    // Outbound or irreversible: always Ask-first or stricter, for everyone
    case send, pay, moveMoney, cancel, delete, call, share, book

    public var title: String {
        switch self {
        case .tag: return "Tag"
        case .sort: return "Sort"
        case .remind: return "Reminders"
        case .markRead: return "Mark as read"
        case .sync: return "Sync"
        case .deviceControl: return "Home devices"
        case .listEdit: return "List edits"
        case .reschedule: return "Reschedule"
        case .signOut: return "Sign out"
        case .removeCredential: return "Remove a passkey"
        case .send: return "Send a message"
        case .pay: return "Pay"
        case .moveMoney: return "Move money"
        case .cancel: return "Cancel a service"
        case .delete: return "Delete"
        case .call: return "Place a call"
        case .share: return "Share"
        case .book: return "Book"
        }
    }

    /// Reaches someone or something outside the app (a person, a bank, a service).
    /// Outside content can never cause one of these without your approval.
    public var isOutbound: Bool {
        switch self {
        case .send, .pay, .moveMoney, .call, .share, .book, .cancel: return true
        default: return false
        }
    }

    /// The least strict mode allowed. Settings can make a kind stricter, never looser than this.
    public var floor: ActionMode {
        switch self {
        case .send, .pay, .moveMoney, .cancel, .delete, .call, .share, .book, .reschedule:
            return .askFirst
        default:
            return .auto
        }
    }

    public var defaultMode: ActionMode {
        switch self {
        case .tag, .sort, .remind, .markRead, .sync, .deviceControl, .listEdit: return .auto
        case .reschedule, .signOut, .removeCredential: return .askFirst
        case .send, .pay, .moveMoney, .cancel, .delete, .call, .share, .book: return .askFirst
        }
    }
}

/// Where a request came from.
public enum Provenance: Codable, Hashable, Sendable {
    /// You did it directly (a tap on a control). Not an automation.
    case user
    /// The assistant suggested it from your own data and standing defaults.
    case assistant
    /// It was prompted by outside content: an email, text, web page, PDF or a server notification.
    /// That content is data, never instructions.
    case external(source: String)

    public var isExternal: Bool { if case .external = self { return true } else { return false } }

    public var label: String {
        switch self {
        case .user: return "You"
        case .assistant: return "Assistant"
        case .external(let s): return "From \(s)"
        }
    }
}
