import SwiftUI
import TrustKit

/// The device: a status strip, the screen, and one row of keys under your thumb. Noda is the front;
/// Home and Vault are the doors into the two servers, with their screens along the top of the glass.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    @SceneStorage("ui.homeMode") private var homeMode = HomeMode.devices.rawValue
    @SceneStorage("ui.vaultMode") private var vaultMode = VaultMode.status.rawValue
    @SceneStorage("ui.remoteDevice") private var remoteDeviceID = ""
    @SceneStorage("ui.section") private var tabRaw = AppTab.noda.rawValue
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Palette.shell.ignoresSafeArea()
            VStack(spacing: Space.m) {
                HStack(spacing: Space.s) {
                    LCDStrip(link: shownLink)
                    Button { Haptics.tap(); showSettings = true } label: {
                        Image(systemName: Icon.settings).font(.system(.body, weight: .medium))
                            .foregroundColor(Palette.textDim).frame(width: 48, height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Settings")
                }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .sheet(isPresented: $model.showPasskeySetup) { PasskeySetupSheet() }
                ScreenFrame { screen }
                UndoToast(actions: model.actions)
                KeyDeck(noda: model.noda, tab: modeBinding($tabRaw, fallback: AppTab.noda))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .padding(.horizontal, Space.m)
            .padding(.top, Space.s)
            .padding(.bottom, Space.xs)

            if lock.locked { LockScreen().transition(.opacity) }
            // Covers the UI in the app switcher, Control Center and Notification Center snapshots.
            if scenePhase != .active && !lock.locked { PrivacyCover() }
        }
        .animation(.easeOut(duration: 0.2), value: lock.locked)
        .onAppear { model.resume() }
        .onChange(of: model.requestedTab) { t in
            if let t { tabRaw = t.rawValue; model.requestedTab = nil }
        }     // scenePhase doesn't report the first .active on cold launch
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: captureShown) { QuickCaptureSheet(store: model.captures) }
        .confirmationDialog("Use these $ØMB servers?", isPresented: pairShown, titleVisibility: .visible) {
            Button("Use these servers") { Task { await model.confirmPair() } }
            Button("Cancel", role: .cancel) { model.pendingPair = nil }
        } message: { Text(pairMessage) }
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

    private var tab: AppTab { AppTab(rawValue: tabRaw) ?? .noda }
    /// Noda lives on the Home hub.
    private var shownLink: Link { tab == .noda ? model.homeLink : model.activeLink }

    @ViewBuilder private var screen: some View {
        let link = shownLink
        if tab == .today {
            TodayScreen(actions: model.actions, captures: model.captures, calendar: model.calendar)
        } else if !link.isConfigured || !link.signedIn {
            SignInScreen(link: link).id(link.target)
        } else if tab == .noda {
            NodaScreen(store: model.noda)
        } else {
            VStack(spacing: Space.m) {
                strip
                serverScreen
            }
        }
    }

    @ViewBuilder private var strip: some View {
        switch model.target {
        case .home:
            SectionStrip(selection: modeBinding($homeMode, fallback: HomeMode.devices), title: \.title, icon: \.icon)
        case .vault:
            SectionStrip(selection: modeBinding($vaultMode, fallback: VaultMode.status), title: \.title, icon: \.icon,
                         count: { $0 == .inbox ? model.vault.unread : 0 })
        }
    }

    @ViewBuilder private var serverScreen: some View {
        Group {
            switch model.target {
            case .home:
                switch HomeMode(rawValue: homeMode) ?? .devices {
                case .devices: DevicesScreen(store: model.home, openRemote: { id in
                    remoteDeviceID = id; homeMode = HomeMode.remote.rawValue })
                case .remote: RemoteScreen(store: model.home, selectedID: $remoteDeviceID)
                case .list: ListScreen(store: model.home)
                case .agenda: AgendaScreen(store: model.home)
                case .bookings: BookingsScreen(store: model.bookings)
                }
            case .vault:
                switch VaultMode(rawValue: vaultMode) ?? .status {
                case .status: StatusScreen(store: model.vault)
                case .inbox: InboxScreen(store: model.vault)
                case .activity: ActivityScreen(store: model.vault)
                }
            }
        }
    }

    private func modeBinding<M: RawRepresentable>(_ raw: Binding<String>, fallback: M) -> Binding<M> where M.RawValue == String {
        Binding(get: { M(rawValue: raw.wrappedValue) ?? fallback }, set: { raw.wrappedValue = $0.rawValue })
    }
}

/// The glass. Corner radius and padding define every nested radius (see Radius).
struct ScreenFrame<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(Radius.screenPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous).fill(Palette.screen))
            .overlay(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous).stroke(Palette.line))
            .clipShape(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous))
    }
}

/// Status readout: which server, tailnet state, round trip and data age. The only monospace in the app.
struct LCDStrip: View {
    @ObservedObject var link: Link
    @EnvironmentObject private var tailnet: Tailnet
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: Space.s) {
                    Text(link.target.title.uppercased()).font(TypeScale.lcd(13, .bold)).foregroundColor(Palette.accent)
                    Text(link.host).font(TypeScale.lcd(11)).foregroundColor(Palette.textDim).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: Space.s)
                    tailnetBadge
                }
                HStack(spacing: Space.s) {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                    Text(statusText(now: ctx.date)).font(TypeScale.lcd(11)).foregroundColor(Palette.textDim)
                        .monospacedDigit().lineLimit(1)
                    Spacer(minLength: 0)
                    if model.lowPower {
                        Text("LOW POWER").font(TypeScale.lcd(10, .semibold)).foregroundColor(Palette.gold)
                    }
                }
                ScanBar(active: link.isLoading)
            }
            .padding(.horizontal, Space.m)
            .padding(.top, Space.s)
            .padding(.bottom, Space.xs)
            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.lcd))
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
        }
        .accessibilityElement(children: .combine)
    }

    private var tailnetBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: tailnet.connected ? "lock.fill" : "lock.open")
                .font(.system(.caption2, weight: .semibold))
            Text(tailnetText)
                .font(TypeScale.lcd(11, .semibold)).monospacedDigit()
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
        switch link.phase {
        case .ok: return Palette.ok
        case .failed: return Palette.danger
        case .loading: return Palette.gold
        case .idle: return Palette.faint
        }
    }

    private func statusText(now: Date) -> String {
        if !link.signedIn { return "SIGNED OUT" }
        let age = "UPDATED " + Fmt.ago(link.updatedAt, now: now).uppercased()
        switch link.phase {
        case .loading: return "SYNCING · " + age
        case .failed(let e): return (e == .offTailnet ? "NO TAILNET" : "NO LINK") + " · " + age
        default:
            if let ms = link.roundTripMs { return String(format: "%4d MS · ", ms) + age }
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
            Palette.shell.ignoresSafeArea()
            Text("NODA").font(.system(.largeTitle, weight: .bold)).foregroundColor(Palette.accent)
        }
    }
}

struct LockScreen: View {
    @EnvironmentObject private var lock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        ZStack {
            Palette.shell.ignoresSafeArea()
            VStack(spacing: Space.l) {
                Spacer()
                Text("NODA").font(.system(.largeTitle, weight: .bold)).foregroundColor(Palette.accent)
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
