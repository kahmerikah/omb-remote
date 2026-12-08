import AppIntents
import Foundation

/// Settings → Focus → (a Focus) → Focus Filters → NODA. When that Focus turns on, NODA holds everything
/// non-urgent for the next digest; safety and time-critical alerts still come through.
/// iOS doesn't let apps turn a Focus on themselves, so this is how the Focus shield follows yours.
struct OMBFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Hold NODA notifications"
    static var description: IntentDescription? = IntentDescription(
        "Holds non-urgent NODA notifications for the next digest while this Focus is on.")

    /// Off by default, so when the Focus ends (and iOS resets the filter) holding stops.
    @Parameter(title: "Hold non-urgent notifications", default: false)
    var hold: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: hold ? "Hold non-urgent notifications" : "Don't hold notifications")
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(hold, forKey: FocusKeys.filterHold)
        await MainActor.run { Notifier.shared.focusFilterChanged(hold: hold) }
        return .result()
    }
}

/// For Shortcuts automations: start a NODA focus block (for example when a calendar focus block begins).
struct StartFocusBlockIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a focus block"
    static var description: IntentDescription? = IntentDescription(
        "Holds non-urgent NODA notifications for the given number of minutes.")

    @Parameter(title: "Minutes", default: 50, inclusiveRange: (5, 240))
    var minutes: Int

    func perform() async throws -> some IntentResult {
        await MainActor.run { Notifier.shared.startFocus(minutes: minutes) }
        return .result()
    }
}

struct EndFocusBlockIntent: AppIntent {
    static var title: LocalizedStringResource = "End the focus block"

    func perform() async throws -> some IntentResult {
        await MainActor.run { Notifier.shared.endFocus() }
        return .result()
    }
}
