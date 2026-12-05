import SwiftUI

/// Shown once per launch while a signed-in server still uses a password.
struct PasskeySetupSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var result: String?
    @State private var failed = false
    @State private var done = false
    @State private var shake: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Image(systemName: done ? "checkmark.circle.fill" : "faceid")
                .font(.system(.largeTitle, weight: .regular))
                .foregroundColor(done ? Palette.ok : Palette.accent)
                .padding(.top, Space.xl)

            Text(done ? "Face ID sign-in is on" : "Sign in with Face ID instead of a password")
                .font(.system(.title2, weight: .semibold)).foregroundColor(Palette.text)
                .fixedSize(horizontal: false, vertical: true)

            Text(done
                 ? "Next time a session ends, $ØMB signs you back in with one glance."
                 : "$ØMB makes a passkey in this iPhone's Secure Enclave for \(names). It never leaves the phone, and the servers only keep its public half.")
                .font(TypeScale.body).foregroundColor(Palette.textDim)
                .fixedSize(horizontal: false, vertical: true)

            if let result {
                Text(result).font(TypeScale.body).foregroundColor(failed ? Palette.danger : Palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            if done {
                Button("Done") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button(action: setUp) { Label("Set up Face ID sign-in", systemImage: "faceid") }
                    .buttonStyle(PrimaryButtonStyle(busy: busy))
                    .disabled(busy)
                    .modifier(Shake(animatableData: shake))
                Button("Not now") { dismiss() }
                    .font(TypeScale.title).foregroundColor(Palette.textDim)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(busy)
            }
        }
        .padding(.horizontal, Space.xl)
        .padding(.bottom, Space.l)
        .background(Palette.shell.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(busy)
    }

    private var names: String {
        let list = model.serversWithoutPasskey.map(\.title)
        return list.count == 2 ? "Home and Vault" : (list.first ?? "your servers")
    }

    private func setUp() {
        busy = true
        failed = false
        result = nil
        Task {
            do {
                let failedTargets = try await model.setUpPasskeys()
                if failedTargets.isEmpty {
                    Haptics.success()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { done = true }
                } else {
                    Haptics.failure()
                    failed = true
                    result = "Couldn't reach \(failedTargets.map(\.title).joined(separator: " and ")). Try again from Settings when it's online."
                    withAnimation(.linear(duration: 0.35)) { shake += 1 }
                }
            } catch APIError.cancelled {
                // Face ID sheet dismissed: stay here quietly.
            } catch {
                Haptics.failure()
                failed = true
                result = ((error as? APIError) ?? .passkeyUnavailable).message
                withAnimation(.linear(duration: 0.35)) { shake += 1 }
            }
            busy = false
        }
    }
}
