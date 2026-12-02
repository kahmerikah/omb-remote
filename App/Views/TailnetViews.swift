import SafariServices
import SwiftUI

/// Shown on the sign-in screen until the built-in Tailscale connection is up.
/// Walks through: connect → sign in to Tailscale (in an in-app browser) → connected.
struct TailnetCard: View {
    @EnvironmentObject private var tailnet: Tailnet
    @State private var loginURL: URL?
    @State private var wantsLogin = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Label(title, systemImage: Icon.tailnet)
                .font(TypeScale.title).foregroundColor(Palette.text)
            Text(detail)
                .font(TypeScale.body).foregroundColor(Palette.textDim)
                .fixedSize(horizontal: false, vertical: true)
            action
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
        .onChange(of: tailnet.state) { st in
            // Open Tailscale's sign-in page as soon as it's ready, if you just asked to connect.
            if wantsLogin, case .needsLogin(let url?) = st { loginURL = url; wantsLogin = false }
            if st == .running { loginURL = nil; Haptics.success() }
        }
        .sheet(item: $loginURL) { url in SafariView(url: url).ignoresSafeArea() }
    }

    private var title: String {
        switch tailnet.state {
        case .off, .failed: return "Connect to your tailnet"
        case .starting: return "Connecting to your tailnet"
        case .needsLogin: return "Sign in to Tailscale"
        case .needsApproval: return "Approve this iPhone"
        case .running: return "Connected to your tailnet"
        }
    }

    private var detail: String {
        switch tailnet.state {
        case .off: return "$ØMB has Tailscale built in, so you don't need the Tailscale app. Sign in once with the account your servers use."
        case .failed: return "Tailscale couldn't start. Try again."
        case .starting: return "This takes a few seconds."
        case .needsLogin: return "Sign in with the account your servers use. This iPhone shows up in your tailnet as \"\(TailnetNode.hostName)\"."
        case .needsApproval: return "Your tailnet asks an admin to approve new devices. Approve \"\(TailnetNode.hostName)\" in the Tailscale admin console and $ØMB connects on its own."
        case .running: return "Only $ØMB's own traffic uses it. It isn't a VPN."
        }
    }

    @ViewBuilder private var action: some View {
        switch tailnet.state {
        case .off, .failed:
            Button { wantsLogin = true; tailnet.connect() } label: { Label("Connect to Tailscale", systemImage: Icon.tailnet) }
                .buttonStyle(PrimaryButtonStyle())
        case .starting:
            Button {} label: { Text("Connecting") }.buttonStyle(PrimaryButtonStyle(busy: true)).disabled(true)
        case .needsLogin(let url):
            Button { loginURL = url } label: { Label("Sign in to Tailscale", systemImage: Icon.tailnet) }
                .buttonStyle(PrimaryButtonStyle(busy: url == nil))
                .disabled(url == nil)
        case .needsApproval, .running:
            EmptyView()
        }
    }
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}

/// Tailscale's sign-in page, in an in-app browser that doesn't share Safari's cookies.
struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let vc = SFSafariViewController(url: url)
        vc.preferredControlTintColor = UIColor(Palette.accent)
        vc.dismissButtonStyle = .close
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}
