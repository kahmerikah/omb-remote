import SwiftUI
import TrustKit

/// Glance layout: the wordmark up top with Settings and the Day Dial either side, a one-line connection status,
/// the screen, and a tab bar (Glance, Noda, Home, Vault) with a raised + for quick capture.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("ui.homeMode") private var homeMode = HomeMode.devices.rawValue
    @SceneStorage("ui.vaultMode") private var vaultMode = VaultMode.status.rawValue
    @SceneStorage("ui.remoteDevice") private var remoteDeviceID = ""
    @SceneStorage("ui.section") private var tabRaw = AppTab.glance.rawValue
    @State private var showSettings = false
    @State private var showDial = false

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 0) {
                header
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .sheet(isPresented: $model.showPasskeySetup) { PasskeySetupSheet() }
                screen
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .bottom) { UndoToast(actions: model.actions).padding(.horizontal, Space.m) }
                TabBar(noda: model.noda, vault: model.vault, tab: Binding(get: { tab }, set: { select($0) }),
                       capture: { model.showCapture = true })
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }

            if lock.locked { LockScreen().transition(.opacity) }
            // Covers the UI in the app switcher, Control Center and Notification Center snapshots.
            if scenePhase != .active && !lock.locked { PrivacyCover() }
        }
        .animation(.easeOut(duration: 0.2), value: lock.locked)
        .onAppear {
            if tabRaw == "life" { tabRaw = (model.target == .home ? AppTab.home : AppTab.vault).rawValue }
            model.resume()
        }
        .onChange(of: model.requestedTab) { t in
            if let t { select(t); model.requestedTab = nil }
        }     // scenePhase doesn't report the first .active on cold launch
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: captureShown) { QuickCaptureSheet(store: model.captures) }
        .fullScreenCover(isPresented: dialShown) {
            DayDialView(captures: model.captures, calendar: model.calendar, noda: model.noda, vault: model.vault,
                        openTab: { t in select(t) })
                .environmentObject(model)
        }
        .confirmationDialog("Use these $ØMB servers?", isPresented: pairShown, titleVisibility: .visible) {
            Button("Use these servers") { Task { await model.confirmPair() } }
            Button("Cancel", role: .cancel) { model.pendingPair = nil }
        } message: { Text(pairMessage) }
    }

    private var header: some View {
        VStack(spacing: 2) {
            HStack {
                headerButton(Icon.settings, "Settings") { showSettings = true }
                Spacer()
                Wordmark()
                Spacer()
                headerButton(Icon.dial, "Day dial") { showDial = true }
            }
            StatusLine(link: shownLink)
                .padding(.horizontal, Space.l)
        }
        .padding(.horizontal, Space.xs)
        .padding(.bottom, Space.s)

    }

    private func headerButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: icon).font(.system(.body, weight: .medium))
                .foregroundColor(Palette.textDim)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.screen))
                .overlay(Circle().stroke(Palette.line))
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func select(_ t: AppTab) {
        if let server = t.server, model.target != server { model.target = server }
        tabRaw = t.rawValue
    }

    private var dialShown: Binding<Bool> {
        Binding(get: { showDial && !lock.locked }, set: { showDial = $0 })
    }

    private var captureShown: Binding<Bool> {
        Binding(get: { model.showCapture && !lock.locked }, set: { model.showCapture = $0 })
    }

    /// Waits for the lock screen so a pairing link can't be accepted on a locked phone.
    private var pairShown: Binding<Bool> {
        Binding(get: { model.pendingPair != nil && !lock.locked },
                set: { if !$0 { model.pendingPair = nil } })
    }

    private var pairMessage: String {
        guard let p = model.pendingPair else { return "" }
        var lines: [String] = []
        for (t, v) in [(Target.home, p.home), (Target.vault, p.vault)] {
            guard let v, let host = URL(string: v)?.host else { continue }
            let l = model.link(t)
            let same = (try? APIClient.normalize(l.address)) == (try? APIClient.normalize(v))
            lines.append("\(t.title): \(host)" + (!same && l.signedIn ? " (signs you out of the current one)" : ""))
        }
        return lines.joined(separator: "\n")
    }

    private var tab: AppTab { AppTab(rawValue: tabRaw) ?? .glance }
    /// Noda lives on the Home hub; Glance shows the server you used last.
    private var shownLink: Link {
        switch tab {
        case .noda: return model.homeLink
        case .home: return model.homeLink
        case .vault: return model.vaultLink
        case .glance, .planner: return model.activeLink
        case .money: return model.homeLink
        }
    }

    @ViewBuilder private var screen: some View {
        let link = shownLink
        if tab == .money {
            MoneyScreen(store: model.money).sensitive(.money)
        } else if tab == .planner {
            PlannerScreen(captures: model.captures, calendar: model.calendar, capture: { model.showCapture = true })
        } else if tab == .glance {
            TodayScreen(actions: model.actions, captures: model.captures, calendar: model.calendar,
                        noda: model.noda, home: model.home, vault: model.vault, fitness: model.fitness, openTab: { select($0) },
                        openDial: { showDial = true })
        } else if !link.isConfigured || !link.signedIn {
            SignInScreen(link: link).id(link.target).padding(Space.l)
        } else if tab == .noda {
            NodaScreen(store: model.noda).padding(.horizontal, Space.l).padding(.top, Space.m).padding(.bottom, Space.s)
        } else {
            VStack(spacing: Space.m) {
                strip
                serverScreen.padding(.horizontal, Space.l)
            }
            .padding(.top, Space.s)
        }
    }

    @ViewBuilder private var strip: some View {
        switch tab {
        case .vault:
            SectionStrip(selection: modeBinding($vaultMode, fallback: VaultMode.status), title: \.title, icon: \.icon,
                         count: { $0 == .inbox ? model.vault.unread : 0 })
        default:
            SectionStrip(selection: modeBinding($homeMode, fallback: HomeMode.devices), title: \.title, icon: \.icon)
        }
    }

    @ViewBuilder private var serverScreen: some View {
        Group {
            switch tab {
            case .vault:
                switch VaultMode(rawValue: vaultMode) ?? .status {
                case .status: StatusScreen(store: model.vault)
                case .inbox: InboxScreen(store: model.vault)
                case .activity: ActivityScreen(store: model.vault)
                }
            default:
                switch HomeMode(rawValue: homeMode) ?? .devices {
                case .devices: DevicesScreen(store: model.home, openRemote: { id in
                    remoteDeviceID = id; homeMode = HomeMode.remote.rawValue })
                case .remote: RemoteScreen(store: model.home, selectedID: $remoteDeviceID)
                case .list: ListScreen(store: model.home)
                case .agenda: AgendaScreen(store: model.home)
                case .bookings: BookingsScreen(store: model.bookings)
                case .fitness: FitnessScreen(store: model.fitness)
                }
            }
        }
    }

    private func modeBinding<M: RawRepresentable>(_ raw: Binding<String>, fallback: M) -> Binding<M> where M.RawValue == String {
        Binding(get: { M(rawValue: raw.wrappedValue) ?? fallback }, set: { raw.wrappedValue = $0.rawValue })
    }
}

