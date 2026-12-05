import SwiftUI

// MARK: - Status

struct StatusScreen: View {
    @ObservedObject var store: VaultStore
    @ObservedObject private var link: Link
    @ObservedObject private var homeLink: Link
    @State private var syncFeedback: Bool?

    init(store: VaultStore) {
        self.store = store
        self._link = ObservedObject(wrappedValue: store.link)
        self._homeLink = ObservedObject(wrappedValue: store.homeLink)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                ScreenHeadline(text: headline, detail: store.metrics.uptimeSeconds.map { "Up \(Fmt.duration($0))" })

                if let e = link.error, link.updatedAt == nil {
                    EmptyState(icon: "wifi.exclamationmark", title: "Can't reach the Vault", message: e.message,
                               actionTitle: "Try again") { Task { await store.refresh() } }
                } else if link.updatedAt == nil {
                    SkeletonRows(count: 2)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)],
                              spacing: Space.s) {
                        Stat(value: store.unread, label: "Unread")
                        Stat(value: store.metrics.sessionsTotal, label: "Active sessions")
                        Stat(value: store.metrics.moduleCount, label: "Modules on")
                        Stat(value: store.metrics.usersTotal, label: "Accounts")
                    }
                }

                syncCard
            }
        }
        .refreshable { await store.refresh() }
    }

    private var headline: String {
        switch link.phase {
        case .failed: return "Vault unreachable"
        default: return store.unread > 0 ? "\(store.unread) new in your inbox" : "Vault is quiet"
        }
    }

    @ViewBuilder private var syncCard: some View {
        if homeLink.signedIn, let s = store.sync, s.configured {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Home ⇄ Vault sync").font(TypeScale.title).foregroundColor(Palette.text)
                        Text(syncDetail(s)).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                    }
                    Spacer()
                    if let ok = syncFeedback {
                        Image(systemName: ok ? Icon.check : "xmark")
                            .foregroundColor(ok ? Palette.ok : Palette.danger)
                            .accessibilityLabel(ok ? "Sync finished" : "Sync failed")
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Button {
                    Haptics.tap()
                    Task {
                        let ok = await store.runSync()
                        if ok { Haptics.success() } else { Haptics.failure() }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { syncFeedback = ok }
                        AccessibilityNotification.Announcement(ok ? "Sync finished" : "Sync failed").post()
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        withAnimation { syncFeedback = nil }
                    }
                } label: {
                    Label(store.syncing ? "Syncing" : "Sync now", systemImage: Icon.sync)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(store.syncing || !s.enabled)
            }
            .row()
        }
    }

    private func syncDetail(_ s: SyncStatus) -> String {
        if !s.enabled { return "Turned off on the hub" }
        var parts = ["Last run " + Fmt.ago(Fmt.date(s.last?.at))]
        if let p = s.pendingChanges, p > 0 { parts.append("\(p) waiting") }
        return parts.joined(separator: " · ")
    }
}

struct Stat: View {
    let value: Int?
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.map(String.init) ?? "–").font(TypeScale.stat).foregroundColor(Palette.text)
                .contentTransition(.numericText())
                .animation(.easeOut, value: value)
            Text(label).font(TypeScale.caption).foregroundColor(Palette.faint)
        }
        .row()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Inbox

struct InboxScreen: View {
    @ObservedObject var store: VaultStore
    @ObservedObject private var link: Link
    @State private var expanded: String?

    init(store: VaultStore) {
        self.store = store
        self._link = ObservedObject(wrappedValue: store.link)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                ScreenHeadline(text: store.unread == 0 ? "All caught up" : "\(store.unread) unread",
                               detail: store.notices.isEmpty ? nil : "\(store.notices.count) recent")
                if store.notices.isEmpty && link.updatedAt == nil {
                    SkeletonRows()
                } else if store.notices.isEmpty {
                    EmptyState(icon: Icon.inbox, title: "No notifications",
                               message: "Alerts from the Vault and your iPhone Shortcuts land here.")
                }
                ForEach(store.notices) { n in
                    Button {
                        Haptics.tap()
                        withAnimation(.easeOut(duration: 0.2)) { expanded = expanded == n.id ? nil : n.id }
                        Task { await store.markRead(n) }
                    } label: {
                        HStack(alignment: .top, spacing: Space.m) {
                            Circle().fill(n.isRead ? Color.clear : Palette.accent).frame(width: 8, height: 8).padding(.top, 6)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(n.title).font(TypeScale.title)
                                        .foregroundColor(n.isRead ? Palette.textDim : Palette.text)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: Space.s)
                                    Text(Fmt.ago(Fmt.date(n.createdAt))).font(TypeScale.caption)
                                        .foregroundColor(Palette.faint).monospacedDigit()
                                }
                                if let body = n.body, !body.isEmpty {
                                    Text(body).font(TypeScale.body).foregroundColor(Palette.textDim)
                                        .lineLimit(expanded == n.id ? nil : 2)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                        }
                        .row()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(n.isRead ? "" : "Unread. ")\(n.title)")
                }
            }
        }
        .refreshable { await store.refresh() }
    }
}

// MARK: - Activity

struct ActivityScreen: View {
    @ObservedObject var store: VaultStore
    @ObservedObject private var link: Link

    init(store: VaultStore) {
        self.store = store
        self._link = ObservedObject(wrappedValue: store.link)
    }

    private var warnings: Int { store.activity.filter { $0.level == "warning" || $0.level == "error" }.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                ScreenHeadline(text: warnings == 0 ? "No warnings" : "\(warnings) warning\(warnings == 1 ? "" : "s") recently",
                               detail: "Last \(store.activity.count) events")
                if store.activity.isEmpty && link.updatedAt == nil { SkeletonRows() }
                ForEach(store.activity) { a in
                    HStack(alignment: .top, spacing: Space.m) {
                        Circle().fill(color(a.level)).frame(width: 7, height: 7).padding(.top, 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.message).font(TypeScale.body).foregroundColor(Palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(Fmt.ago(Fmt.date(a.createdAt))).font(TypeScale.caption)
                                .foregroundColor(Palette.faint).monospacedDigit()
                        }
                    }
                    .row()
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .refreshable { await store.refresh() }
    }

    private func color(_ level: String) -> Color {
        switch level {
        case "error": return Palette.danger
        case "warning": return Palette.gold
        default: return Palette.faint
        }
    }
}
