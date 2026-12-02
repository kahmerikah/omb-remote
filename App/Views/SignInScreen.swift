import SwiftUI

/// Shown on the screen when a server has no address or no session yet.
/// Fields use the username/password content types so iOS Passwords or your password manager can fill them.
struct SignInScreen: View {
    @ObservedObject var link: Link
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var tailnet: Tailnet
    @SceneStorage("signin.username") private var username = ""      // survives an interruption; never the password
    @State private var address = ""
    @State private var password = ""
    @State private var alsoOther = true
    @State private var busy = false
    @State private var error: APIError?
    @State private var shake: CGFloat = 0
    @State private var usePassword = false
    @State private var triedFaceID = false
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focus: Field?

    private var hasPasskey: Bool { Passkey.info(link.target) != nil && link.isConfigured }
    private var showPasswordForm: Bool { !hasPasskey || usePassword }

    private enum Field { case address, username, password }

    private var other: Target { link.target == .home ? .vault : .home }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                ScreenHeadline(text: "Sign in to \(link.target.title)",
                               detail: link.target == .home ? "Your PC's $ØMB Home hub" : "Your cloud $ØMB Vault")

                if !tailnet.connected {
                    Label("Tailscale is off on this iPhone. Turn it on in the Tailscale app to reach \(link.target.title).",
                          systemImage: "exclamationmark.triangle")
                        .font(TypeScale.body).foregroundColor(Palette.gold)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !link.isConfigured {
                    Label("On your PC, open $ØMB Home and choose Pair $ØMB Remote. Scan the code with the iPhone camera to fill in both servers.",
                          systemImage: Icon.pair)
                        .font(TypeScale.body).foregroundColor(Palette.textDim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showPasswordForm {
                VStack(spacing: Space.s) {
                    field("Server address", text: $address, field: .address) {
                        TextField(link.target.placeholder, text: $address)
                            .keyboardType(.URL).textContentType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.next).onSubmit { focus = .username }
                    }
                    field("Username", text: $username, field: .username) {
                        TextField("kyle", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.next).onSubmit { focus = .password }
                    }
                    field("Password", text: $password, field: .password) {
                        SecureField("", text: $password)
                            .textContentType(.password)
                            .submitLabel(.go).onSubmit { submit() }
                    }
                }

                if model.link(other).isConfigured && !model.link(other).signedIn {
                    Toggle("Also sign in to \(other.title)", isOn: $alsoOther)
                        .font(TypeScale.body).foregroundColor(Palette.text).tint(Palette.accent)
                }

                if let error {
                    Text(error.message).font(TypeScale.body).foregroundColor(Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }

                Button("Sign in", action: submit)
                    .buttonStyle(PrimaryButtonStyle(busy: busy))
                    .disabled(busy || address.isEmpty || username.isEmpty || password.isEmpty)
                    .modifier(Shake(animatableData: shake))
                if hasPasskey {
                    Button("Use Face ID instead") { withAnimation { usePassword = false }; error = nil }
                        .font(TypeScale.title).foregroundColor(Palette.textDim)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                } else {
                    if let error {
                        Text(error.message).font(TypeScale.body).foregroundColor(Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button(action: faceID) { Label("Sign in with Face ID", systemImage: "faceid") }
                        .buttonStyle(PrimaryButtonStyle(busy: busy))
                        .disabled(busy)
                        .modifier(Shake(animatableData: shake))
                    Button("Use password instead") {
                        withAnimation { usePassword = true }
                        error = nil
                        focus = .password
                    }
                    .font(TypeScale.title).foregroundColor(Palette.textDim)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            address = link.address
            if username.isEmpty { username = Target.defaultUsername }
            if let e = link.error, e == .signedOut, !hasPasskey { error = e }
            if showPasswordForm {
                focus = address.isEmpty ? .address : (username.isEmpty ? .username : .password)
            } else if scenePhase == .active {
                autoFaceID()
            }
        }
        .onChange(of: link.address) { new in
            // Filled in by a pairing link or by Home while this screen is up.
            address = new
            if username.isEmpty { username = Target.defaultUsername }
        }
        .onChange(of: scenePhase) { phase in if phase == .active && !showPasswordForm { autoFaceID() } }
    }

    private func field<F: View>(_ title: String, text: Binding<String>, field: Field, @ViewBuilder _ input: () -> F) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(TypeScale.caption).foregroundColor(Palette.faint)
            input()
                .focused($focus, equals: field)
                .font(TypeScale.body).foregroundColor(Palette.text)
                .padding(.horizontal, Space.m).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                    .stroke(focus == field ? Palette.accent.opacity(0.7) : Palette.line))
        }
    }

    private func submit() {
        guard !busy else { return }
        do { _ = try APIClient.normalize(address) } catch {
            fail((error as? APIError) ?? .notConfigured); return
        }
        busy = true
        error = nil
        let pw = password
        Task {
            await model.setAddress(link.target, address)
            do {
                try await model.signIn(link.target, username: username.trimmingCharacters(in: .whitespaces),
                                       password: pw, alsoOther: alsoOther)
                password = ""
                Haptics.success()
            } catch {
                fail((error as? APIError) ?? .unreachable)
            }
            busy = false
        }
    }

    /// Offer Face ID by itself once, only when the app is really in front (not under a call banner).
    private func autoFaceID() {
        guard !triedFaceID, !busy else { return }
        triedFaceID = true
        faceID()
    }

    private func faceID() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                try await model.signInWithPasskey(link.target)
                Haptics.success()
            } catch APIError.cancelled {
                // Face ID dismissed: leave the button there.
            } catch {
                let e = (error as? APIError) ?? .unreachable
                if e == .passkeyRejected { usePassword = true }
                fail(e)
            }
            busy = false
        }
    }

    private func fail(_ e: APIError) {
        Haptics.failure()
        withAnimation(.easeOut(duration: 0.2)) { error = e }
        withAnimation(.linear(duration: 0.35)) { shake += 1 }
    }
}
