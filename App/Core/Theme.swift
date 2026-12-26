import SwiftUI
import UIKit

// NODA design system. Every color, size, radius and icon in the app comes from here.
// Glass look (Dec 2026): a bright blue backdrop, and the app's content stacked on translucent deep-blue glass
// panels with rounded tiles inside, white type, big numerals, orange for "now", and colourful squircle keys.
// The Glance layout before it came from a cleanroom study of dayGLANCE (docs/cleanroom-dayglance-spec.md).

// Built in OKLCH. Surfaces are see-through on purpose so the backdrop shows through every card.
enum Palette {
    /// Ink: the deep navy behind sheets, and the text colour on light fills (badges, primary buttons).
    static let shell    = Color(l: 0.255, c: 0.090, h: 262)
    /// The header and tab dock: a thin wash over the backdrop.
    static let lcd      = Color(l: 0.300, c: 0.120, h: 262).opacity(0.55)
    /// Glass stacks: deep blue, about half see-through.
    static let screen   = Color(l: 0.330, c: 0.140, h: 264).opacity(0.58)
    /// Tiles and fields inside a stack.
    static let panel    = Color(l: 0.300, c: 0.130, h: 264).opacity(0.55)
    /// Keys, and a row you act on.
    static let key      = Color.white.opacity(0.14)
    static let keyDown  = Color.white.opacity(0.07)
    static let line     = Color.white.opacity(0.20)
    static let accent   = Color(l: 0.880, c: 0.090, h: 225)   // selection and the primary action: icy blue-white
    static let now      = Color(l: 0.770, c: 0.170, h: 55)    // the brand, and whatever is happening now
    static let gold     = Color(l: 0.880, c: 0.150, h: 95)    // pending / attention / overdue (never red)
    static let ok       = Color(l: 0.800, c: 0.190, h: 145)
    static let danger   = Color(l: 0.680, c: 0.200, h: 25)
    static let text     = Color.white
    static let textDim  = Color.white.opacity(0.86)
    static let faint    = Color.white.opacity(0.70)

    /// The backdrop: sky blue at the top, deep blue at the bottom, with a soft green leaf of light across it.
    static let skyTop    = Color(l: 0.700, c: 0.150, h: 245)
    static let skyBottom = Color(l: 0.420, c: 0.190, h: 265)
    static let leaf      = Color(l: 0.720, c: 0.170, h: 145)

    /// One colour per kind of block, so a glance at the left bar says where something came from.
    enum Block {
        static let calendar = Color(l: 0.780, c: 0.130, h: 230)   // sky: your iPhone calendar
        static let home     = Color(l: 0.760, c: 0.150, h: 305)   // violet: hub events
        static let booking  = Color(l: 0.840, c: 0.150, h: 80)    // amber: photo sessions
        static let task     = Color(l: 0.820, c: 0.150, h: 170)   // mint: your captures
        static let approval = Color(l: 0.770, c: 0.170, h: 50)    // orange: waiting for your OK
    }

    /// Squircle key colours, like app icons.
    enum Key {
        static let blue   = Color(l: 0.640, c: 0.190, h: 255)
        static let red    = Color(l: 0.640, c: 0.220, h: 25)
        static let orange = Color(l: 0.740, c: 0.180, h: 55)
        static let green  = Color(l: 0.720, c: 0.200, h: 145)
        static let purple = Color(l: 0.600, c: 0.200, h: 300)
        static let grey   = Color(l: 0.700, c: 0.020, h: 260)
    }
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
    static let glance = "eye"
    static let planner = "book.closed"
    static let money = "chart.line.uptrend.xyaxis"
    static let dial = "clock"
    static let crew = "person.3"
    static let reply = "arrowshape.turn.up.left"
    static let ahead = "binoculars"
    static let bookings = "camera"
    static let fitness = "fork.knife"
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
    /// One confident ease-out, cubic-bezier(0.23, 1, 0.32, 1), for everything that arrives or moves.
    static func out(_ duration: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: duration) }
    static let press = Animation.easeOut(duration: 0.1)
    static let release = out(0.18)
    static let enter = out(0.24)
    static let exit = Animation.easeIn(duration: 0.12)
    /// Counts and badges: a small overshoot, then still.
    static let pop = Animation.spring(response: 0.3, dampingFraction: 0.6)
    /// A selection indicator gliding to its new place.
    static let glide = Animation.spring(response: 0.32, dampingFraction: 0.82)
}

// MARK: - Polish pieces

