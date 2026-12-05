import SwiftUI
import TrustKit

/// Today: what needs you first (proposals and remind-only cards), then what the app just did.
/// The morning brief and day plan land here in Phase 2.
struct TodayScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var actions: ActionCenter
    @State private var open: Proposal?
    @State private var showLog = false
    @ObservedObject private var notifier = Notifier.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                ScreenHeadline(text: headline, detail: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))

                if notifier.focusActive {
                    HStack {
                        Label(focusLine, systemImage: Icon.focus).font(TypeScale.body).foregroundColor(Palette.textDim)
                        Spacer()
                        if notifier.stored.focusUntil != nil {
                            Button("End") { notifier.endFocus() }.font(TypeScale.title).foregroundColor(Palette.accent)
                        }
                    }
                    .row()
                } else if let note = notifier.heldNote {
                    HStack(alignment: .top) {
                        Label(note, systemImage: Icon.focus).font(TypeScale.body).foregroundColor(Palette.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("OK") { notifier.heldNote = nil }.font(TypeScale.title).foregroundColor(Palette.accent)
                    }
                    .row()
                }

                if !waiting.isEmpty {
                    section("Waiting for you") {
                        ForEach(waiting) { p in
                            Button { open = p } label: { ProposalRow(proposal: p) }.buttonStyle(.plain)
                        }
                    }
                }
                if !reminders.isEmpty {
                    section("For you to do") {
                        ForEach(reminders) { p in
                            Button { open = p } label: { ProposalRow(proposal: p) }.buttonStyle(.plain)
                        }
                    }
                }
                if waiting.isEmpty && reminders.isEmpty {
                    EmptyState(icon: Icon.checkCircle, title: "Nothing needs you",
                               message: "When $ØMB wants to send, pay, cancel or change something, it asks here first.")
                }

                section("Recent activity") {
                    if recent.isEmpty {
                        Text("Actions you and $ØMB take show up here, with an undo where possible.")
                            .font(TypeScale.body).foregroundColor(Palette.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(recent) { AuditRow(entry: $0) }
                        Button("See the full activity log") { showLog = true }
                            .font(TypeScale.body).foregroundColor(Palette.accent)
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .sheet(item: $open) { ApprovalSheet(proposal: $0, actions: actions) }
        .sheet(isPresented: $showLog) {
            NavigationStack { AuditLogView(actions: actions) }.tint(Palette.accent).sensitive(.activity)
        }
    }

    private var waiting: [Proposal] { actions.proposals.filter { !$0.remindOnly } }
    private var reminders: [Proposal] { actions.proposals.filter(\.remindOnly) }
    private var recent: [AuditEntry] { Array(actions.entries.prefix(5)) }

    private var focusLine: String {
        let held = notifier.stored.heldThisFocus
        let until = notifier.stored.focusUntil.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        return "Focus on\(until). \(held) held for later."
    }

    private var headline: String {
        switch waiting.count {
        case 0: return "All clear"
        case 1: return "1 thing to approve"
        default: return "\(waiting.count) things to approve"
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title.uppercased()).font(TypeScale.caption).foregroundColor(Palette.faint)
            content()
        }
    }
}

struct ProposalRow: View {
    let proposal: Proposal
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: proposal.remindOnly ? Icon.checklist : Icon.approve)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(proposal.remindOnly ? Palette.gold : Palette.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(proposal.request.summary).font(TypeScale.title).foregroundColor(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(proposal.request.provenance.label) · \(Fmt.ago(proposal.createdAt))")
                    .font(TypeScale.caption).foregroundColor(Palette.faint)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.faint)
        }
        .row()
        .contentShape(Rectangle())
    }
}
