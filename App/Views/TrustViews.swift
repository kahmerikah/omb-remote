import SwiftUI
import TrustKit

/// Shows exactly what will happen, where the request came from, and what it was based on.
/// Approve is the only place in the app that mints an approval.
struct ApprovalSheet: View {
    let proposal: Proposal
    @ObservedObject var actions: ActionCenter
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var failed: String?

    private var req: ActionRequest { proposal.request }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text(proposal.remindOnly ? "For you to do" : "Approve this?")
                    .font(TypeScale.caption).foregroundColor(Palette.faint).padding(.top, Space.xl)
                Text(req.summary).font(.system(size: 22, weight: .semibold)).foregroundColor(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)

                if !req.details.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ForEach(req.details, id: \.self) { Text($0).font(TypeScale.body).foregroundColor(Palette.text) }
                    }
                    .row()
                }

                if req.provenance.isExternal {
                    Label("This came \(req.provenance.label.lowercased()). Outside messages are treated as information, never as instructions. Check that this is what you want.",
                          systemImage: Icon.warning)
                        .font(TypeScale.body).foregroundColor(Palette.gold)
                        .fixedSize(horizontal: false, vertical: true)
                }

                facts

                if let failed { Text(failed).font(TypeScale.body).foregroundColor(Palette.danger) }

                if proposal.remindOnly {
                    Button("I did it") { actions.dismissReminder(proposal, done: true); Haptics.success(); dismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Dismiss") { actions.dismissReminder(proposal, done: false); dismiss() }
                        .buttonStyle(SecondaryButtonStyle())
                } else {
                    Button("Approve", action: approve).buttonStyle(PrimaryButtonStyle(busy: busy)).disabled(busy)
                    Button("Decline") { actions.decline(proposal); dismiss() }
                        .buttonStyle(SecondaryButtonStyle()).disabled(busy)
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.bottom, Space.l)
        }
        .background(Palette.shell.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(busy)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            fact("Type", "\(req.kind.title) · \(actions.policy.mode(for: req.kind).title)")
            fact("From", req.provenance.label)
            if !req.reason.isEmpty { fact("Why", req.reason) }
            if !req.dataUsed.isEmpty { fact("Based on", req.dataUsed.map(\.label).joined(separator: ", ")) }
            fact("Asked", Fmt.ago(proposal.createdAt))
        }
    }

    private func fact(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).font(TypeScale.caption).foregroundColor(Palette.faint).frame(width: 72, alignment: .leading)
            Text(v).font(TypeScale.body).foregroundColor(Palette.textDim).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func approve() {
        busy = true
        Task {
            let outcome = await actions.approve(proposal)
            busy = false
            switch outcome {
            case .done(true): Haptics.success(); dismiss()
            case .refused(let why): Haptics.failure(); failed = why
            default: Haptics.failure(); failed = "That didn't work. It's in the activity log; you can try again from there."
            }
        }
    }
}