/// On/off switch whose knob stretches the way it travels, then settles round. Reduced motion: it just moves.
struct SquashToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: Space.s)
            SquashSwitch(isOn: configuration.$isOn)
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct SquashSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stretch: CGFloat = 1

    var body: some View {
        Capsule()
            .fill(isOn ? Palette.accent : Palette.panel)
            .overlay(Capsule().stroke(Palette.line))
            .frame(width: 51, height: 31)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(Color.white)
                    .frame(width: 27 * stretch, height: 27)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 1)       // tight contact shadow
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)       // soft diffuse one
                    .padding(2)
            }
            .opacity(enabled ? 1 : 0.45)
            .animation(reduceMotion ? nil : Motion.glide, value: isOn)
            .contentShape(Capsule())
            .onTapGesture {
                guard enabled else { return }
                Haptics.tap()
                if !reduceMotion {
                    withAnimation(Motion.out(0.12)) { stretch = 1.3 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { withAnimation(Motion.release) { stretch = 1 } }
                }
                isOn.toggle()
            }
    }
}

/// A sideways-scrolling row fades out at whichever edge still has more to show (iOS 18 can tell; on 17 the
/// trailing edge fades whenever the content is wider than the row).
struct EdgeFade: ViewModifier {
    @State private var lead = false
    @State private var trail = true
    func body(content: Content) -> some View {
        let masked = content.mask(
            LinearGradient(stops: [
                .init(color: lead ? .clear : .black, location: 0), .init(color: .black, location: lead ? 0.1 : 0),
                .init(color: .black, location: trail ? 0.88 : 1), .init(color: trail ? .clear : .black, location: 1),
            ], startPoint: .leading, endPoint: .trailing))
        if #available(iOS 18.0, *) {
            masked.onScrollGeometryChange(for: [Bool].self) { g in
                [g.contentOffset.x > 2, g.contentOffset.x + g.containerSize.width < g.contentSize.width - 2]
            } action: { _, v in
                withAnimation(Motion.out(0.16)) { lead = v[0]; trail = v[1] }
            }
        } else {
            masked
        }
    }
}

/// Tactile press for plain buttons (chips, rows): sinks to 97% while held, springs back on release.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(configuration.isPressed ? Motion.press : Motion.release, value: configuration.isPressed)
    }
}

extension View {
    func edgeFade() -> some View { modifier(EdgeFade()) }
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
                .contentTransition(.numericText())
                .animation(Motion.pop, value: text)
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// First load in flight: the shape of the rows that are coming, with a slow shimmer (none under reduced motion).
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
        .overlay { if !reduceMotion { Shimmer() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func bar(_ w: CGFloat, _ h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Radius.chip, style: .continuous).fill(Palette.panel).frame(width: w, height: h)
    }
}

/// A soft light sweeping across the skeleton bars, so a loading screen reads as working, not frozen.
struct Shimmer: View {
    @State private var x: CGFloat = -1
    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, Palette.text.opacity(0.07), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.5)
                .offset(x: x * g.size.width)
                .onAppear { withAnimation(Motion.out(1.2).repeatForever(autoreverses: false)) { x = 1.5 } }
        }
        .allowsHitTesting(false)
        .clipped()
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
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .animation(configuration.isPressed ? Motion.press : Motion.release, value: configuration.isPressed)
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
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(configuration.isPressed ? Motion.press : Motion.release, value: configuration.isPressed)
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


// MARK: - Glance pieces

/// The wordmark: a light serif "no" and a bold orange "DA". System serif (New York), so no font files ship.
struct Wordmark: View {
    var size: CGFloat = 26
    var body: some View {
        (Text("no").font(.system(size: size, weight: .regular, design: .serif)).foregroundColor(Palette.text)
         + Text("DA").font(.system(size: size, weight: .bold, design: .serif)).foregroundColor(Palette.now))
            .accessibilityLabel("NODA")
    }
}

/// A progress ring with an icon in the middle and "done/total" under it. A full ring gets a check badge.
struct StatusRing: View {
    let icon: String
    let label: String
    let value: Int
    let total: Int
    var tint: Color = Palette.accent
    /// When true the ring fills as the count goes *down* (e.g. approvals still waiting).
    var countsDown = false
    var action: (() -> Void)? = nil

    /// A count-down ring with no total (a queue) closes as the queue empties: 1 left is half, 3 left a quarter.
    private var fraction: Double {
        if countsDown && total == 0 { return 1 / Double(value + 1) }
        guard total > 0 else { return 0 }
        let f = Double(value) / Double(total)
        return min(max(countsDown ? 1 - f : f, 0), 1)
    }
    private var complete: Bool { countsDown ? value == 0 : (total > 0 && value >= total) }

