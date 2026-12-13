import MessageUI
import SwiftUI

/// Texts waiting for an answer, each with the reply Noda drafted. Replies open in Messages; you press Send there.
struct TextsSheet: View {
    @ObservedObject var store: NodaStore
    @Environment(\.dismiss) private var dismiss
    @State private var pasted = ""
    @State private var pastedFrom = ""
    @State private var handing = false
    @State private var setup = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if let note = store.textNote {
                        Text(note).font(TypeScale.body).foregroundColor(Palette.textDim)
                    }
                    if store.texts.isEmpty {
                        EmptyState(icon: Icon.checkCircle, title: "Nobody is waiting on a text")
                    }
                    ForEach(store.texts) { t in TextCard(store: store, item: t) }
                    paste
                    howTo
                }
                .padding(Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.screen.ignoresSafeArea())
            .navigationTitle("Texts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .onDisappear { store.textNote = nil }
    }

    /// For a text the automation didn't catch: copy it in Messages and paste it here.
    private var paste: some View {
        ScreenSection(title: "Paste a text you got") {
            TextBox(label: "Who sent it", text: $pastedFrom, lines: 1...1)
            TextBox(label: "The message", text: $pasted, lines: 2...8)
            Button(handing ? "Wait" : "Give to Noda") {
                Haptics.tap()
                handing = true
                Task {
                    store.textNote = await store.receive(from: pastedFrom, number: nil, text: pasted)
                    pasted = ""; pastedFrom = ""; handing = false
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(handing || pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button { setup.toggle() } label: {
                HStack {
                    Text("Have Noda see new texts").font(TypeScale.title).foregroundColor(Palette.textDim)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Image(systemName: setup ? Icon.up : Icon.down).foregroundColor(Palette.textDim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if setup {
                Text("""
                iPhones don't let apps read Messages, so a Shortcuts automation hands each new text to Noda.

                1. Open Shortcuts, then Automation, then New Automation, then Message.
                2. Under Sender, pick the people Noda should watch (or set Message Contains to a single space to catch most texts).
                3. Choose Run Immediately, then Next, then New Blank Automation.
                4. Add the action "Give a text to Noda". Set Message to Shortcut Input's Content, From to its Sender, and Number to the sender's phone number.

                Texts go only to your hub, over your tailnet. Noda never sends a text. You press Send in Messages.
                """)
                .font(TypeScale.body).foregroundColor(Palette.textDim)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct TextCard: View {
    @ObservedObject var store: NodaStore
    let item: NodaText
    @State private var reply: String
    @State private var wish = ""
    @State private var composing = false
    @Environment(\.openURL) private var openURL

    init(store: NodaStore, item: NodaText) {
        self.store = store
        self.item = item
        _reply = State(initialValue: item.draft ?? "")
    }

    private var busy: Bool { store.textBusy != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ScreenHeadline(text: item.sender, detail: item.number)
            Text(item.text).font(TypeScale.body).foregroundColor(Palette.textDim)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)

            TextBox(label: "Your reply", text: $reply, lines: 2...10)
            HStack(spacing: Space.s) {
                TextBox(label: "Tell Noda what to say", text: $wish, lines: 1...3)
                Button(store.textBusy == item.id ? "Wait" : "Write") {
                    Haptics.tap()
                    Task { await store.act(item, "rewrite", text: wish) }
                }
                .buttonStyle(SecondaryButtonStyle()).frame(width: 96)
                .disabled(busy || wish.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Button("Open in Messages") {
                Haptics.tap()
                if MessageComposer.available { composing = true }
                else if let url = MessageComposer.link(to: item.number, body: reply) {
                    openURL(url) { ok in if !ok { store.textNote = "Messages isn't available on this iPhone." } }
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            HStack(spacing: Space.s) {
                Button("Tomorrow") { Haptics.tap(); Task { await store.act(item, "later") } }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Remind me tomorrow")
                Button("Done") { Haptics.tap(); Task { await store.act(item, "done") } }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .disabled(busy)
        }
        .row(highlighted: true)
        .onChange(of: item.draft) { d in if let d, !d.isEmpty { reply = d } }
        .sheet(isPresented: $composing) {
            MessageComposer(to: item.number, body: reply) { sent in
                composing = false
                if sent { Task { await store.act(item, "done") } }
            }
            .ignoresSafeArea()
        }
    }
}

/// A labelled multi-line field in the app's style.
struct TextBox: View {
    let label: String
    @Binding var text: String
    let lines: ClosedRange<Int>

    var body: some View {
        TextField(label, text: $text, axis: .vertical)
            .lineLimit(lines)
            .font(TypeScale.body).foregroundColor(Palette.text)
            .padding(Space.m).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
            .accessibilityLabel(label)
    }
}

/// Apple's own message sheet, filled in. Only you can press Send in it.
struct MessageComposer: UIViewControllerRepresentable {
    let to: String?
    let body: String
    let finished: (Bool) -> Void

    static var available: Bool { MFMessageComposeViewController.canSendText() }

    /// Fallback when the sheet isn't available: an sms: link with the reply filled in.
    static func link(to number: String?, body: String) -> URL? {
        let digits = (number ?? "").filter { $0.isNumber || $0 == "+" }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        let encoded = body.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "sms:\(digits)&body=\(encoded)")
    }

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        if let to, !to.isEmpty { vc.recipients = [to] }
        vc.body = body
        vc.messageComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let finished: (Bool) -> Void
        init(finished: @escaping (Bool) -> Void) { self.finished = finished }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            finished(result == .sent)
        }
    }
}