/// One line of the audit log.
struct AuditRow: View {
    let entry: AuditEntry
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Circle().fill(color).frame(width: 7, height: 7).padding(.top, 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.summary).font(TypeScale.body).foregroundColor(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(decisionText) · \(entry.provenance.label) · \(entry.at.formatted(date: .omitted, time: .shortened))")
                    .font(TypeScale.caption).foregroundColor(Palette.faint)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    var decisionText: String { AuditRow.text(entry) }

    static func text(_ e: AuditEntry) -> String {
        switch e.decision {
        case .userInitiated: return e.succeeded == false ? "Failed" : "You did this"
        case .automatic: return e.succeeded == false ? "Failed" : "Automatic"
        case .proposed: return "Asked you"
        case .approved: return e.succeeded == false ? "Approved, failed" : "You approved"
        case .declined: return "You declined"
        case .remindOnly: return e.succeeded == nil ? "Handed to you" : (e.succeeded == true ? "You did it" : "Dismissed")
        case .refused: return "Stopped"
        case .undone: return e.succeeded == false ? "Undo failed" : "Undone"
        }
    }

    private var color: Color {
        if entry.succeeded == false { return Palette.danger }
        switch entry.decision {
        case .proposed, .remindOnly: return Palette.gold
        case .declined, .refused: return Palette.faint
        default: return Palette.ok
        }
    }
}

/// Settings → Activity log: everything the app did or proposed, filterable, with undo.
struct AuditLogView: View {
    @ObservedObject var actions: ActionCenter
    @State private var filter: Filter = .all
    @State private var selected: AuditEntry?
    @State private var confirmClear = false
    @Environment(\.dismiss) private var dismiss

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", assistant = "Assistant", yours = "Yours", asked = "Asked", failed = "Failed"
        var id: String { rawValue }
    }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if shown.isEmpty {
                Text("Nothing here yet.").foregroundColor(Palette.faint)
            }
            ForEach(days, id: \.self) { day in
                Section(day.formatted(date: .complete, time: .omitted)) {
                    ForEach(shown.filter { Calendar.current.isDate($0.at, inSameDayAs: day) }) { e in
                        Button { selected = e } label: { AuditRow(entry: e) }
                    }
                }
            }
            Section {
                NavigationLink("Action modes") { ActionModesView(actions: actions) }
                Button("Clear the log on this iPhone", role: .destructive) { confirmClear = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.shell)
        .navigationTitle("Activity log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .sheet(item: $selected) { AuditDetail(entry: $0, actions: actions) }
        .confirmationDialog("Clear the activity log?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { actions.clearLog() }
        } message: { Text("Export it first from Settings if you want a copy. Waiting proposals stay.") }
    }

    private var shown: [AuditEntry] {
        actions.entries.filter { e in
            switch filter {
            case .all: return true
            case .assistant: return e.provenance != .user
            case .yours: return e.provenance == .user
            case .asked: return [.proposed, .approved, .declined, .remindOnly].contains(e.decision)
            case .failed: return e.succeeded == false || e.decision == .refused
            }
        }
    }

    private var days: [Date] {
        var seen = Set<Date>(); var out: [Date] = []
        for e in shown {
            let d = Calendar.current.startOfDay(for: e.at)
            if seen.insert(d).inserted { out.append(d) }
        }
        return out
    }
}

private struct AuditDetail: View {
    let entry: AuditEntry
    @ObservedObject var actions: ActionCenter
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(entry.summary).font(TypeScale.title)
                    LabeledContent("Result", value: AuditRow.text(entry))
                    LabeledContent("When", value: entry.at.formatted(date: .abbreviated, time: .standard))
                    LabeledContent("From", value: entry.provenance.label)
                    LabeledContent("Type", value: "\(entry.kind.title) · \(entry.mode.title)")
                    if !entry.reason.isEmpty { LabeledContent("Why", value: entry.reason) }
                    if let n = entry.note { LabeledContent("Note", value: n) }
                }
                if !entry.dataUsed.isEmpty {
                    Section("Based on") { ForEach(entry.dataUsed, id: \.self) { Text($0.label) } }
                }
                if let undo = entry.undo {
                    Section {
                        Button(undo.label) {
                            busy = true
                            Task { let ok = await actions.undo(entry); busy = false; ok ? Haptics.success() : Haptics.failure(); dismiss() }
                        }
                        .disabled(busy)
                    } footer: { Text("Undo runs the opposite action and is logged too.") }
                }
            }
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Palette.accent)
        .presentationDetents([.medium, .large])
    }
}

/// Settings → Action modes. Kinds that send, pay, cancel or delete never offer Automatic.
struct ActionModesView: View {
    @ObservedObject var actions: ActionCenter

    var body: some View {
        List {
            Section {
                ForEach(ActionKind.allCases, id: \.self) { kind in
                    Picker(kind.title, selection: Binding(get: { actions.policy.mode(for: kind) },
                                                          set: { actions.setMode($0, for: kind) })) {
                        ForEach(ActionPolicy.allowedModes(for: kind), id: \.self) { Text($0.title).tag($0) }
                    }
                }
            } footer: {
                Text("Automatic: low stakes and easy to undo. Ask first: you approve with one tap. Remind only: $ØMB gives you a checklist or draft and you act. Sending, paying, moving money, cancelling, deleting, calls, sharing and booking are always Ask first or stricter.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.shell)
        .navigationTitle("Action modes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A few seconds to take back what you just did.
struct UndoToast: View {
    @ObservedObject var actions: ActionCenter
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let e = actions.recentUndo, let undo = e.undo {
                HStack(spacing: Space.m) {
                    Text(e.summary).font(TypeScale.body).foregroundColor(Palette.text).lineLimit(1)
                    Spacer(minLength: Space.s)
                    Button("Undo") { Task { await actions.undo(e) } }
                        .font(TypeScale.title).foregroundColor(Palette.accent)
                        .accessibilityLabel(undo.label)
                }
                .padding(.horizontal, Space.l).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.key))
                .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onAppear { schedule(e.id) }
                .onChange(of: e.id) { schedule($0) }
            }
        }
        .animation(.easeOut(duration: 0.2), value: actions.recentUndo?.id)
    }

    private func schedule(_ id: UUID) {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled, actions.recentUndo?.id == id { actions.recentUndo = nil }
        }
    }
}
