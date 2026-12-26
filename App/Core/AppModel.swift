import Combine
import Foundation
import LocalAuthentication
import SwiftUI
import TrustKit
import UIKit

/// Face ID / passcode lock. Locks on cold launch and after the app has been in the background
/// longer than the grace period. Uses deviceOwnerAuthentication so a failed Face ID falls back
/// to the passcode instead of leaving you stuck.
@MainActor
final class AppLock: ObservableObject {
    @AppStorage("lock.enabled") var enabled = true
    @AppStorage("lock.graceSeconds") var graceSeconds = 60
    @Published private(set) var locked: Bool
    @Published private(set) var failed = false
    @Published private(set) var authenticating = false
    private var backgroundedAt: Date?

    init() {
        let on = UserDefaults.standard.object(forKey: "lock.enabled") as? Bool ?? true
        locked = on && AppLock.available
    }

    static var available: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    func didEnterBackground() { backgroundedAt = Date() }

    func willBecomeActive() {
        guard enabled, AppLock.available, let at = backgroundedAt else { return }
        if Date().timeIntervalSince(at) > Double(graceSeconds) { locked = true; failed = false }
        backgroundedAt = nil
    }

    func unlock() {
        guard locked, !authenticating else { return }
        guard AppLock.available else { locked = false; return }
        authenticating = true
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Use Passcode"
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your Home and Vault controls") { ok, _ in
            Task { @MainActor in
                self.authenticating = false
                if ok { self.locked = false; self.failed = false } else { self.failed = true }
            }
        }
    }

    func setEnabled(_ on: Bool) {
        objectWillChange.send()
        enabled = on
        if !on { locked = false }
    }
}

struct FreshStartNote: Equatable {
    let parked: Int
    let occasion: String?
}

@MainActor
final class AppModel: ObservableObject {
    let homeLink = Link(target: .home)
    let vaultLink = Link(target: .vault)
    let home: HomeStore
    let bookings: BookingStore
    let noda: NodaStore
    let fitness: FitnessStore
    let vault: VaultStore
    let money: MoneyStore
    let tailnet = Tailnet()
    let lock = AppLock()
    let actions = ActionCenter()
    let captures = CaptureStore.shared
    let calendar = CalendarReader.shared
    /// The running app's model, if the UI is up (Siri intents can run without it).
    private(set) static weak var current: AppModel?
    private(set) var auditSync: AuditSync!
    /// Set when you come back after a few days away: how many overdue items were parked.
    @Published var freshStart: FreshStartNote?
    /// The quick-capture sheet (the + key, the widget and ombremote://capture open it).
    @Published var showCapture = false
    /// A tab a link or Siri asked for; RootView switches to it.
    @Published var requestedTab: AppTab?

    @Published var target: Target {
        didSet { UserDefaults.standard.set(target.rawValue, forKey: "ui.target"); kick() }
    }
    @Published var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// Asks once per launch to switch a signed-in server to Face ID passkey sign-in.
    @Published var showPasskeySetup = false
    private var passkeyPromptedThisLaunch = false
    /// A pairing link waiting for you to confirm it (see PairRequest).
    @Published var pendingPair: PairRequest?
    private var syncedFromHomeThisLaunch = false

    private var poller: Task<Void, Never>?
    private var powerObserver: NSObjectProtocol?
    private var forwards: Set<AnyCancellable> = []

