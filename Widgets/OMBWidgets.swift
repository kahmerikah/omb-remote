import SwiftUI
import WidgetKit

/// Launcher widgets: one tap to Quick capture or to Today. They show no personal data, so they need no
/// shared App Group (which sideload re-signing often can't provide). A brief widget with your events
/// needs that App Group; see the README.
struct LauncherEntry: TimelineEntry { let date: Date }

struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry { LauncherEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) { completion(LauncherEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        completion(Timeline(entries: [LauncherEntry(date: Date())], policy: .never))
    }
}

private enum W {
    static let shell = Color(red: 0x12 / 255, green: 0x06 / 255, blue: 0x05 / 255)
    static let accent = Color(red: 0xe0 / 255, green: 0x61 / 255, blue: 0x4a / 255)
    static let text = Color(red: 0xf1 / 255, green: 0xe2 / 255, blue: 0xd1 / 255)
    static let dim = Color(red: 0xa8 / 255, green: 0x86 / 255, blue: 0x72 / 255)
    static let capture = URL(string: "ombremote://capture")!
}

struct CaptureWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: LauncherEntry

    var body: some View {
        content.containerBackground(for: .widget) { family == .systemSmall ? W.shell : Color.clear }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
            }
            .widgetURL(W.capture)
            .accessibilityLabel("Capture in NODA")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Capture", systemImage: "plus.circle").font(.headline)
                Text("Type, talk or scan").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(W.capture)
        case .accessoryInline:
            Label("Capture in NODA", systemImage: "plus.circle").widgetURL(W.capture)
        default:
            // A small widget has one tap target, so the whole tile opens Quick capture.
            VStack(alignment: .leading, spacing: 6) {
                Text("NODA").font(.system(size: 13, weight: .bold)).foregroundColor(W.accent)
                Spacer(minLength: 0)
                Image(systemName: "plus.circle.fill").font(.system(size: 34)).foregroundColor(W.accent)
                Text("Capture").font(.system(size: 17, weight: .semibold)).foregroundColor(W.text)
                Text("Type, talk or scan").font(.system(size: 12)).foregroundColor(W.dim)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(W.capture)
        }
    }
}

struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "omb.capture", provider: LauncherProvider()) { entry in
            CaptureWidgetView(entry: entry)
        }
        .configurationDisplayName("Quick capture")
        .description("Capture a task, idea or note in one tap.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct OMBWidgetBundle: WidgetBundle {
    var body: some Widget { CaptureWidget() }
}
