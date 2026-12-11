import SwiftUI

/// Emails waiting for an answer, each with the reply Noda drafted. You send it yourself, from your mail app.
struct MailSheet: View {
    @ObservedObject var store: NodaStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if let note = store.mailNote {
                        Text(note).font(TypeScale.body).foregroundColor(Palette.textDim)
                    }
                    if store.mail.isEmpty {
                        EmptyState(icon: Icon.checkCircle, title: "Nobody is waiting on you")
                    }
                    ForEach(store.mail) { m in MailCard(store: store, mail: m) }
                }
                .padding(Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.screen.ignoresSafeArea())
            .navigationTitle("Needs a reply")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .onDisappear { store.mailNote = nil }
    }
}

private struct MailCard: View {
    @ObservedObject var store: NodaStore
    let mail: NodaMail
    @State private var reply: String
    @State private var wish = ""
    @State private var reading = false
    @Environment(\.openURL) private var openURL

    init(store: NodaStore, mail: NodaMail) {
        self.store = store
        self.mail = mail
        _reply = State(initialValue: mail.draft ?? "")
    }

    private var busy: Bool { store.mailBusy != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button { reading.toggle() } label: {
                HStack(alignment: .top) {
                    ScreenHeadline(text: mail.sender, detail: mail.subject)
                    Image(systemName: reading ? Icon.up : Icon.down).foregroundColor(Palette.textDim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(reading ? "Hides the email" : "Shows the email")
            if reading {
                Text(mail.text).font(TypeScale.body).foregroundColor(Palette.textDim)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }

            field("Your reply", text: $reply, lines: 3...12)
            HStack(spacing: Space.s) {
                field("Tell Noda what to say", text: $wish, lines: 1...3)
                Button(store.mailBusy == mail.id ? "Wait" : "Write") {
                    Haptics.tap()
                    Task { await store.act(mail, "rewrite", text: wish) }
                }
                .buttonStyle(SecondaryButtonStyle()).frame(width: 96)
                .disabled(busy || wish.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Text("To \(mail.address)").font(TypeScale.caption).foregroundColor(Palette.faint)
            Button("Open in Mail") {
                Haptics.tap()
                if let url = mail.compose(reply) { openURL(url) { ok in if !ok { store.mailNote = "No mail app is set up on this iPhone." } } }
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("Save to Drafts") { Haptics.tap(); Task { await store.act(mail, "drafts", text: reply) } }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(busy || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            HStack(spacing: Space.s) {
                Button("Tomorrow") { Haptics.tap(); Task { await store.act(mail, "later") } }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Remind me tomorrow")
                Button("Done") { Haptics.tap(); Task { await store.act(mail, "done") } }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .disabled(busy)
        }
        .row(highlighted: true)
        .onChange(of: mail.draft) { d in if let d, !d.isEmpty { reply = d } }
    }

    private func field(_ label: String, text: Binding<String>, lines: ClosedRange<Int>) -> some View {
        TextField(label, text: text, axis: .vertical)
            .lineLimit(lines)
            .font(TypeScale.body).foregroundColor(Palette.text)
            .padding(Space.m).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
    }
}
