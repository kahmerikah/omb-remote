import SwiftUI
import TrustKit

/// Glance: your day in one look. Status rings, the crew, today's plan as coloured blocks with how long until each
/// starts (or how long the running one has left), the things waiting for you, and tomorrow once today winds down.
/// Built on the phone from your calendar, captures and the hub.
struct TodayScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var actions: ActionCenter
    @ObservedObject var captures: CaptureStore
    @ObservedObject var calendar: CalendarReader
    @ObservedObject var noda: NodaStore
    @ObservedObject var home: HomeStore
    @ObservedObject var vault: VaultStore
    @ObservedObject var fitness: FitnessStore
    var openTab: (AppTab) -> Void = { _ in }
    var openDial: () -> Void = {}
    @EnvironmentObject private var tailnet: Tailnet
    @State private var open: Proposal?
    @State private var openItem: UUID?
    @State private var showLog = false
    @State private var showFitness = false
    @State private var showTriage = false
    @State private var showParked = false
    @State private var showWrapUp = false
    @State private var selectedDay: Date?
    @State private var shownMonth: Date?
    @State private var busyDays: Set<String> = []
    @ObservedObject private var notifier = Notifier.shared

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            content(now: ctx.date)
        }
        .refreshable { calendar.reload(); await model.refreshActive() }
        .onAppear { calendar.reload() }
        .sheet(item: $open) { ApprovalSheet(proposal: $0, actions: actions) }
        .sheet(item: Binding(get: { openItem.map(IDBox.init) }, set: { openItem = $0?.id })) {
            CaptureDetailSheet(store: captures, id: $0.id)
        }
        .sheet(isPresented: $showTriage) { TriageSheet(store: captures) }
        .sheet(isPresented: $showParked) { ParkedSheet(store: captures) }
        .sheet(isPresented: $showFitness) { FitnessSheet(store: fitness) }
        .sheet(isPresented: $showWrapUp) { WrapUpSheet(store: captures) }
        .sheet(isPresented: $showLog) {
            NavigationStack { AuditLogView(actions: actions) }.tint(Palette.accent).sensitive(.activity)
        }
    }

    private func content(now: Date) -> some View {
        let brief = Brief.build(model: model, calendar: calendar, captures: captures, now: now)
        let day = selectedDay.map { Calendar.current.startOfDay(for: $0) } ?? Calendar.current.startOfDay(for: now)
        let isToday = Calendar.current.isDate(day, inSameDayAs: now)
        let dayBrief = isToday ? brief : Brief.build(model: model, calendar: calendar, captures: captures,
                                                      now: day.addingTimeInterval(12 * 3600))
        let agenda = isToday ? brief.plan.filter { l in
            guard let t = l.time, !l.allDay else { return true }
            return (l.end ?? t.addingTimeInterval(1800)) > now || l.kind == .task
        } : dayBrief.plan
        let free = brief.freeMinutes(on: now, from: now)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                dayStack(brief: brief, now: now, free: free)

                banners

                if !waiting.isEmpty {
                    TintGroup(icon: Icon.approve, title: "Waiting for you", detail: "\(waiting.count)", tint: Palette.Block.approval) {
                        ForEach(waiting) { p in
                            Button { open = p } label: { ProposalRow(proposal: p) }.buttonStyle(.plain)
                        }
                    }
                }

                FitnessGlanceCard(store: fitness, now: now, open: { showFitness = true })

                hubStack(now: now)

                // Calendar: the month, then the chosen day's agenda.
                MonthCalendar(selected: Binding(get: { day }, set: { d in
                                  selectedDay = Calendar.current.isDateInToday(d) ? nil : d }),
                              month: $shownMonth, now: now, busy: busyDays)
                    .onAppear { refreshBusy() }
                    .onChange(of: shownMonth) { _ in refreshBusy() }
                    .onChange(of: captures.items) { _ in refreshBusy() }
                    .onChange(of: calendar.today) { _ in refreshBusy() }

                GlassStack(padding: Space.m) {
                    HStack {
                        Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(TypeScale.title).foregroundColor(Palette.textDim)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if !isToday {
                            Button("Back to today") { Haptics.tap(); selectedDay = nil; shownMonth = nil }
                                .font(TypeScale.caption).foregroundColor(Palette.accent).frame(minHeight: 32)
                        }
                    }
                    if agenda.isEmpty {
                        Text(dayBrief.plan.isEmpty
                             ? (calendar.allowed ? "Nothing on the calendar." : "Nothing dated for this day yet.")
                             : "That's everything for today.")
                            .font(TypeScale.body).foregroundColor(Palette.faint).padding(.vertical, Space.s)
                    }
                    ForEach(agenda) { line in planRow(line, now: now) }
                    if calendar.access == .notDetermined {
                        Button { Task { await calendar.requestAccess(); refreshBusy() } } label: {
                            Label("Show my calendar here", systemImage: Icon.agenda)
                        }
                        .font(TypeScale.body).foregroundColor(Palette.accent).frame(minHeight: 44)
                    }
                }

                GlassStack(padding: Space.m) {
                    TodoList(captures: captures, now: now, openItem: { openItem = $0 })
                }

                GlassStack(padding: Space.m) {
                    CrewRoster(job: noda.job)
                }

                if brief.unsorted > 0 || !captures.parked.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s) {
                            if brief.unsorted > 0 {
                                Pill(text: "\(brief.unsorted) to sort", icon: Icon.inbox, tint: Palette.Block.task) { showTriage = true }
                            }
                            if !captures.parked.isEmpty {
                                Pill(text: "\(captures.parked.count) parked", icon: "parkingsign", tint: Palette.faint) { showParked = true }
                            }
                        }
                    }
                    .edgeFade()
                }

                if !brief.alerts.isEmpty || brief.vaultUnread > 0 {
                    TintGroup(icon: Icon.warning, title: "Heads-up", tint: Palette.gold) {
                        ForEach(brief.alerts, id: \.self) { a in
                            Text(a).font(TypeScale.body).foregroundColor(Palette.text)
                                .fixedSize(horizontal: false, vertical: true).padding(.vertical, Space.xs)
                        }
                        if brief.vaultUnread > 0 {
                            Button { openTab(.vault) } label: {
                                Label(brief.vaultUnread == 1 ? "1 unread Vault notice" : "\(brief.vaultUnread) unread Vault notices",
                                      systemImage: Icon.inbox).font(TypeScale.body).foregroundColor(Palette.textDim)
                                    .frame(minHeight: 36)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !reminders.isEmpty {
                    ScreenSection(title: "For you to do") {
                        ForEach(reminders) { p in
                            Button { open = p } label: { ProposalRow(proposal: p) }.buttonStyle(.plain)
                        }
                    }
                }

                if (isToday && showAhead(now: now, remaining: agenda.filter { $0.kind != .task }.count)) {
                    AheadCard(brief: Brief.build(model: model, calendar: calendar, captures: captures,
                                                 now: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!))
                }

                if showWrapUpEntry {
                    Button { showWrapUp = true } label: {
                        Text(closedToday ? "Day closed. Change the wrap-up" : "Wrap up the day")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                ScreenSection(title: "Recent activity") {
                    if recent.isEmpty {
                        Text("Nothing yet today.")
                            .font(TypeScale.body).foregroundColor(Palette.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(recent) { AuditRow(entry: $0) }
                        Button("See the full activity log") { showLog = true }
                            .font(TypeScale.body).foregroundColor(Palette.accent)
                            .frame(minHeight: 44)
                    }
                }
                Color.clear.frame(height: 72)   // room above the + button
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.s)
        }
    }

    // MARK: glass stacks

    /// The day at a glance: big clock, the next thing on the calendar, what's owed, a countdown, and keys.
    private func dayStack(brief: Brief, now: Date, free: Int) -> some View {
        let oks = noda.approvals.count + waiting.count
        let replies = noda.mail.count + noda.texts.count
        let done = captures.doneOn(now).count
        let due = captures.items.filter { $0.status == .open && ($0.kind == .task) && ($0.due.map { $0 < Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))! } ?? false) }.count
        let next = brief.current(now: now)
        let nextAll = brief.plan.first(where: { $0.allDay })
        return GlassStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(now.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 46, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundColor(Palette.text).minimumScaleFactor(0.6).lineLimit(1)
                    Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                        .font(.system(.subheadline, weight: .semibold)).foregroundColor(Palette.textDim)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                Button { Haptics.tap(); openTab(.noda) } label: { NodaAvatar(size: 58) }
                    .buttonStyle(.plain).accessibilityLabel("Talk to Noda")
            }
            .padding(.horizontal, Space.s).padding(.top, Space.s).padding(.bottom, Space.xs)

            GlassTile {
                HStack(spacing: Space.s) {
                    MiniDate(date: now)
                    MiniClock(date: now)
                    Spacer(minLength: Space.s)
                    if let line = next ?? nextAll {
                        HStack(spacing: Space.s) {
                            RoundedRectangle(cornerRadius: 1.5).fill(PlanStyle.color(line.source)).frame(width: 3, height: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(line.title).font(.system(.subheadline, weight: .semibold))
                                    .foregroundColor(PlanStyle.color(line.source)).lineLimit(1)
                                Text(line.allDay || line.time == nil ? "All day"
                                     : Fmt.relative(start: line.time!, end: line.end, now: now))
                                    .font(.system(.footnote, weight: .medium)).monospacedDigit().foregroundColor(Palette.textDim)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        Text("Nothing next").font(.system(.subheadline, weight: .semibold)).foregroundColor(Palette.faint)
                    }
                }
            }

            GlassTile {
                HStack(alignment: .center, spacing: 0) {
                    stat("OKs", "\(oks)", Palette.Key.red)
                    stat("Replies", "\(replies)", Palette.Block.home)
                    Rectangle().fill(Palette.line).frame(width: 1, height: 34).padding(.horizontal, Space.s)
                    stat("To-do", "\(done)/\(done + due)", Palette.Block.task)
                    Spacer(minLength: Space.s)
                    TripleRing(values: [
                        (oks == 0 ? 1 : 1 / Double(oks + 1), Palette.Key.red),
                        (replies == 0 ? 1 : 1 / Double(replies + 1), Palette.Block.home),
                        (done + due == 0 ? 0 : Double(done) / Double(done + due), Palette.Block.task)])
                }
            }

            GlassTile {
                HStack(spacing: Space.m) {
                    roundButton("play.fill", "Open the day dial", Palette.now, openDial)
                    roundButton("plus", "Quick capture", Palette.text) { model.showCapture = true }
                    Spacer(minLength: Space.s)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(countdownLabel(next, now: now)).font(.system(.caption, weight: .semibold))
                            .foregroundColor(Palette.faint).lineLimit(1)
                        Text(countdown(next, now: now, free: free))
                            .font(.system(size: 36, weight: .medium, design: .rounded)).monospacedDigit()
                            .foregroundColor(Palette.now).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            GlassTile(padding: Space.s + 2) {
                HStack(spacing: 0) {
                    SquircleKey(icon: Icon.add, label: "Capture", color: Palette.Key.blue) { model.showCapture = true }
                    SquircleKey(icon: Icon.dial, label: "Day dial", color: Palette.Key.orange, action: openDial)
                    SquircleKey(icon: Icon.devices, label: "Devices", color: Palette.Key.purple) { openTab(.home) }
                    SquircleKey(icon: Icon.noda, label: "Noda", color: Palette.Key.green, count: oks + replies) { openTab(.noda) }
                    SquircleKey(icon: Icon.vault, label: "Vault", color: Palette.Key.grey, count: vault.unread) { openTab(.vault) }
                }
            }
        }
    }

    /// The hub as a device card: who it is, devices, lights, Vault and sync, how fast it answers, and tasks done.
    private func hubStack(now: Date) -> some View {
        let link = model.homeLink
        let total = home.devices.count
        let online = home.onlineCount
        let lightsOn = home.lights.filter { $0.isOn }.count
        let pending = vault.sync?.pendingChanges ?? 0
        let done = captures.doneOn(now).count
        let open = captures.items.filter { $0.status == .open && $0.kind == .task }.count
        return GlassStack {
            HStack(spacing: Space.m) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.Block.home, Palette.Key.red], startPoint: .top, endPoint: .bottom))
                    .frame(width: 22, height: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Home hub").font(.system(.title3, weight: .semibold)).foregroundColor(Palette.text)
                    HStack(spacing: 6) {
                        Chip(text: tailnet.connected ? (tailnet.address ?? "Tailnet") : "Tailnet off",
                             color: tailnet.connected ? Palette.Key.red : Palette.Key.grey)
                        Chip(text: link.signedIn ? "Noda on PS4" : "Signed out", color: Palette.Key.blue)
                    }
                }
                Spacer()
                Circle().fill(link.signedIn ? Palette.ok : Palette.faint).frame(width: 10, height: 10)
                    .accessibilityLabel(link.signedIn ? "Connected" : "Signed out")
            }
            .padding(.horizontal, Space.s).padding(.vertical, Space.xs)

            HStack(spacing: Space.s) {
                hubTile(total > 0 ? "Devices \(online)/\(total)" : "Devices", action: { openTab(.home) }) {
                    SegmentGauge(fraction: total > 0 ? Double(online) / Double(total) : 0, color: Palette.Key.red)
                }
                hubTile("Lights", action: { openTab(.home) }) {
                    HStack(spacing: 4) {
                        Text("\(lightsOn) on").font(.system(.callout, weight: .bold)).monospacedDigit()
                            .foregroundColor(.black).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.gold))
                        RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.9)).frame(width: 8, height: 24)
                    }
                }
            }
            HStack(spacing: Space.s) {
                hubTile(vault.unread == 1 ? "Vault 1 unread" : "Vault \(vault.unread) unread", action: { openTab(.vault) }) {
                    Capsule().fill(Palette.Key.blue).frame(width: 52, height: 22)
                        .overlay(Capsule().stroke(Color.white.opacity(0.3)))
                }
                hubTile(pending == 0 ? "Sync up to date" : "Sync \(pending) waiting", action: { openTab(.vault) }) {
                    CellGauge(fraction: pending == 0 ? 1 : max(0.15, 1 - Double(min(pending, 20)) / 20),
                              color: pending == 0 ? Palette.ok : Palette.gold)
                }
            }

            ForEach(home.climates) { t in
                let f = (t.state.units ?? "F").uppercased() != "C"
                let room = f ? t.state.temperature?.f : t.state.temperature?.c
                let set = f ? t.state.target?.f : t.state.target?.c
                Button { Haptics.tap(); openTab(.home) } label: {
                    GlassTile {
                        HStack {
                            Image(systemName: t.state.mode == "cool" ? "snowflake" : "thermometer.medium")
                                .font(.system(size: 20, weight: .semibold)).foregroundColor(.white)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(t.state.mode == "heat" ? Palette.Key.orange
                                                          : t.state.mode == "cool" ? Palette.Key.blue : Color.white.opacity(0.16)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.name).font(.system(.subheadline, weight: .semibold)).foregroundColor(Palette.text).lineLimit(1)
                                Text(t.state.mode == "off" || t.state.mode == nil ? "Off"
                                     : "\(t.state.mode!.capitalized) to \(set.map { "\(Int($0.rounded()))°" } ?? "--")")
                                    .font(.system(.caption, weight: .medium)).foregroundColor(Palette.textDim)
                            }
                            Spacer()
                            Text(room.map { "\(Int($0.rounded()))°" } ?? "--")
                                .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                                .foregroundColor(Palette.text)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .buttonStyle(.plain)
            }

            GlassTile {
                HStack {
                    Image(systemName: Icon.home).font(.system(size: 20, weight: .semibold)).foregroundColor(Palette.text)
                        .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.16)))
                    Spacer()
                    Text(link.roundTripMs != nil ? "Round trip" : "Updated").font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(Palette.now)
                    Text(link.roundTripMs.map { "\($0) ms" } ?? Fmt.ago(link.updatedAt, now: now))
                        .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundColor(Palette.now).lineLimit(1).minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .combine)
            }

            GlassTile {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Done today").font(.system(.subheadline, weight: .semibold)).foregroundColor(Palette.textDim)
                            Text("\(done) / \(done + open)").font(.system(size: 34, weight: .semibold, design: .rounded))
                                .monospacedDigit().foregroundColor(Palette.text)
                        }
                        Spacer()
                        Image(systemName: Icon.checkCircle).font(.system(size: 26, weight: .semibold))
                            .foregroundColor(.white).frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.Key.blue))
                    }
                    WideBar(fraction: done + open == 0 ? 0 : Double(done) / Double(done + open), color: Palette.Block.calendar)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func hubTile<G: View>(_ label: String, action: @escaping () -> Void, @ViewBuilder gauge: () -> G) -> some View {
        Button { Haptics.tap(); action() } label: {
            GlassTile {
                VStack(alignment: .leading, spacing: Space.m) {
                    gauge()
                    Text(label).font(.system(.subheadline, weight: .semibold)).foregroundColor(Palette.text)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func stat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(.caption, weight: .semibold)).foregroundColor(color)
            Text(value).font(.system(.callout, weight: .semibold)).monospacedDigit().foregroundColor(Palette.text)
        }
        .padding(.trailing, Space.m)
        .accessibilityElement(children: .combine)
    }

    private func roundButton(_ icon: String, _ label: String, _ tint: Color, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundColor(tint)
                .frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func countdownLabel(_ line: Brief.Line?, now: Date) -> String {
        guard let line, let t = line.time else { return "Free today" }
        return t <= now ? "Left on \(line.title)" : "Until \(line.title)"
    }

    /// "0:27" (hours:minutes) until the next block starts or the current one ends.
    private func countdown(_ line: Brief.Line?, now: Date, free: Int) -> String {
        guard let line, let t = line.time else { return Fmt.duration(free * 60) }
        let target = t <= now ? (line.end ?? t.addingTimeInterval(1800)) : t
        let m = max(0, Int(target.timeIntervalSince(now) / 60))
        return String(format: "%d:%02d", m / 60, m % 60)
    }

    // MARK: pieces

    /// Days of the shown month (plus the edges of the grid) that have something on them.
    private func refreshBusy() {
        let cal = Calendar.current
        let month = cal.dateInterval(of: .month, for: shownMonth ?? Date())?.start ?? cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -7, to: month)!
        var days = calendar.busyDays(from: start, days: 49)
        for e in model.home.events { if let d = e.date { days.insert(CaptureStore.key(d)) } }
        for b in model.bookings.bookings where b.isOpen { if let d = b.startDate { days.insert(CaptureStore.key(d)) } }
        for c in captures.items where c.status == .open { if let d = c.due { days.insert(CaptureStore.key(d)) } }
        busyDays = days
    }

    private func rings(brief: Brief, now: Date) -> some View {
        let oks = noda.approvals.count + waiting.count
        let replies = noda.mail.count + noda.texts.count
        let done = captures.doneOn(now).count
        let due = captures.dueToday(now).filter { $0.status == .open }.count
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.m) {
                StatusRing(icon: Icon.approve, label: "OKs", value: oks, total: 0, tint: Palette.Block.approval,
                           countsDown: true) { openTab(.noda) }
                StatusRing(icon: Icon.reply, label: "Replies", value: replies, total: 0, tint: Palette.Block.home,
                           countsDown: true) { openTab(.noda) }
                StatusRing(icon: Icon.checkCircle, label: "Tasks", value: done, total: done + due, tint: Palette.Block.task,
                           action: { if brief.unsorted > 0 { showTriage = true } })
                if !home.devices.isEmpty {
                    StatusRing(icon: Icon.devices, label: "Online", value: home.onlineCount, total: home.devices.count,
                               tint: Palette.Block.calendar) { openTab(.home) }
                }
                StatusRing(icon: Icon.inbox, label: "Vault", value: vault.unread, total: 0, tint: Palette.accent,
                           countsDown: true) { openTab(.vault) }
            }
            .padding(.vertical, 2)
        }
        .edgeFade()
    }

    @ViewBuilder private var banners: some View {
        if let fs = model.freshStart {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fs.parked > 0 ? "Welcome back. \(fs.parked) overdue \(fs.parked == 1 ? "item" : "items") moved to Parked." : (fs.occasion ?? "New week"))
                        .font(TypeScale.title).foregroundColor(Palette.text)
                    if fs.parked > 0 {
                        Text("They're not deleted. Bring back what still matters.")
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

    @ViewBuilder private func planRow(_ line: Brief.Line, now: Date) -> some View {
        let color = PlanStyle.color(line.source)
        if line.kind == .task, let id = UUID(uuidString: String(line.id.dropFirst(4))),
           let item = captures.items.first(where: { $0.id == id }) {
            HStack(alignment: .top, spacing: 0) {
                CaptureRow(item: item, onToggle: { captures.setDone(id, item.status != .done) }, onOpen: { openItem = id })
            }
            .block(color)
        } else {
            let running = line.time.map { $0 <= now } ?? false && !line.allDay
            VStack(alignment: .leading, spacing: 3) {
                titleWithTag(line.title, tag: PlanStyle.tag(line.source))
                    .fixedSize(horizontal: false, vertical: true)
                if line.allDay || line.time == nil {
                    Text("All day").font(TypeScale.body).foregroundColor(Palette.textDim)
                } else if let t = line.time {
                    (Text(Fmt.range(t, line.end) + ", ").foregroundColor(Palette.textDim)
                     + Text(Fmt.relative(start: t, end: line.end, now: now)).foregroundColor(running ? Palette.accent : Palette.textDim))
                        .font(TypeScale.body).monospacedDigit()
                }
                if let d = line.detail {
                    Text(d).font(TypeScale.caption).foregroundColor(Palette.faint)
                        .padding(.horizontal, Space.s).padding(.vertical, 2)
                        .background(Capsule().fill(color.opacity(0.18)))
                }
            }
            .block(color, lit: running)
            .accessibilityElement(children: .combine)
        }
    }

    private func showAhead(now: Date, remaining: Int) -> Bool {
        Calendar.current.component(.hour, from: now) >= 19 || remaining == 0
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
}

/// Colour and #tag for each source of a plan line.
enum PlanStyle {
    static func color(_ s: Brief.Line.Source) -> Color {
        switch s {
        case .calendar: return Palette.Block.calendar
        case .home: return Palette.Block.home
        case .booking: return Palette.Block.booking
        case .task: return Palette.Block.task
        }
    }
    static func tag(_ s: Brief.Line.Source) -> String {
        switch s { case .calendar: return "calendar"; case .home: return "home"; case .booking: return "booking"; case .task: return "task" }
    }
}

/// Tomorrow, once today winds down: first start, counts, committed hours, or that it's empty.
struct AheadCard: View {
    let brief: Brief
    var body: some View {
        let timed = brief.timed
        let first = timed.first?.time
        let minutes = timed.reduce(0) { sum, l in
            guard let a = l.time else { return sum }
            return sum + Int(((l.end ?? a.addingTimeInterval(1800)).timeIntervalSince(a)) / 60)
        }
        let bookings = brief.plan.filter { $0.source == .booking }.count
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 6) {
                Image(systemName: Icon.ahead).font(.system(.caption, weight: .semibold))
                Text("Tomorrow").font(.system(.footnote, weight: .semibold))
            }
            .foregroundColor(Palette.now)
            if brief.plan.isEmpty {
                Text("Nothing planned yet.").font(TypeScale.title).foregroundColor(Palette.text)
            } else {
                if let first {
                    (Text("Starts ").foregroundColor(Palette.textDim)
                     + Text(first.formatted(date: .omitted, time: .shortened)).foregroundColor(Palette.text).bold())
                        .font(TypeScale.title).monospacedDigit()
                }
                HStack(spacing: Space.m) {
                    stat("\(brief.plan.filter { $0.kind == .event }.count)", "events")
                    stat("\(brief.plan.filter { $0.kind == .task }.count)", "tasks")
                    if bookings > 0 { stat("\(bookings)", bookings == 1 ? "session" : "sessions", tint: Palette.Block.booking) }
                    if minutes > 0 { stat(Fmt.duration(minutes * 60), "booked") }
                }
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.row + 2, style: .continuous).fill(Palette.screen))
        .overlay(RoundedRectangle(cornerRadius: Radius.row + 2, style: .continuous).stroke(Palette.now.opacity(0.35)))
        .accessibilityElement(children: .combine)
    }

    private func stat(_ value: String, _ label: String, tint: Color = Palette.text) -> some View {
        (Text(value).foregroundColor(tint).bold() + Text(" " + label).foregroundColor(Palette.faint))
            .font(TypeScale.caption).monospacedDigit()
    }
}

struct ProposalRow: View {
    let proposal: Proposal
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: proposal.remindOnly ? Icon.checklist : Icon.approve)
                .font(.system(.body, weight: .medium))
                .foregroundColor(proposal.remindOnly ? Palette.gold : Palette.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(proposal.request.summary).font(TypeScale.title).foregroundColor(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(proposal.request.provenance.label) · \(Fmt.ago(proposal.createdAt))")
                    .font(TypeScale.caption).foregroundColor(Palette.faint)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(.caption, weight: .semibold)).foregroundColor(Palette.faint)
        }
        .row()
        .contentShape(Rectangle())
    }
}