    init() {
        home = HomeStore(link: homeLink, actions: actions)
        bookings = BookingStore(link: homeLink, actions: actions)
        noda = NodaStore(link: homeLink, actions: actions)
        fitness = FitnessStore(link: homeLink, actions: actions)
        vault = VaultStore(link: vaultLink, homeLink: homeLink, actions: actions)
        money = MoneyStore(link: homeLink)
        target = Target(rawValue: UserDefaults.standard.string(forKey: "ui.target") ?? "") ?? .home
        // Re-render the device frame when either connection changes (sign-in, address, status).
        let sources: [ObservableObjectPublisher] = [homeLink.objectWillChange, vaultLink.objectWillChange, vault.objectWillChange,
                                                    captures.objectWillChange, calendar.objectWillChange]
        for l in sources {
            l.sink { [weak self] _ in
                Task { @MainActor in self?.objectWillChange.send() }
            }.store(in: &forwards)
        }
        // Refresh as soon as the built-in Tailscale connection comes up.
        tailnet.$state.removeDuplicates().dropFirst().sink { [weak self] st in
            guard st == .running else { return }
            Task { @MainActor in
                guard let self else { return }
                await self.syncFromHome()
                await self.refreshActive()
            }
        }.store(in: &forwards)
        actions.register("auth.signOut") { [weak self] p in
            guard let self, let t = p["target"].flatMap(Target.init(rawValue:)) else { return .failed }
            await self.endSession(t)
            return .init(ok: true)
        }
        actions.register("auth.removePasskey") { [weak self] p in
            guard let self, let t = p["target"].flatMap(Target.init(rawValue:)) else { return .failed }
            await self.deletePasskey(t)
            return .init(ok: true)
        }
        // A background refresh pulls new data so the next digest is current.
        Notifier.shared.backgroundWork = { [weak self] in
            guard let self else { return }
            await self.home.refresh()
            await self.bookings.refresh()
            await self.vault.refresh()
            await self.noda.refresh()
            await self.fitness.refresh()
        }
        auditSync = AuditSync(actions: actions, link: homeLink)
        // The 7:00 notification carries the brief, built from what's on the phone when it's scheduled.
        Notifier.shared.briefLines = { [weak self] day in
            guard let self else { return [] }
            return Brief.build(model: self, calendar: self.calendar, captures: self.captures, now: day).notificationLines
        }
        // ActionCenter changes (new proposals, the undo toast) redraw the app and queue a log backup.
        actions.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.objectWillChange.send()
                self?.auditSync.schedule()
            }
        }.store(in: &forwards)
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                self.restartPolling()
            }
        }
        AppModel.current = self
        if UserDefaults.standard.bool(forKey: Self.pendingCaptureKey) {
            UserDefaults.standard.removeObject(forKey: Self.pendingCaptureKey)
            showCapture = true
        }
    }

    static let pendingCaptureKey = "capture.pendingOpen"

    func link(_ t: Target) -> Link { t == .home ? homeLink : vaultLink }
    var activeLink: Link { link(target) }

    /// Poll only while the app is in the foreground. Low Power Mode slows it down 4x.
    private var interval: UInt64 { (lowPower ? 60 : 15) * 1_000_000_000 }

    func refreshActive() async {
        tailnet.recheck()
        switch target {
        case .home: await home.refresh()
        case .vault: await vault.refresh()
        }
        await noda.refresh()
        await fitness.refresh()
    }

    private func kick() { Task { await refreshActive() } }

    func resume() {
        tailnet.resume()
        lock.willBecomeActive()
        restartPolling()
        maybePromptPasskey()
        if !syncedFromHomeThisLaunch { Task { await syncFromHome() } }
        calendar.reload()
        checkFreshStart()
        let n = Notifier.shared
        n.checkFocusExpiry()
        Task {
            if homeLink.signedIn || vaultLink.signedIn { await n.requestAuthorization() } else { await n.refreshAuthorization() }
            await n.rescheduleDigests()
            await auditSync.run()
        }
    }

    /// Fresh-start mode: after 3+ days away, park what went overdue so Today shows only today.
    /// Parked items wait in the weekly review; nothing is deleted.
    private func checkFreshStart(now: Date = Date()) {
        let before = captures.touch(now)
        let key = CaptureStore.key(now)
        if FreshStart.isReturning(lastActive: before, now: now), captures.freshStartShownFor != key {
            let (items, n) = FreshStart.park(captures.items, now: now)
            if n > 0 { captures.replaceAll(items) }
            captures.freshStartShownFor = key
            freshStart = FreshStartNote(parked: n, occasion: FreshStart.occasion(now))
        } else if freshStart == nil, captures.freshStartShownFor != key, let o = FreshStart.occasion(now) {
            captures.freshStartShownFor = key
            freshStart = FreshStartNote(parked: 0, occasion: o)
        }
    }

    func pause() {
        Notifier.shared.scheduleBackgroundRefresh()
        tailnet.pause()
        SensitiveGate.shared.lockAll()
        lock.didEnterBackground()
        poller?.cancel()
        poller = nil
        home.persist()
        vault.persist()
        fitness.persist()
    }

    private func restartPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.lock.locked { await self.refreshActive() }
                try? await Task.sleep(nanoseconds: self.interval)
            }
        }
    }

    func signIn(_ t: Target, username: String, password: String, alsoOther: Bool) async throws {
        let l = link(t)
        await l.applyAddress()
        try await BackgroundGuard.run("omb.signin") {
            try await l.client.signIn(username: username, password: password)
        }
        l.signedIn = true
        l.phase = .idle
        UserDefaults.standard.set(username, forKey: "username.\(t.rawValue)")
        if alsoOther {
            let other = link(t == .home ? .vault : .home)
            if other.isConfigured, !other.signedIn {
                await other.applyAddress()
                if (try? await other.client.signIn(username: username, password: password)) != nil {
                    other.signedIn = true
                    UserDefaults.standard.set(username, forKey: "username.\(other.target.rawValue)")
                }
            }
        }
        await syncFromHome()
        await refreshActive()
        passkeyPromptedThisLaunch = false
        maybePromptPasskey()
    }

    // MARK: passkeys

    func hasPasskey(_ t: Target) -> Bool { Passkey.info(t) != nil }

    /// Signed-in servers that still use a password.
    var serversWithoutPasskey: [Target] {
        Target.allCases.filter { link($0).signedIn && Passkey.info($0) == nil }
    }

    func maybePromptPasskey() {
        guard !passkeyPromptedThisLaunch, !lock.locked, Passkey.available, !serversWithoutPasskey.isEmpty else { return }
        passkeyPromptedThisLaunch = true
        showPasskeySetup = true
    }

    /// One Face ID check, then a passkey for every signed-in server that doesn't have one.
    /// Returns the servers that failed.
    func setUpPasskeys() async throws -> [Target] {
        let targets = serversWithoutPasskey
        guard !targets.isEmpty else { return [] }
        let ctx: LAContext
        do { ctx = try await Passkey.authenticate(reason: "Turn on Face ID sign-in for Home and Vault") }
        catch Passkey.Failure.cancelled { throw APIError.cancelled }
        catch { throw APIError.passkeyUnavailable }
        var failed: [Target] = []
        for t in targets {
            let l = link(t)
            do {
                let id = try await BackgroundGuard.run("omb.passkey") {
                    try await l.client.registerPasskey(name: UIDevice.current.name, context: ctx)
                }
                let user = UserDefaults.standard.string(forKey: "username.\(t.rawValue)") ?? ""
                Passkey.saveInfo(.init(credentialID: id, username: user, createdAt: Date()), t)
            } catch {
                failed.append(t)
            }
        }
        return failed
    }

    /// Face ID sign-in. Signs in to the other server too when it also has a passkey and is signed out.
    func signInWithPasskey(_ t: Target) async throws {
        guard Passkey.info(t) != nil else { throw APIError.signedOut }
        let ctx: LAContext
        do { ctx = try await Passkey.authenticate(reason: "Sign in to \(t.title)") }
        catch Passkey.Failure.cancelled { throw APIError.cancelled }
        catch { throw APIError.passkeyUnavailable }
        for target in [t, t == .home ? Target.vault : Target.home] {
            let l = link(target)
            guard let info = Passkey.info(target), l.isConfigured, !l.signedIn else { continue }
            await l.applyAddress()
            do {
                try await BackgroundGuard.run("omb.passkey") { try await l.client.signInWithPasskey(info, context: ctx) }
                l.signedIn = true
                l.phase = .idle
            } catch {
                if (error as? APIError) == .passkeyRejected { Passkey.remove(target) }
                if target == t { throw error }
            }
        }
        await syncFromHome()
        await refreshActive()
    }

    /// Removes the passkey from the server (if we can reach it) and from this iPhone.
    func removePasskey(_ t: Target) async {
        await actions.submit(ActionRequest(kind: .removeCredential, action: "auth.removePasskey", params: ["target": t.rawValue],
                                           summary: "Remove the \(t.title) passkey from this iPhone and the server"))
    }

    private func deletePasskey(_ t: Target) async {
        let l = link(t)
        if l.signedIn, let info = Passkey.info(t) {
            struct Key: Decodable { let id: String; let credentialId: String }
            struct Keys: Decodable { let passkeys: [Key] }
            if let keys: Keys = try? await l.client.get("auth/passkeys"),
               let mine = keys.passkeys.first(where: { $0.credentialId == info.credentialID }) {
                try? await l.client.delete("auth/passkeys/\(mine.id)")
            }
        }
        Passkey.remove(t)
        objectWillChange.send()
    }

    func signOut(_ t: Target) async {
        await actions.submit(ActionRequest(kind: .signOut, action: "auth.signOut", params: ["target": t.rawValue],
                                           summary: "Sign out of \(t.title) and end the session on the server"))
    }

    /// Ends a session without logging (used when the address changes, which is its own step).
    private func endSession(_ t: Target) async {
        let l = link(t)
        await l.client.signOut()
        l.signedIn = false
        l.phase = .idle
        if t == .home { home.clear(); bookings.clear(); noda.clear(); fitness.clear() } else { vault.clear() }
    }

    func setAddress(_ t: Target, _ value: String) async {
        let l = link(t)
        guard value != l.address else { return }
        if let a = try? APIClient.normalize(value), a == (try? APIClient.normalize(l.address)) {
            l.address = value; return             // same server, just written differently
        }
        if l.signedIn { await endSession(t) }     // a session is tied to one server
        Passkey.remove(t)                         // and so is its passkey
        l.address = value
        await l.applyAddress()
    }

    // MARK: addresses from $ØMB Home

    /// Called for ombremote:// links. Nothing changes until you confirm (RootView shows the dialog).
    func open(_ url: URL) {
        if url.host == "capture" { showCapture = true; return }
        if url.host == "noda" { requestedTab = .noda; return }
        if url.host == "today" { requestedTab = .glance; return }
        guard let req = PairRequest(url: url) else { return }
        pendingPair = req
    }

    func confirmPair() async {
        guard let req = pendingPair else { return }
        pendingPair = nil
        if let u = req.user { UserDefaults.standard.set(u, forKey: "pair.username") }
        if let h = req.home { await setAddress(.home, h) }
        if let v = req.vault { await setAddress(.vault, v) }
        target = .home
        Haptics.success()
    }

    /// Home is the source of truth for where Vault lives. Asks the hub once per launch (and after
    /// each Home sign-in) and fills in the Vault address. A signed-in Vault is never moved silently:
    /// changing it ends that session, so that only happens through a pairing link you confirm.
    func syncFromHome() async {
        guard homeLink.isConfigured, homeLink.signedIn else { return }
        guard let cfg: RemoteConfig = try? await homeLink.client.get("remote/config") else { return }
        syncedFromHomeThisLaunch = true
        if let u = cfg.username, !u.isEmpty { UserDefaults.standard.set(u, forKey: "pair.username") }
        guard let raw = cfg.vaultUrl, let v = PairRequest.tailnetURL(raw) else { return }
        let current = try? APIClient.normalize(vaultLink.address)
        if current == (try? APIClient.normalize(v)) { return }
        if !vaultLink.signedIn { await setAddress(.vault, v) }
    }
}
