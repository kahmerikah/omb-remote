import SwiftUI
import TrustKit

/// The tab bar: Glance, Noda, a raised + for quick capture, Home and Vault. The selected tab is tinted blue;
/// counts sit in small badges on the icon, and each server's icon carries a dot for its connection.
struct TabBar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var noda: NodaStore
    @ObservedObject var vault: VaultStore
    @Binding var tab: AppTab
    let capture: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.glance, count: model.actions.proposals.filter { !$0.remindOnly }.count)
            item(.noda, count: noda.approvals.count + noda.mail.count + noda.texts.count)
            Button { Haptics.tap(); capture() } label: {
                Image(systemName: Icon.add).font(.system(.title3, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 50, height: 50)
                    .background(RoundedRectangle(cornerRadius: Glass.key, style: .continuous).fill(Palette.Key.blue))
                    .overlay(RoundedRectangle(cornerRadius: Glass.key, style: .continuous).stroke(Color.white.opacity(0.3)))
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quick capture")
            item(.home, count: 0, led: led(model.homeLink))
            item(.vault, count: vault.unread, led: led(model.vaultLink))
        }
        .padding(.vertical, 6)
        .padding(.horizontal, Space.xs)
        // A floating glass dock, like the one on the Home Screen.
        .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Palette.lcd))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Color.white.opacity(0.28)))
        .padding(.horizontal, Space.m)
        .padding(.bottom, 2)
    }

    private func item(_ t: AppTab, count: Int, led: Color? = nil) -> some View {
        let on = tab == t
        return Button { Haptics.tap(); tab = t } label: {
            VStack(spacing: 3) {
                Image(systemName: t.icon).font(.system(.body, weight: on ? .semibold : .regular))
                    .frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count > 99 ? "99+" : "\(count)")
                                .font(.system(size: 10, weight: .bold)).monospacedDigit()
                                .foregroundColor(Palette.shell)
                                .contentTransition(.numericText()).animation(Motion.pop, value: count)
                                .transition(.scale(scale: 0.6).combined(with: .opacity).animation(Motion.pop))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Palette.accent))
                                .overlay(Capsule().stroke(Palette.shell, lineWidth: 1.5))
                                .offset(x: 12, y: -6)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let led, count == 0 {
                            Circle().fill(led).frame(width: 6, height: 6)
                                .overlay(Circle().stroke(Palette.shell, lineWidth: 1.5))
                                .offset(x: 6, y: 1)
                        }
                    }
                Text(t.title).font(TypeScale.key)
            }
            .foregroundColor(on ? Palette.text : Palette.text.opacity(0.62))
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(on ? Color.white.opacity(0.18) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t.title + (count > 0 ? ", \(count) waiting" : ""))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func led(_ link: Link) -> Color {
        if !link.signedIn { return Palette.faint }
        switch link.phase {
        case .failed: return Palette.danger
        case .loading: return Palette.gold
        default: return Palette.ok
        }
    }
}

/// A server's screens, along the top of the glass. It scrolls sideways and fades at the edge, so a cut-off
/// name says there's more.
struct SectionStrip<M: CaseIterable & Identifiable & Equatable>: View where M.AllCases: RandomAccessCollection {
    @Binding var selection: M
    let title: KeyPath<M, String>
    let icon: KeyPath<M, String>
    var count: (M) -> Int = { _ in 0 }
    @Namespace private var underline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(M.allCases) { m in
                        Button { Haptics.tap(); withAnimation(reduceMotion ? nil : Motion.glide) { selection = m } } label: { chip(m) }
                            .buttonStyle(PressStyle()).id(m.id)
                            .accessibilityAddTraits(m == selection ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Space.s)
                .padding(.trailing, Space.xl)
            }
            .edgeFade()
            .onAppear { proxy.scrollTo(selection.id) }
        }
    }

    /// Underlined text tabs, like the panel switcher over a glance column.
    private func chip(_ m: M) -> some View {
        let on = m == selection
        let n = count(m)
        let name = m[keyPath: title]
        return HStack(spacing: 6) {
            Image(systemName: m[keyPath: icon]).font(.system(.footnote, weight: .semibold))
            Text(name).font(TypeScale.title)
            if n > 0 {
                Text("\(n)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundColor(Palette.shell)
                    .contentTransition(.numericText()).animation(Motion.pop, value: n)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Palette.accent))
            }
        }
        .foregroundColor(on ? Palette.accent : Palette.faint)
        .padding(.horizontal, Space.m).frame(minHeight: 44)
        .overlay(alignment: .bottom) {
            // The underline slides between tabs instead of blinking from one to the next.
            if on { Capsule().fill(Palette.accent).frame(height: 2).matchedGeometryEffect(id: "underline", in: underline) }
        }
        .contentShape(Rectangle())
    }
}

/// A physical-feeling key: travels down on press, LED bar when its screen is showing.
struct HardKey: View {
    let icon: String
    let label: String?
    var lit = false
    var square = false
    var count = 0
    var led: Color? = nil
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
            .frame(maxWidth: square ? 56 : .infinity, minHeight: 54)
            .overlay(alignment: .topLeading) {
                if let led { Circle().fill(led).frame(width: 6, height: 6).padding(7) }
            }
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.system(.caption2, weight: .bold)).monospacedDigit()
                        .foregroundColor(Palette.shell)
                        .contentTransition(.numericText()).animation(Motion.pop, value: count)
                        .transition(.scale(scale: 0.6).combined(with: .opacity).animation(Motion.pop))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Palette.gold))
                        .padding(5)
                        .accessibilityLabel("\(count) waiting")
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
