import Combine
import Foundation
import LocalAuthentication
import SwiftUI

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

@MainActor
final class AppModel: ObservableObject {
    let homeLink = Link(target: .home)
    let vaultLink = Link(target: .vault)
    let home: HomeStore
    let vault: VaultStore
    let tailnet = Tailnet()
    let lock = AppLock()

    @Published var target: Target {
        didSet { UserDefaults.standard.set(target.rawValue, forKey: "ui.target"); kick() }
    }
    @Published var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var poller: Task<Void, Never>?
    private var powerObserver: NSObjectProtocol?
    private var forwards: Set<AnyCancellable> = []

    init() {
        home = HomeStore(link: homeLink)
        vault = VaultStore(link: vaultLink, homeLink: homeLink)
        target = Target(rawValue: UserDefaults.standard.string(forKey: "ui.target") ?? "") ?? .home
        // Re-render the device frame when either connection changes (sign-in, address, status).
        let sources: [ObservableObjectPublisher] = [homeLink.objectWillChange, vaultLink.objectWillChange, vault.objectWillChange]
        for l in sources {
            l.sink { [weak self] _ in
                Task { @MainActor in self?.objectWillChange.send() }
            }.store(in: &forwards)
        }
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                self.restartPolling()
            }
        }
    }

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
    }

    private func kick() { Task { await refreshActive() } }

    func resume() {
        lock.willBecomeActive()
        restartPolling()
    }

    func pause() {
        lock.didEnterBackground()
        poller?.cancel()
        poller = nil
        home.persist()
        vault.persist()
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
        if alsoOther {
            let other = link(t == .home ? .vault : .home)
            if other.isConfigured, !other.signedIn {
                await other.applyAddress()
                if (try? await other.client.signIn(username: username, password: password)) != nil {
                    other.signedIn = true
                }
            }
        }
        await refreshActive()
    }

    func signOut(_ t: Target) async {
        let l = link(t)
        await l.client.signOut()
        l.signedIn = false
        l.phase = .idle
        if t == .home { home.clear() } else { vault.clear() }
    }

    func setAddress(_ t: Target, _ value: String) async {
        let l = link(t)
        guard value != l.address else { return }
        if l.signedIn { await signOut(t) }        // a session is tied to one server
        l.address = value
        await l.applyAddress()
    }
}
