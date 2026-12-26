import SwiftUI
import TrustKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lock: AppLock
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AuditLogView(actions: model.actions).sensitive(.activity)
                    } label: {
                        LabeledContent { Text("\(model.actions.entries.count)").monospacedDigit() } label: {
                            Label("Activity log", systemImage: Icon.log)
                        }
                    }
                    NavigationLink { ActionModesView(actions: model.actions) } label: {
                        Label("Action modes", systemImage: Icon.approve)
                    }
                    NavigationLink { NotificationSettingsView() } label: {
                        Label("Notifications & focus", systemImage: Icon.bell)
                    }
                    NavigationLink { ExportView().sensitive(.activity) } label: {
                        Label("Export your data", systemImage: Icon.export)
                    }
                } header: { Text("Assistant") } footer: {
                    Text("Everything NODA does or proposes is logged here, with why and what it used. Sending, paying, cancelling and deleting always ask you first.")
                }

                TailnetSection()

                ForEach(Target.allCases) { t in
                    ServerSection(link: model.link(t))
                }

                Section {
                    Toggle("Require Face ID", isOn: Binding(get: { lock.enabled }, set: { lock.setEnabled($0) }))
                        .disabled(!AppLock.available)
                    if lock.enabled {
                        Picker("Lock after", selection: Binding(get: { lock.graceSeconds }, set: { lock.graceSeconds = $0; lock.objectWillChange.send() })) {
                            Text("Immediately").tag(0)
                            Text("1 minute").tag(60)
                            Text("5 minutes").tag(300)
                            Text("15 minutes").tag(900)
                        }
                    }
                    Picker("Sensitive screens stay open", selection: Binding(get: { SensitiveGate.shared.minutes },
                                                                            set: { SensitiveGate.shared.minutes = $0; SensitiveGate.shared.objectWillChange.send() })) {
                        Text("1 minute").tag(1)
                        Text("2 minutes").tag(2)
                        Text("5 minutes").tag(5)
                    }
                } header: { Text("Lock") } footer: {
                    Text(AppLock.available ? "Face ID falls back to your passcode." : "Set a passcode on this iPhone to use the lock.")
                }

                Section {
                    Button("Clear saved data on this iPhone", role: .destructive) {
                        model.home.clear(); model.vault.clear(); model.fitness.clear(); Haptics.success()
                    }
                } footer: {
                    Text("The last Home and Vault data is kept on this iPhone, encrypted while it's locked and left out of iCloud backups, so the remote opens instantly. Passwords are never saved by NODA.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.shell)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Palette.accent)
    }
}

private struct TailnetSection: View {
    @EnvironmentObject private var tailnet: Tailnet
    @State private var confirmForget = false
    @State private var loginURL: URL?

    var body: some View {
        Section {
            LabeledContent("Status", value: status)
            if case .needsLogin(let url?) = tailnet.state {
                Button("Sign in to Tailscale") { loginURL = url }
            }
            if let a = tailnet.address, tailnet.connected { LabeledContent("This iPhone", value: a).monospacedDigit() }
            if tailnet.enabled {
                Button("Disconnect this iPhone", role: .destructive) { confirmForget = true }
                    .confirmationDialog("Disconnect from your tailnet?", isPresented: $confirmForget, titleVisibility: .visible) {
                        Button("Disconnect", role: .destructive) { Task { await tailnet.forget() } }
                    } message: {
                        Text("NODA deletes its Tailscale sign-in from this iPhone. Remove \"\(TailnetNode.hostName)\" in the Tailscale admin console too.")
                    }
            } else {
                Button("Connect to Tailscale") { tailnet.connect() }
            }
        } header: {
            Label("Tailscale", systemImage: Icon.tailnet)
        } footer: {
            Text("Tailscale is built into NODA for its own traffic only. It isn't a VPN, and you don't need the Tailscale app. The sign-in stays on this iPhone, out of iCloud and backups.")
        }
        .sheet(item: $loginURL) { SafariView(url: $0).ignoresSafeArea() }
    }

    private var status: String {
        switch tailnet.state {
        case .running: return "Connected"
        case .starting: return "Connecting"
        case .needsLogin: return "Needs sign-in"
        case .needsApproval: return "Waiting for approval"
        case .failed: return "Couldn't start"
        case .off: return "Off"
        }
    }
}

private struct ServerSection: View {
    @ObservedObject var link: Link
    @EnvironmentObject private var model: AppModel
    @State private var confirmSignOut = false

    var body: some View {
        Section {
            LabeledContent("Address", value: link.isConfigured ? link.host : "Not set")
            PasskeyRow(target: link.target, signedIn: link.signedIn)
            if link.signedIn {
                Button("Sign out of \(link.target.title)", role: .destructive) { confirmSignOut = true }
                    .confirmationDialog("Sign out of \(link.target.title)?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button("Sign out", role: .destructive) { Task { await model.signOut(link.target) } }
                    } message: {
                        Text("This ends the session on the server too. You can change the address after signing out.")
                    }
            } else {
                Text("Sign in from the \(link.target.title) screen.").foregroundColor(Palette.faint)
            }
        } header: {
            Label(link.target.title, systemImage: link.target.icon)
        }
    }
}

private struct PasskeyRow: View {
    let target: Target
    let signedIn: Bool
    @EnvironmentObject private var model: AppModel
    @State private var busy = false
    @State private var note: String?
    @State private var confirmRemove = false

    var body: some View {
        let info = Passkey.info(target)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Face ID sign-in", systemImage: "faceid")
                Spacer()
                if busy { ProgressView() }
                else if let info {
                    Text("On since \(info.createdAt.formatted(date: .abbreviated, time: .omitted))")
                        .foregroundColor(Palette.faint)
                } else if signedIn {
                    Button("Set up") { setUp() }
                } else {
                    Text("Off").foregroundColor(Palette.faint)
                }
            }
            if let note { Text(note).font(TypeScale.caption).foregroundColor(Palette.danger) }
            if info != nil {
                Button("Remove passkey", role: .destructive) { confirmRemove = true }
                    .font(TypeScale.caption).buttonStyle(.borderless).disabled(busy)
            }
        }
        .confirmationDialog("Remove the \(target.title) passkey?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove passkey", role: .destructive) {
                Task { busy = true; await model.removePasskey(target); busy = false }
            }
        } message: {
            Text("You'll sign in to \(target.title) with your password until you set it up again.")
        }
    }

    private func setUp() {
        busy = true
        note = nil
        Task {
            do {
                let failed = try await model.setUpPasskeys()
                note = failed.contains(target) ? "Couldn't reach \(target.title). Try again when it's online." : nil
            } catch APIError.cancelled {
            } catch {
                note = ((error as? APIError) ?? .passkeyUnavailable).message
            }
            busy = false
        }
    }
}
