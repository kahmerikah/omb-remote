import SwiftUI
import UIKit

// $ØMB design system. Every color, size, radius and icon in the app comes from here.
// Palette matches the Vault web console (oxblood / brick / sand / gold).

// Built in OKLCH, so equal steps in lightness look equal. Depth is a lighter surface, never a shadow.
enum Palette {
    static let shell    = Color(l: 0.130, c: 0.016, h: 28)   // behind everything
    static let lcd      = Color(l: 0.105, c: 0.012, h: 28)
    static let screen   = Color(l: 0.172, c: 0.024, h: 28)   // the "glass"
    static let panel    = Color(l: 0.214, c: 0.030, h: 28)   // fields on the glass
    static let key      = Color(l: 0.256, c: 0.036, h: 28)   // keys, and a row you act on
    static let keyDown  = Color(l: 0.193, c: 0.027, h: 28)
    static let line     = Color(l: 0.720, c: 0.110, h: 36).opacity(0.18)   // see-through, so it sits on any surface
    static let accent   = Color(l: 0.680, c: 0.165, h: 33)   // one accent: action + selection
    static let gold     = Color(l: 0.800, c: 0.130, h: 82)   // pending / attention
    static let ok       = Color(l: 0.770, c: 0.095, h: 130)
    static let danger   = Color(l: 0.700, c: 0.175, h: 25)
    static let text     = Color(l: 0.925, c: 0.028, h: 70)
    static let textDim  = Color(l: 0.805, c: 0.050, h: 62)
    static let faint    = Color(l: 0.680, c: 0.045, h: 52)   // secondary text, at least 4.5:1 on a key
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
    static let deckPad: CGFloat = 8
    static let key: CGFloat = inner(screen, padding: deckPad)         // 14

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
    static let noda = "bubble.left"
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

extension Color {
    /// OKLCH to sRGB (Ottosson's published matrices). l is 0...1, h in degrees.
    init(l: Double, c: Double, h: Double) {
        let a = c * cos(h * .pi / 180), b = c * sin(h * .pi / 180)
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        func gamma(_ v: Double) -> Double {
            let u = min(max(v, 0), 1)
            return u <= 0.0031308 ? 12.92 * u : 1.055 * pow(u, 1 / 2.4) - 0.055
        }
        let red: Double = 4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z
        let green: Double = -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z
        let blue: Double = -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z
        self.init(.sRGB, red: gamma(red), green: gamma(green), blue: gamma(blue), opacity: 1)
    }
}

// MARK: - Motion

/// Quick, and it can always be interrupted. Things leave faster than they arrive, nothing bounces, and
/// whatever you use fifty times a day (switching screens, remote keys) doesn't animate at all.
enum Motion {
    static let press = Animation.easeOut(duration: 0.1)
    static let enter = Animation.easeOut(duration: 0.2)
    static let exit = Animation.easeIn(duration: 0.12)
}

extension AnyTransition {
    /// Grows out of where it came from, starting at 95%.
    static func pop(_ anchor: UnitPoint) -> AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.95, anchor: anchor).combined(with: .opacity).animation(Motion.enter),
                    removal: .opacity.animation(Motion.exit))
    }
}

/// Rows arrive one after another, 50 ms apart, the first time they show.
struct Stagger: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 6)
            .onAppear { withAnimation(Motion.enter.delay(Double(min(index, 6)) * 0.05)) { shown = true } }
    }
}

extension View {
    func stagger(_ index: Int) -> some View { modifier(Stagger(index: index)) }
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

/// First load in flight: the shape of the rows that are coming. It holds still; the LCD's scan bar shows activity.
struct SkeletonRows: View {
    var count = 4
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                VStack(alignment: .leading, spacing: Space.s) {
                    bar(i.isMultiple(of: 2) ? 170 : 130, 14)
                    bar(84, 10)
                }
                .row()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    private func bar(_ w: CGFloat, _ h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).fill(Palette.panel).frame(width: w, height: h)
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
        .animation(Motion.press, value: configuration.isPressed)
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