    var body: some View {
        Button { Haptics.tap(); action?() } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle().stroke(Palette.key, lineWidth: 4)
                    Circle().trim(from: 0, to: fraction)
                        .stroke(complete ? Palette.ok : tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: icon).font(.system(.callout, weight: .semibold))
                        .foregroundColor(complete ? Palette.ok : tint)
                }
                .frame(width: 46, height: 46)
                .overlay(alignment: .bottomTrailing) {
                    if complete {
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy))
                            .foregroundColor(Palette.shell)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Palette.ok))
                            .overlay(Circle().stroke(Palette.shell, lineWidth: 2))
                            .offset(x: 3, y: 3)
                    }
                }
                Text(total > 0 ? "\(value)/\(total)" : "\(value)")
                    .font(TypeScale.caption).monospacedDigit().foregroundColor(Palette.textDim)
                Text(label).font(.system(.caption2, weight: .medium)).foregroundColor(Palette.faint)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(minWidth: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)\(total > 0 ? " of \(total)" : "")")
    }
}

/// An agenda block in a list: a coloured bar on the left edge, then whatever the row holds.
struct BlockRow: ViewModifier {
    let color: Color
    var lit = false
    func body(content: Content) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 4)
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Space.s + 2)
        .padding(.horizontal, lit ? Space.s : 0)
        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
            .fill(lit ? Palette.screen : Color.clear))
        .contentShape(Rectangle())
    }
}

extension View {
    func block(_ color: Color, lit: Bool = false) -> some View { modifier(BlockRow(color: color, lit: lit)) }
}

/// "Title #tag": the tag sits after the title in bold italic, a step dimmer.
func titleWithTag(_ title: String, tag: String?) -> Text {
    var t = Text(title).font(TypeScale.title).foregroundColor(Palette.text)
    if let tag { t = t + Text("  #" + tag).font(.system(.footnote, weight: .bold).italic()).foregroundColor(Palette.faint) }
    return t
}

/// A tinted group with a small icon header: what dayGLANCE calls a frame, used here for "Waiting for you",
/// "Overdue" and "Heads-up". Rows inside stay plain, so boxes never nest more than once.
struct TintGroup<Content: View>: View {
    let icon: String
    let title: String
    var detail: String? = nil
    var tint: Color = Palette.accent
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(.caption, weight: .semibold))
                Text(title).font(.system(.footnote, weight: .semibold))
                if let detail { Text(detail).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit() }
                Spacer(minLength: 0)
            }
            .foregroundColor(tint)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.row + 2, style: .continuous).fill(tint.opacity(0.07)))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: Radius.row + 2, bottomLeadingRadius: Radius.row + 2, style: .continuous)
                .fill(tint.opacity(0.55)).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.row + 2, style: .continuous))
    }
}

/// Small rounded label: "9:30  Standup" in the routines style, or a count you can tap.
struct Pill: View {
    let text: String
    var icon: String? = nil
    var tint: Color = Palette.Block.task
    var action: (() -> Void)? = nil
    var body: some View {
        Button { action?() } label: {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(.caption2, weight: .semibold)) }
                Text(text).font(TypeScale.caption).monospacedDigit().lineLimit(1)
            }
            .foregroundColor(Palette.text)
            .padding(.horizontal, Space.m).frame(minHeight: 32)
            .background(Capsule().fill(tint.opacity(0.28)))
            .overlay(Capsule().stroke(tint.opacity(0.45)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

extension Fmt {
    /// "in 40 min", "in 2h 5m", "In progress · 25m left", "ended".
    static func relative(start: Date, end: Date?, now: Date = Date()) -> String {
        if start > now {
            let m = Int(start.timeIntervalSince(now) / 60) + 1
            return m < 60 ? "in \(m) min" : "in " + duration(m * 60)
        }
        if let end, end > now {
            return "In progress · " + duration(Int(end.timeIntervalSince(now)) + 59) + " left"
        }
        return "ended"
    }

    static func range(_ start: Date, _ end: Date?) -> String {
        let s = start.formatted(date: .omitted, time: .shortened)
        guard let end, end > start else { return s }
        return s + " – " + end.formatted(date: .omitted, time: .shortened)
    }
}


// MARK: - Glass

/// The page behind everything: a blue gradient with a soft diagonal leaf of green light.
struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.skyTop, Palette.skyBottom], startPoint: .top, endPoint: .bottom)
            GeometryReader { geo in
                Ellipse()
                    .fill(Palette.leaf.opacity(0.55))
                    .frame(width: geo.size.width * 0.75, height: geo.size.height * 1.1)
                    .rotationEffect(.degrees(28))
                    .offset(x: geo.size.width * 0.05, y: -geo.size.height * 0.05)
                    .blur(radius: 60)
                Ellipse()
                    .fill(Palette.leaf.opacity(0.35))
                    .frame(width: geo.size.width * 0.9, height: geo.size.height * 0.35)
                    .rotationEffect(.degrees(-18))
                    .offset(x: geo.size.width * 0.25, y: geo.size.height * 0.72)
                    .blur(radius: 50)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A glass stack: the big rounded translucent panel that holds tiles.
struct GlassStack<Content: View>: View {
    var padding: CGFloat = Space.s + 2
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Glass.stack, style: .continuous).fill(Palette.screen))
            .overlay(RoundedRectangle(cornerRadius: Glass.stack, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.08)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// A tile inside a stack. Its corner follows the stack's (inner = outer − padding).
struct GlassTile<Content: View>: View {
    var padding: CGFloat = Space.m
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Glass.tile, style: .continuous).fill(Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: Glass.tile, style: .continuous).stroke(Color.white.opacity(0.08)))
    }
}

