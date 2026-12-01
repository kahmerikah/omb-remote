import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lock: AppLock
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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
                } header: { Text("Lock") } footer: {
                    Text(AppLock.available ? "Face ID falls back to your passcode." : "Set a passcode on this iPhone to use the lock.")
                }

                Section {
                    Button("Clear saved data on this iPhone", role: .destructive) {
                        model.home.clear(); model.vault.clear(); Haptics.success()
                    }
                } footer: {
                    Text("The last Home and Vault data is kept on this iPhone, encrypted while it's locked and left out of iCloud backups, so the remote opens instantly. Passwords are never saved by $ØMB. Tailscale keys stay in the Tailscale app.")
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
