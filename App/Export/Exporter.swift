import Foundation
import SwiftUI
import TrustKit

/// Your data, out: one JSON file with everything, CSVs for lists and the activity log, ICS for the agenda.
/// Files are written to a temporary folder (encrypted while locked) and handed to the share sheet.
@MainActor
enum Exporter {
    struct Bundle: Encodable {
        let exportedAt: Date
        let app = "$ØMB Remote"
        let activity: TrustState
        let notificationSettings: NotifySettings
        let pendingDigestItems: [NotifyItem]
        let automations: [AutomationRun]
        let home: HomeSnapshot
        let vault: VaultSnapshot
    }

    static func make(_ model: AppModel) throws -> [URL] {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("omb-export", isDirectory: true)
        try? fm.removeItem(at: root)                                  // only the latest export is kept
        let stamp = Date().formatted(.iso8601.year().month().day())
        let dir = root.appendingPathComponent("omb-export-\(stamp)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        func write(_ name: String, _ data: Data) throws -> URL {
            let u = dir.appendingPathComponent(name)
            try data.write(to: u, options: [.atomic, .completeFileProtection])
            return u
        }

        let home = HomeSnapshot(devices: model.home.devices, shopping: model.home.shopping,
                                events: model.home.events, updatedAt: model.homeLink.updatedAt)
        let vault = VaultSnapshot(metrics: model.vault.metrics, activity: model.vault.activity,
                                  notices: model.vault.notices, unread: model.vault.unread,
                                  sync: model.vault.sync, updatedAt: model.vaultLink.updatedAt)
        let n = Notifier.shared
        let bundle = Bundle(exportedAt: Date(), activity: model.actions.state, notificationSettings: n.settings,
                            pendingDigestItems: n.queue.map(\.item), automations: n.runs, home: home, vault: vault)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601

        var urls: [URL] = []
        urls.append(try write("everything.json", try enc.encode(bundle)))
        urls.append(try write("activity-log.csv", Data(CSVWriter.write(
            header: AuditEntry.csvHeader, rows: model.actions.entries.map(\.csvRow)).utf8)))
        urls.append(try write("shopping-list.csv", Data(CSVWriter.write(
            header: ["item", "quantity", "done"],
            rows: home.shopping.map { [$0.name, $0.qty ?? "", $0.done ? "yes" : "no"] }).utf8)))
        urls.append(try write("vault-notifications.csv", Data(CSVWriter.write(
            header: ["time", "title", "body", "read"],
            rows: vault.notices.map { [$0.createdAt, $0.title, $0.body ?? "", $0.isRead ? "yes" : "no"] }).utf8)))
        let events = home.events.compactMap { e in
            e.date.map { ICSWriter.Event(uid: e.id, title: e.title, start: $0, location: e.location) }
        }
        urls.append(try write("agenda.ics", Data(ICSWriter.write(events, name: "$ØMB Home agenda").utf8)))
        return urls
    }

    /// Removes exported files once they've been shared.
    static func cleanUp() {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("omb-export"))
    }
}

/// Settings → Export your data.
struct ExportView: View {
    @EnvironmentObject private var model: AppModel
    @State private var files: [URL] = []
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                Button("Prepare export") {
                    do { files = try Exporter.make(model); failed = false } catch { failed = true }
                }
                if failed { Text("Couldn't write the export. Check free space and try again.").foregroundColor(Palette.danger) }
                if !files.isEmpty {
                    ShareLink(items: files) { Label("Share \(files.count) files", systemImage: "square.and.arrow.up") }
                    ForEach(files, id: \.self) { Text($0.lastPathComponent).font(TypeScale.caption).foregroundColor(Palette.faint) }
                }
            } footer: {
                Text("everything.json has all of it: the activity log, proposals, action modes, notification settings, automation status, and the cached Home and Vault data. CSVs open in any spreadsheet; agenda.ics opens in any calendar. Your servers keep their own data; export from them separately.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.shell)
        .navigationTitle("Export your data")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { Exporter.cleanUp(); files = [] }
    }
}
