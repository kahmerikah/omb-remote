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
    @FocusState private var focus: Field?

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
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            address = link.address
            if let e = link.error, e == .signedOut { error = e }
            focus = address.isEmpty ? .address : (username.isEmpty ? .username : .password)
        }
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

    private func fail(_ e: APIError) {
        Haptics.failure()
        withAnimation(.easeOut(duration: 0.2)) { error = e }
        withAnimation(.linear(duration: 0.35)) { shake += 1 }
    }
}
