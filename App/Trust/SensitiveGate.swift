import LocalAuthentication
import SwiftUI

/// Screens that ask for Face ID on their own, separate from the app lock:
/// the activity log now, and money, documents, estate and the LIFE book as they arrive.
enum SensitiveArea: String, CaseIterable {
    case activity, money, documents, estate, life

    var title: String {
        switch self {
        case .activity: return "Activity log"
        case .money: return "Money"
        case .documents: return "Documents"
        case .estate: return "Estate"
        case .life: return "LIFE book"
        }
    }
}

@MainActor
final class SensitiveGate: ObservableObject {
    static let shared = SensitiveGate()

    /// How long an area stays open after Face ID. Set in Settings.
    @AppStorage("sensitive.minutes") var minutes = 2
    @Published private var unlockedAt: [SensitiveArea: Date] = [:]

    func isOpen(_ area: SensitiveArea, now: Date = Date()) -> Bool {
        guard AppLock.available else { return true }           // no passcode set: nothing to check against
        guard let at = unlockedAt[area] else { return false }
        return now.timeIntervalSince(at) < Double(minutes * 60)
    }

    func unlock(_ area: SensitiveArea) async -> Bool {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Use Passcode"
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open \(area.title)")
            if ok { unlockedAt[area] = Date() }
            return ok
        } catch {
            return false
        }
    }

    /// Everything closes when the app goes to the background.
    func lockAll() { unlockedAt = [:] }
}

private struct SensitiveModifier: ViewModifier {
    let area: SensitiveArea
    @ObservedObject private var gate = SensitiveGate.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var tried = false

    func body(content: Content) -> some View {
        Group {
            if gate.isOpen(area) {
                content
            } else {
                VStack(spacing: Space.l) {
                    Spacer()
                    Image(systemName: Icon.lock).font(.system(.largeTitle, weight: .medium)).foregroundColor(Palette.accent)
                    Text("\(area.title) is locked").font(TypeScale.title).foregroundColor(Palette.text)
                    Button("Unlock with Face ID") { Task { _ = await gate.unlock(area) } }
                        .buttonStyle(PrimaryButtonStyle()).padding(.horizontal, Space.xl)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.shell.ignoresSafeArea())
                .onAppear {
                    guard !tried, scenePhase == .active else { return }
                    tried = true
                    Task { _ = await gate.unlock(area) }
                }
            }
        }
    }
}

extension View {
    /// Asks for Face ID before showing this screen, and again after the time set in Settings.
    func sensitive(_ area: SensitiveArea) -> some View { modifier(SensitiveModifier(area: area)) }
}
