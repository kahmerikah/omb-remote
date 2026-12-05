import SwiftUI
import TrustKit

/// The hardware keys under the screen: soft keys for the current server's screens,
/// then the server rocker (Home / Vault) and the settings key.
struct KeyDeck: View {
    @EnvironmentObject private var model: AppModel
    @Binding var homeMode: HomeMode
    @Binding var vaultMode: VaultMode
    @Binding var tab: AppTab
    @Binding var showSettings: Bool

    var body: some View {
        VStack(spacing: Radius.deckPad) {
            if tab == .life {
            HStack(spacing: Space.s) {
                switch model.target {
                case .home:
                    ForEach(HomeMode.allCases) { m in
                        HardKey(icon: m.icon, label: m.title, lit: homeMode == m) { homeMode = m }
                    }
                case .vault:
                    ForEach(VaultMode.allCases) { m in
                        HardKey(icon: m.icon, label: m.title, lit: vaultMode == m,
                                count: m == .inbox ? model.vault.unread : 0) { vaultMode = m }
                    }
                }
            }
            }
            HStack(spacing: Space.s) {
                TodayKey(selected: tab == .today, count: model.actions.proposals.filter { !$0.remindOnly }.count) { tab = .today }
                ForEach(Target.allCases) { t in
                    TargetKey(target: t, link: model.link(t), selected: tab == .life && model.target == t) {
                        model.target = t; tab = .life
                    }
                }
                HardKey(icon: Icon.add, label: nil, lit: false, square: true) { model.showCapture = true }
                    .accessibilityLabel("Capture")
                HardKey(icon: Icon.settings, label: nil, lit: false, square: true) { showSettings = true }
                    .accessibilityLabel("Settings")
            }
        }
        .padding(Radius.deckPad)
        .background(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous).fill(Palette.keyDown.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous).stroke(Palette.line))
    }
}

/// A physical-feeling key: travels down on press, LED bar when its screen is showing.
struct HardKey: View {
    let icon: String
    let label: String?
    var lit = false
    var square = false
    var count = 0
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(.body, weight: .medium))
                if let label { Text(label).font(TypeScale.key) }
            }
            .foregroundColor(lit ? Palette.text : Palette.textDim)
            .frame(maxWidth: square ? 56 : .infinity, minHeight: 50)
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.system(.caption2, weight: .bold)).monospacedDigit()
                        .foregroundColor(Palette.shell)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Palette.accent))
                        .padding(5)
                        .accessibilityLabel("\(count) unread")
                }
            }
            .overlay(alignment: .bottom) {
                Capsule().fill(lit ? Palette.accent : Color.clear).frame(width: 18, height: 3).padding(.bottom, 4)
            }
        }
        .buttonStyle(KeyPressStyle())
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}

struct KeyPressStyle: ButtonStyle {
    var radius: CGFloat = Radius.key
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        return configuration.label
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(down ? Palette.keyDown : Palette.key))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Palette.line))
            .shadow(color: .black.opacity(down ? 0 : 0.45), radius: 0, x: 0, y: down ? 0 : 2)
            .offset(y: down ? 2 : 0)
            .animation(.easeOut(duration: 0.08), value: down)
    }
}

/// The Today key: lit when selected, with a count of things waiting for your approval.
struct TodayKey: View {
    let selected: Bool
    let count: Int
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: Icon.today).font(.system(.body, weight: .medium))
                .foregroundColor(selected ? Palette.shell : Palette.text)
                .frame(width: 56, height: 50)
                .background(RoundedRectangle(cornerRadius: Radius.key, style: .continuous)
                    .fill(selected ? Palette.accent : Color.clear))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)").font(.system(.caption2, weight: .bold)).monospacedDigit()
                            .foregroundColor(Palette.shell)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(selected ? Palette.text : Palette.gold))
                            .padding(4)
                    }
                }
        }
        .buttonStyle(KeyPressStyle())
        .accessibilityLabel(count > 0 ? "Today, \(count) waiting for approval" : "Today")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Server selector: name plus a status LED for that connection.
struct TargetKey: View {
    let target: Target
    @ObservedObject var link: Link
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: Space.s) {
                Circle().fill(led).frame(width: 7, height: 7)
                Image(systemName: target.icon).font(.system(.subheadline, weight: .medium))
                Text(target.title).font(TypeScale.title)
            }
            .foregroundColor(selected ? Palette.shell : Palette.text)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: Radius.key, style: .continuous)
                .fill(selected ? Palette.accent : Color.clear))
        }
        .buttonStyle(KeyPressStyle())
        .accessibilityLabel("\(target.title), \(ledLabel)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var led: Color {
        if !link.signedIn { return Palette.faint }
        switch link.phase {
        case .failed: return Palette.danger
        case .loading: return Palette.gold
        default: return Palette.ok
        }
    }

    private var ledLabel: String {
        if !link.signedIn { return "signed out" }
        if case .failed = link.phase { return "not reachable" }
        return "connected"
    }
}
