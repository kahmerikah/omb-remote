import SwiftUI
import TrustKit

/// One row of keys: Noda, your day, the two servers, and capture. Each server's own screens are on
/// the strip at the top of the glass, so there are never more than five choices down here.
struct KeyDeck: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var noda: NodaStore
    @Binding var tab: AppTab

    var body: some View {
        HStack(spacing: Space.s) {
            HardKey(icon: Icon.noda, label: "Noda", lit: tab == .noda, count: noda.approvals.count) { tab = .noda }
            HardKey(icon: Icon.today, label: "Today", lit: tab == .today,
                    count: model.actions.proposals.filter { !$0.remindOnly }.count) { tab = .today }
            ForEach(Target.allCases) { t in
                ServerKey(target: t, link: model.link(t), lit: tab == .life && model.target == t) {
                    model.target = t; tab = .life
                }
            }
            HardKey(icon: Icon.add, label: "Add") { model.showCapture = true }
                .accessibilityLabel("Quick capture")
        }
        .padding(Radius.deckPad)
        .background(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous).fill(Palette.screen))
        .overlay(RoundedRectangle(cornerRadius: Radius.screen, style: .continuous).stroke(Palette.line))
    }
}

/// A server's key. Its light says whether that connection is good.
struct ServerKey: View {
    let target: Target
    @ObservedObject var link: Link
    let lit: Bool
    let action: () -> Void

    var body: some View {
        HardKey(icon: target.icon, label: target.title, lit: lit, led: led, action: action)
            .accessibilityLabel("\(target.title), \(status)")
    }

    private var led: Color {
        if !link.signedIn { return Palette.faint }
        switch link.phase {
        case .failed: return Palette.danger
        case .loading: return Palette.gold
        default: return Palette.ok
        }
    }

    private var status: String {
        if !link.signedIn { return "signed out" }
        if case .failed = link.phase { return "not reachable" }
        return "connected"
    }
}

/// A server's screens, along the top of the glass. It scrolls sideways and fades at the edge, so a cut-off
/// name says there's more.
struct SectionStrip<M: CaseIterable & Identifiable & Equatable>: View where M.AllCases: RandomAccessCollection {
    @Binding var selection: M
    let title: KeyPath<M, String>
    let icon: KeyPath<M, String>
    var count: (M) -> Int = { _ in 0 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(M.allCases) { m in
                        Button { Haptics.tap(); selection = m } label: { chip(m) }
                            .buttonStyle(.plain).id(m.id)
                            .accessibilityAddTraits(m == selection ? .isSelected : [])
                    }
                }
                .padding(.trailing, Space.xl)
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88),
                                         .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            .onAppear { proxy.scrollTo(selection.id) }
        }
    }

    private func chip(_ m: M) -> some View {
        let on = m == selection
        let n = count(m)
        let name = m[keyPath: title]
        return HStack(spacing: 6) {
            Image(systemName: m[keyPath: icon]).font(.system(.footnote, weight: .semibold))
            Text(n > 0 ? "\(name) \(n)" : name).font(TypeScale.title).monospacedDigit()
        }
        .foregroundColor(on ? Palette.text : Palette.faint)
        .padding(.horizontal, Space.m).frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(on ? Palette.key : Color.clear))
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
