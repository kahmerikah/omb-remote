import SwiftUI
import UIKit

// $ØMB design system. Every color, size, radius and icon in the app comes from here.
// Palette matches the Vault web console (oxblood / brick / sand / gold).

enum Palette {
    static let shell    = Color(hex: 0x120605)   // device body
    static let screen   = Color(hex: 0x1d0807)   // the "glass"
    static let panel    = Color(hex: 0x2a0b09)   // rows and cards on the glass
    static let key      = Color(hex: 0x33100c)   // hardware keys
    static let keyDown  = Color(hex: 0x240a08)
    static let lcd      = Color(hex: 0x0b0302)
    static let line     = Color(hex: 0xe3866b).opacity(0.18)
    static let accent   = Color(hex: 0xe0614a)   // one accent: action + selection
    static let gold     = Color(hex: 0xe2b04a)   // pending / attention
    static let ok       = Color(hex: 0x9cbf7f)
    static let danger   = Color(hex: 0xf06a56)
    static let text     = Color(hex: 0xf1e2d1)
    static let textDim  = Color(hex: 0xd2b296)
    static let faint    = Color(hex: 0xa88672)   // secondary text, still >= 4.5:1
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat  = 8
    static let m: CGFloat  = 12
    static let l: CGFloat  = 16
    static let xl: CGFloat = 24
}

/// Nested corners follow inner = outer - padding so curves stay concentric.
enum Radius {
    static let device: CGFloat = 34
    static let screen: CGFloat = 22                                   // screen + key deck
    static let screenPad: CGFloat = Space.m
    static let row: CGFloat = inner(screen, padding: screenPad)       // 10
    static let rowPad: CGFloat = Space.s
    static let chip: CGFloat = inner(row, padding: rowPad - 2)        // 4
    static let deckPad: CGFloat = 10
    static let key: CGFloat = inner(screen, padding: deckPad)         // 12

    static func inner(_ outer: CGFloat, padding: CGFloat) -> CGFloat { max(outer - padding, 2) }
}

enum TypeScale {
    // Text styles keep the same default sizes and grow with the iPhone's text size setting.
    static let headline = Font.system(.title3, weight: .semibold)      // 20
    static let title    = Font.system(.callout, weight: .semibold)     // 16
    static let body     = Font.system(.subheadline)                    // 15
    static let caption  = Font.system(.caption, weight: .medium)       // 12
    static let key      = Font.system(.caption2, weight: .semibold)    // 11
    /// Monospace only for the LCD readout.
    static func lcd(_ size: CGFloat = 12, _ weight: Font.Weight = .medium) -> Font {
        let style: Font.TextStyle = size <= 11 ? .caption2 : size <= 12 ? .caption : .footnote
        return .system(style, design: .monospaced, weight: weight)
    }
    /// Big numbers: tabular so they don't jitter while updating.
    static let stat = Font.system(.title, weight: .semibold).monospacedDigit()
}

/// One place for every SF Symbol so weights and metaphors stay consistent.
enum Icon {
    static let home = "house"
    static let vault = "lock.shield"
    static let devices = "lightbulb.2"
    static let remote = "av.remote"
    static let list = "checklist"
    static let agenda = "calendar"
    static let status = "gauge.with.dots.needle.33percent"
    static let inbox = "tray"
    static let activity = "waveform.path.ecg"
    static let settings = "gearshape"
    static let pair = "qrcode.viewfinder"
    static let tailnet = "network"
    static let today = "sun.max"
    static let bookings = "camera"
    static let approve = "hand.raised"
    static let checklist = "checklist.unchecked"
    static let checkCircle = "checkmark.circle"
    static let warning = "exclamationmark.triangle"
    static let log = "list.bullet.rectangle"
    static let bell = "bell.badge"
    static let export = "square.and.arrow.up"
    static let focus = "moon"
    static let power = "power"
    static let up = "chevron.up"
    static let down = "chevron.down"
    static let left = "chevron.left"
    static let right = "chevron.right"
    static let ok = "circle.fill"
    static let back = "arrow.uturn.backward"
    static let menuHome = "house"
    static let volUp = "speaker.plus"
    static let volDown = "speaker.minus"
    static let mute = "speaker.slash"
    static let play = "playpause"
    static let scan = "dot.radiowaves.left.and.right"
    static let sync = "arrow.triangle.2.circlepath"
    static let add = "plus"
    static let check = "checkmark"
    static let lock = "lock"
    static let tv = "tv"
    static let light = "lightbulb"
    static let other = "wifi"
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: 1)
    }
}