/// One line under the wordmark: which server, whether it answers, round trip, data age and the tailnet.
/// The only monospace in the app, with a thin sweep while a request is in flight.
struct StatusLine: View {
    @ObservedObject var link: Link
    @EnvironmentObject private var tailnet: Tailnet
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                    Text(link.target.title.uppercased()).font(TypeScale.lcd(10, .bold)).foregroundColor(Palette.now)
                    Text(statusText(now: ctx.date)).font(TypeScale.lcd(10)).foregroundColor(Palette.faint)
                        .monospacedDigit().lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: Space.xs)
                    if model.lowPower {
                        Text("LOW POWER").font(TypeScale.lcd(10, .semibold)).foregroundColor(Palette.gold)
                    }
                    tailnetBadge
                }
                ScanBar(active: link.isLoading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var tailnetBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: tailnet.connected ? "lock.fill" : "lock.open")
                .font(.system(size: 9, weight: .semibold))
            Text(tailnetText).font(TypeScale.lcd(10, .semibold)).monospacedDigit().lineLimit(1)
        }
        .foregroundColor(tailnet.connected ? Palette.ok : Palette.gold)
    }

    private var tailnetText: String {
        switch tailnet.state {
        case .running: return tailnet.address ?? "TAILNET"
        case .starting: return "CONNECTING"
        case .needsLogin, .needsApproval: return "TAILNET SIGN-IN"
        case .off, .failed: return "TAILNET OFF"
        }
    }

    private var dotColor: Color {
        if !link.signedIn { return Palette.faint }
        switch link.phase {
        case .ok: return Palette.ok
        case .failed: return Palette.danger
        case .loading: return Palette.gold
        case .idle: return Palette.faint
        }
    }

    private func statusText(now: Date) -> String {
        if !link.signedIn { return "SIGNED OUT" }
        let age = Fmt.ago(link.updatedAt, now: now).uppercased()
        switch link.phase {
        case .loading: return "SYNCING · " + age
        case .failed(let e): return (e == .offTailnet ? "NO TAILNET" : "NO LINK") + " · " + age
        default:
            if let ms = link.roundTripMs { return "\(ms) MS · " + age }
            return age
        }
    }
}

/// A thin sweep under the LCD while a request is in flight.
struct ScanBar: View {
    let active: Bool
    @State private var phase: CGFloat = -0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line).frame(height: 2)
                if active {
                    Capsule().fill(Palette.accent)
                        .frame(width: reduceMotion ? geo.size.width : geo.size.width * 0.3, height: 2)
                        .offset(x: reduceMotion ? 0 : geo.size.width * phase)
                        .opacity(reduceMotion ? 0.6 : 1)
                }
            }
        }
        .frame(height: 2)
        .onChange(of: active) { on in animate(on) }
        .onAppear { animate(active) }
    }
    private func animate(_ on: Bool) {
        guard on, !reduceMotion else { phase = -0.3; return }
        phase = -0.3
        withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { phase = 1.0 }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Backdrop()
            Wordmark(size: 40)
        }
    }
}

struct LockScreen: View {
    @EnvironmentObject private var lock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: Space.l) {
                Spacer()
                Wordmark(size: 40)
                Text(lock.failed ? "Face ID didn't match. Try again or use your passcode." : "Locked")
                    .font(TypeScale.body).foregroundColor(Palette.textDim).multilineTextAlignment(.center)
                Spacer()
                Button { lock.unlock() } label: {
                    Label("Unlock", systemImage: Icon.lock)
                }
                .buttonStyle(PrimaryButtonStyle(busy: lock.authenticating))
                .padding(.horizontal, Space.xl)
                .padding(.bottom, Space.xl)
            }
        }
        // Prompt automatically, but only once the app is really in front (not during a call banner).
        .onAppear { if scenePhase == .active { lock.unlock() } }
        .onChange(of: scenePhase) { phase in if phase == .active { lock.unlock() } }
    }
}
