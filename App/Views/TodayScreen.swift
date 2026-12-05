import SwiftUI
import TrustKit

/// Today is the morning brief: what needs you, the day's plan, top tasks and heads-ups,
/// then what the app just did. Built on the phone from your calendar, captures and the hub.
struct TodayScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var actions: ActionCenter
    @ObservedObject var captures: CaptureStore
    @ObservedObject var calendar: CalendarReader
    @State private var open: Proposal?
    @State private var openItem: UUID?
    @State private var showLog = false
    @State private var showTriage = false
    @State private var showParked = false
    @State private var showWrapUp = false
    @ObservedObject private var notifier = Notifier.shared

    var body: some View {
        let brief = Brief.build(model: model, calendar: calendar, captures: captures)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                ScreenHeadline(text: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()), detail: brief.summary)

                banners

                if !waiting.isEmpty {
                    section("Waiting for you") {
                        ForEach(waiting) { p in
                            Button { open = p } label: { ProposalRow(proposal: p) }.buttonStyle(.plain)
                        }
                    }
                }

                section("Today") {
                    if brief.plan.isEmpty {
                        Text(calendar.allowed ? "Nothing scheduled. Capture something with +." : "Nothing dated for today yet.")
                            .font(TypeScale.body).foregroundColor(Palette.faint)
                    }
                    ForEach(brief.plan) { line in planRow(line) }
                    if calendar.access == .notDetermined {
                        Button { Task { await calendar.requestAccess() } } label: {
                            Label("Show my calendar here", systemImage: Icon.agenda)
                        }
                        .font(TypeScale.body).foregroundColor(Palette.accent).frame(minHeight: 44)
                    }
                }

                if !brief.topTasks.isEmpty {
                    section(brief.firstTask != nil ? "Start with" : "Top tasks") {
                        ForEach(brief.topTasks) { item in
                            CaptureRow(item: item, onToggle: { captures.setDone(item.id, true) }, onOpen: { openItem = item.id })
                        }
                    }
                }

                if !brief.overdue.isEmpty {
                    section("Overdue") {
                        ForEach(brief.overdue.prefix(5)) { item in
                            CaptureRow(item: item, onToggle: { captures.setDone(item.id, true) }, onOpen: { openItem = item.id })
                        }
                        if brief.overdue.count > 5 {
                            Text("and \(brief.overdue.count - 5) more").font(TypeScale.caption).foregroundColor(Palette.faint)
                        }
                    }
                }

                if brief.unsorted > 0 || !captures.parked.isEmpty {
                    HStack(spacing: Space.s) {
                        if brief.unsorted > 0 {
                            pill("\(brief.unsorted) to sort", icon: Icon.inbox) { showTriage = true }
                        }
                        if !captures.parked.isEmpty {
                            pill("\(captures.parked.count) parked", icon: "parkingsign") { showParked = true }
                        }
                    }
                }

                if !brief.alerts.isEmpty || brief.vaultUnread > 0 {
                    section("Heads-up") {
                        ForEach(brief.alerts, id: \.self) { a in
                            Label(a, systemImage: Icon.warning).font(TypeScale.body).foregroundColor(Palette.gold)
                                .fixedSize(horizontal: false, vertical: true).row()
                        }
                        if brief.vaultUnread > 0 {
                            Label(brief.vaultUnread == 1 ? "1 unread Vault notice" : "\(brief.vaultUnread) unread Vault notices",
                                  systemImage: Icon.inbox).font(TypeScale.body).foregroundColor(Palette.textDim).row()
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

                if showWrapUpEntry {
                    Button { showWrapUp = true } label: {
                        Label(closedToday ? "Day closed. Change the wrap-up" : "Wrap up the day", systemImage: "moon.stars")
                    }
                    .buttonStyle(SecondaryButtonStyle())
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
        .refreshable { calendar.reload(); await model.refreshActive() }
        .onAppear { calendar.reload() }
        .sheet(item: $open) { ApprovalSheet(proposal: $0, actions: actions) }
        .sheet(item: Binding(get: { openItem.map(IDBox.init) }, set: { openItem = $0?.id })) {
            CaptureDetailSheet(store: captures, id: $0.id)
        }
        .sheet(isPresented: $showTriage) { TriageSheet(store: captures) }
        .sheet(isPresented: $showParked) { ParkedSheet(store: captures) }
        .sheet(isPresented: $showWrapUp) { WrapUpSheet(store: captures) }
        .sheet(isPresented: $showLog) {
            NavigationStack { AuditLogView(actions: actions) }.tint(Palette.accent).sensitive(.activity)
        }
    }

    // MARK: pieces

    @ViewBuilder private var banners: some View {
        if let fs = model.freshStart {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fs.parked > 0 ? "Welcome back. Today is a clean slate." : (fs.occasion ?? "Fresh start"))
                        .font(TypeScale.title).foregroundColor(Palette.text)
                    if fs.parked > 0 {
                        Text("\(fs.parked) overdue \(fs.parked == 1 ? "item is" : "items are") parked, not lost.")
                            .font(TypeScale.body).foregroundColor(Palette.textDim)
                    } else {
                        Text("Pick one thing that would make this week feel good.")
                            .font(TypeScale.body).foregroundColor(Palette.textDim)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                VStack(alignment: .trailing, spacing: Space.s) {
                    Button("OK") { model.freshStart = nil }.font(TypeScale.title).foregroundColor(Palette.accent)
                    if fs.parked > 0 {
                        Button("See them") { showParked = true }.font(TypeScale.body).foregroundColor(Palette.accent)
                    }
                }
            }
            .row()
        }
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
    }

    @ViewBuilder private func planRow(_ line: Brief.Line) -> some View {
        let time = line.allDay || line.time == nil ? "All day" : line.time!.formatted(date: .omitted, time: .shortened)
        if line.kind == .task, let id = UUID(uuidString: String(line.id.dropFirst(4))),
           let item = captures.items.first(where: { $0.id == id }) {
            CaptureRow(item: item, onToggle: { captures.setDone(id, item.status != .done) }, onOpen: { openItem = id })
        } else {
            HStack(alignment: .top, spacing: Space.m) {
                Text(time).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                    .frame(width: 64, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.title).font(TypeScale.body).foregroundColor(Palette.text).fixedSize(horizontal: false, vertical: true)
                    if let d = line.detail { Text(d).font(TypeScale.caption).foregroundColor(Palette.faint) }
                }
                Spacer(minLength: 0)
            }
            .row()
        }
    }

    private func pill(_ title: String, icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(TypeScale.caption).foregroundColor(Palette.text)
                .padding(.horizontal, Space.m).frame(minHeight: 36)
                .background(Capsule().fill(Palette.key))
        }
        .buttonStyle(.plain)
    }

    private var waiting: [Proposal] { actions.proposals.filter { !$0.remindOnly } }
    private var reminders: [Proposal] { actions.proposals.filter(\.remindOnly) }
    private var recent: [AuditEntry] { Array(actions.entries.prefix(5)) }

    private var closedToday: Bool { captures.day(Date()).closedAt != nil }

    /// From 5 pm, or an hour before the evening wrap-up if that's earlier.
    private var showWrapUpEntry: Bool {
        let s = notifier.settings
        let hour = Calendar.current.component(.hour, from: Date())
        return hour >= min(17, max(0, s.evening.hour - 1))
    }

    private var focusLine: String {
        let held = notifier.stored.heldThisFocus
        let until = notifier.stored.focusUntil.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        return "Focus on\(until). \(held) held for later."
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