enum Glass {
    static let stack: CGFloat = 32
    static let tile: CGFloat = Radius.inner(stack, padding: Space.s + 2)    // 22
    static let key: CGFloat = 15
}

/// A colourful squircle key, like an app icon in a row.
struct SquircleKey: View {
    let icon: String
    let label: String
    let color: Color
    var count = 0
    let action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: icon).font(.system(size: 24, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(RoundedRectangle(cornerRadius: Glass.key, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.95), color], startPoint: .top, endPoint: .bottom)))
                .overlay(RoundedRectangle(cornerRadius: Glass.key, style: .continuous).stroke(Color.white.opacity(0.25)))
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : "\(count)").font(.system(size: 11, weight: .bold)).monospacedDigit()
                            .foregroundColor(.white).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Palette.Key.red)).offset(x: 6, y: -6)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label + (count > 0 ? ", \(count)" : ""))
    }
}

/// A small rounded label on a tile header: "Tailnet 100.64.0.3".
struct Chip: View {
    let text: String
    var color: Color = Palette.Key.blue
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
            .foregroundColor(.white.opacity(0.92))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.75)))
    }
}

/// Segmented bar gauge, like a memory meter: n of 5 segments lit.
struct SegmentGauge: View {
    let fraction: Double
    var color: Color = Palette.Key.red
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(Double(i) < (fraction * 5).rounded() ? color : Color.white.opacity(0.18))
                    .frame(width: 7, height: 22)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A capsule meter with a cap, like a battery.
struct CellGauge: View {
    let fraction: Double
    var color: Color = Palette.ok
    var body: some View {
        HStack(spacing: 2) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.85), lineWidth: 1.5)
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color)
                    .padding(3)
                    .frame(width: max(10, 52 * min(max(fraction, 0), 1)))
            }
            .frame(width: 52, height: 24)
            RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.85)).frame(width: 3, height: 9)
        }
        .accessibilityHidden(true)
    }
}

/// A wide progress bar inside a tile, like a storage meter.
struct WideBar: View {
    let fraction: Double
    var color: Color = Palette.Block.calendar
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.14))
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color)
                    .frame(width: max(fraction > 0 ? 14 : 0, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 30)
        .accessibilityHidden(true)
    }
}

/// Three concentric rings, like an activity readout.
struct TripleRing: View {
    let values: [(Double, Color)]
    var body: some View {
        ZStack {
            ForEach(Array(values.prefix(3).enumerated()), id: \.offset) { i, v in
                let inset = CGFloat(i) * 7
                Circle().stroke(v.1.opacity(0.25), lineWidth: 5).padding(inset)
                Circle().trim(from: 0, to: min(max(v.0, 0.001), 1))
                    .stroke(v.1, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(inset)
            }
        }
        .frame(width: 48, height: 48)
        .accessibilityHidden(true)
    }
}

/// A tiny analog clock face.
struct MiniClock: View {
    let date: Date
    var body: some View {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let m = Double(c.minute ?? 0), h = Double((c.hour ?? 0) % 12) + m / 60
        ZStack {
            Circle().fill(Color.white)
            Capsule().fill(Color.black).frame(width: 2, height: 9).offset(y: -4.5).rotationEffect(.degrees(h * 30))
            Capsule().fill(Color.black).frame(width: 1.5, height: 13).offset(y: -6.5).rotationEffect(.degrees(m * 6))
            Circle().fill(Palette.Key.orange).frame(width: 3, height: 3)
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }
}

/// A tiny calendar page: month on a red band, the day below.
struct MiniDate: View {
    let date: Date
    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated))).font(.system(size: 8, weight: .bold))
                .foregroundColor(.white).frame(maxWidth: .infinity).frame(height: 12).background(Palette.Key.red)
            Text(date.formatted(.dateTime.day())).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                .foregroundColor(.black).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 38, height: 38)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Noda's face for the corner of a stack: a warm disc with the crew's spark.
struct NodaAvatar: View {
    var size: CGFloat = 56
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Palette.now, Palette.Key.purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().stroke(Color.white.opacity(0.6), lineWidth: 2)
            Image(systemName: "sparkles").font(.system(size: size * 0.42, weight: .semibold)).foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
