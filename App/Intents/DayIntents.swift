import AppIntents
import Foundation
import TrustKit

/// "Hey Siri, add to NODA": captures without opening the app. Dates and lengths are read the same way
/// as in Quick capture ("dentist next Tuesday 3pm", "fix sink Saturday 2 hours").
struct AddToPlanIntent: AppIntent {
    static var title: LocalizedStringResource = "Add to NODA"
    static var description: IntentDescription? = IntentDescription(
        "Captures a task or note. Dates, times and lengths in the text are picked up.")

    @Parameter(title: "What", requestValueDialog: "What should I add?")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to NODA") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply: String = await MainActor.run {
            guard let item = CaptureStore.shared.add(text, source: "siri") else { return "There was nothing to add." }
            if let when = CaptureRow.meta(item) { return "Added \(item.text), \(when)." }
            return "Added \(item.text). It's in Unsorted."
        }
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

/// "What's my day?": the morning brief, read out.
struct WhatsMyDayIntent: AppIntent {
    static var title: LocalizedStringResource = "What's my day?"
    static var description: IntentDescription? = IntentDescription(
        "Reads today's brief: events, what to start with, and anything waiting for your OK.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply: String = await MainActor.run {
            let cal = CalendarReader.shared
            cal.reload()
            let b = Brief.build(model: AppModel.current, calendar: cal, captures: CaptureStore.shared)
            return WhatsMyDayIntent.spoken(b, calendarAllowed: cal.allowed)
        }
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }

    @MainActor static func spoken(_ b: Brief, calendarAllowed: Bool) -> String {
        var s: [String] = []
        let timed = b.plan.filter { $0.time != nil && !$0.allDay }
        let upcoming = timed.first { ($0.time ?? .distantPast) > Date() }
        if b.plan.isEmpty {
            s.append(calendarAllowed ? "Nothing is scheduled today." : "Nothing is dated for today. I can't see your calendar yet.")
        } else {
            s.append("Today: \(b.summary.replacingOccurrences(of: " · ", with: ", ")).")
            if let next = upcoming, let t = next.time {
                s.append("Next is \(next.title) at \(t.formatted(date: .omitted, time: .shortened)).")
            }
        }
        if let first = b.firstTask ?? b.topTasks.first { s.append("Start with \(first.text).") }
        if b.approvals > 0 { s.append(b.approvals == 1 ? "One thing is waiting for your OK." : "\(b.approvals) things are waiting for your OK.") }
        if !b.overdue.isEmpty { s.append(b.overdue.count == 1 ? "One item is overdue." : "\(b.overdue.count) items are overdue.") }
        return s.joined(separator: " ")
    }
}

/// "Is it safe to spend?" Money arrives in a later phase; until then it says so rather than guess.
struct SafeToSpendIntent: AppIntent {
    static var title: LocalizedStringResource = "Safe to spend?"
    static var description: IntentDescription? = IntentDescription(
        "Tells you how much is safe to spend once Money is set up in NODA.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "Money isn't set up in NODA yet, so I can't say what's safe to spend. I won't guess.")
    }
}

/// Opens Quick capture. Good for the Action button or a Control Center shortcut.
struct QuickCaptureIntent: AppIntent {
    static var title: LocalizedStringResource = "Quick capture"
    static var description: IntentDescription? = IntentDescription("Opens NODA ready to type, talk, photograph or scan.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            if let m = AppModel.current { m.showCapture = true }
            else { UserDefaults.standard.set(true, forKey: AppModel.pendingCaptureKey) }   // cold launch
        }
        return .result()
    }
}

/// Hands a text you got to Noda. Meant for a Shortcuts "Message" automation, since iPhones don't let apps read
/// Messages. Noda decides whether it needs an answer and drafts one; nothing is ever sent from here.
struct GiveTextToNodaIntent: AppIntent {
    static var title: LocalizedStringResource = "Give a text to Noda"
    static var description: IntentDescription? = IntentDescription(
        "Passes a text message to Noda on your hub so it can draft a reply. Noda never sends texts.")

    @Parameter(title: "Message")
    var message: String

    @Parameter(title: "From", default: "")
    var from: String

    @Parameter(title: "Number", default: "")
    var number: String

    static var parameterSummary: some ParameterSummary { Summary("Give \(\.$message) from \(\.$from) to Noda") { \.$number } }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let num: String? = number.isEmpty ? nil : number
        let reply: String
        if let store = await MainActor.run(body: { AppModel.current?.noda }) {
            reply = await store.receive(from: from, number: num, text: message)
        } else if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            reply = "That text was empty."
        } else {
            HeldText.hold(HeldText(sender: from, number: num, text: message))
            reply = "Noda will see this text the next time NODA opens."
        }
        return .result(dialog: IntentDialog(stringLiteral: reply))
    }
}

struct OMBShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddToPlanIntent(),
                    phrases: ["Add to \(.applicationName)", "Capture in \(.applicationName)", "Remind me in \(.applicationName)"],
                    shortTitle: "Add to plan", systemImageName: "plus.circle")
        AppShortcut(intent: WhatsMyDayIntent(),
                    phrases: ["What's my day in \(.applicationName)", "Brief me with \(.applicationName)"],
                    shortTitle: "What's my day?", systemImageName: "sun.max")
        AppShortcut(intent: QuickCaptureIntent(),
                    phrases: ["Quick capture in \(.applicationName)", "Open \(.applicationName) capture"],
                    shortTitle: "Quick capture", systemImageName: "square.and.pencil")
        AppShortcut(intent: SafeToSpendIntent(),
                    phrases: ["Is it safe to spend in \(.applicationName)", "Ask \(.applicationName) if it's safe to spend"],
                    shortTitle: "Safe to spend?", systemImageName: "dollarsign.circle")
    }
}