// MARK: - Shared pieces

/// A plain row on the glass, separated by a hairline. Only a highlighted row (something you act on as
/// one unit) gets a panel of its own, so boxes never nest inside boxes.
struct Row: ViewModifier {
    var highlighted = false
    func body(content: Content) -> some View {
        if highlighted {
            content
                .padding(Radius.rowPad + 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.key))
                .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                    .stroke(Palette.accent.opacity(0.5), lineWidth: 1))
        } else {
            content
                .padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
        }
    }
}

/// A titled group on a screen. Sentence case: capitals are for the LCD only.
struct ScreenSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(TypeScale.title).foregroundColor(Palette.textDim)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

extension View {
    func row(highlighted: Bool = false) -> some View { modifier(Row(highlighted: highlighted)) }
}

/// Small headline used at the top of each screen. Always says something specific
/// ("3 of 9 online"), never just the screen name.
struct ScreenHeadline: View {
    let text: String
    var detail: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(TypeScale.headline).foregroundColor(Palette.text)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// First load in flight. The LCD's scan bar already shows activity, so this is just a line of text.
struct SkeletonRows: View {
    var count = 4
    var body: some View {
        Text("Loading…").font(TypeScale.body).foregroundColor(Palette.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Space.m)
    }
}

/// Empty / error state with one clear next step.
struct EmptyState: View {
    let icon: String
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: icon).font(.system(.title, weight: .medium)).foregroundColor(Palette.faint)
            Text(title).font(TypeScale.title).foregroundColor(Palette.text).multilineTextAlignment(.center)
            if let message {
                Text(message).font(TypeScale.body).foregroundColor(Palette.textDim)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(PrimaryButtonStyle()).padding(.top, Space.xs)
            }
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity)
    }
}

/// The one emphasized call-to-action style.
struct PrimaryButtonStyle: ButtonStyle {
    var busy = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s) {
            if busy { ProgressView().tint(Palette.shell).scaleEffect(0.8) }
            configuration.label
        }
        .font(TypeScale.title)
        .foregroundColor(Palette.shell)
        .padding(.horizontal, Space.l)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
            .fill(enabled ? Palette.accent : Palette.accent.opacity(0.35)))
        .scaleEffect(configuration.isPressed ? 0.98 : 1)
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Quiet secondary action.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TypeScale.title)
            .foregroundColor(Palette.text)
            .padding(.horizontal, Space.l)
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                .fill(configuration.isPressed ? Palette.keyDown : Palette.key))
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// Short horizontal shake for a failed action.
struct Shake: GeometryEffect {
    var travel: CGFloat = 6
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * 4), y: 0))
    }
}

enum Fmt {
    static func ago(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "never" }
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 10 { return "just now" }
        if s < 60 { return "\(s)s ago" }
        if s < 3600 { return "\(s / 60)m ago" }
        if s < 86400 { return "\(s / 3600)h ago" }
        return "\(s / 86400)d ago"
    }

    static func duration(_ seconds: Int) -> String {
        let d = seconds / 86400, h = (seconds % 86400) / 3600, m = (seconds % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    /// Backend timestamps come as "2026-12-01T18:00:00Z", with or without fractions, sometimes without a zone.
    static func date(_ s: String?) -> Date? {
        guard var s, !s.isEmpty else { return nil }
        if !(s.hasSuffix("Z") || s.contains("+") || s.dropFirst(10).contains("-")) { s += "Z" }
        return isoFrac.date(from: s) ?? iso.date(from: s)
    }
}
