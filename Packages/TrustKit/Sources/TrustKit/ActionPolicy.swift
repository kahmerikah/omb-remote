import Foundation

/// Your chosen mode per action kind, clamped to each kind's floor.
public struct ActionPolicy: Codable, Equatable, Sendable {
    public enum Failure: Error, Equatable { case belowFloor(ActionKind) }

    private var overrides: [String: Int]

    public init() { overrides = [:] }

    public func mode(for kind: ActionKind) -> ActionMode {
        let chosen = overrides[kind.rawValue].flatMap(ActionMode.init(rawValue:)) ?? kind.defaultMode
        return max(chosen, kind.floor)
    }

    /// Refuses anything looser than the floor, so a setting (or a bug) can't make paying automatic.
    public mutating func set(_ mode: ActionMode, for kind: ActionKind) throws {
        guard mode >= kind.floor else { throw Failure.belowFloor(kind) }
        overrides[kind.rawValue] = mode.rawValue
    }

    public mutating func reset(_ kind: ActionKind) { overrides[kind.rawValue] = nil }

    /// Modes Settings may offer for a kind.
    public static func allowedModes(for kind: ActionKind) -> [ActionMode] {
        ActionMode.allCases.filter { $0 >= kind.floor }
    }
}
