import SwiftUI

/// Noda: the front of the app. Anything waiting for your OK, the conversation, and the box you type in.
struct NodaScreen: View {
    @ObservedObject var store: NodaStore
    @SceneStorage("draft.noda") private var draft = ""
    @FocusState private var focused: Bool
    @State private var shared: SharedFile?
    @State private var fetching: String?
    @State private var showMail = false
    @State private var showTexts = false

    private let ideas = ["What's on right now?", "Add dentist to my calendar tomorrow at 3pm", "Add milk to my to-do list",
                         "Read me the digest"]

    var body: some View {
        VStack(spacing: Space.m) {
            if !store.approvals.isEmpty { approvals }
            if !store.mail.isEmpty { mail }
            if !store.texts.isEmpty { texts }
            conversation
            composer
        }
        .task { await store.refresh() }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .sheet(isPresented: $showMail) { MailSheet(store: store) }
        .sheet(isPresented: $showTexts) { TextsSheet(store: store) }
    }

    private var approvals: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ScreenHeadline(text: store.approvals.count == 1 ? "1 thing needs your OK" : "\(store.approvals.count) things need your OK")
            // The newest two; the rest move up as you answer.
            ForEach(store.approvals.prefix(2)) { a in
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(a.summary).font(TypeScale.body).foregroundColor(Palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Space.s) {
                        Button("No") { Haptics.tap(); Task { await store.decide(a, yes: false) } }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Approve") { Haptics.tap(); Task { await store.decide(a, yes: true) } }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    .disabled(store.deciding.contains(a.id))
                }
                .row(highlighted: true)
                .transition(.pop(.top))
            }
        }
        .animation(Motion.enter, value: store.approvals)
    }

    private var mail: some View {
        Button { Haptics.tap(); showMail = true } label: {
            HStack {
                ScreenHeadline(text: store.mail.count == 1 ? "1 email needs a reply" : "\(store.mail.count) emails need a reply",
                               detail: store.mail.prefix(3).map(\.sender).joined(separator: ", "))
                Image(systemName: Icon.right).foregroundColor(Palette.textDim)
            }
            .row(highlighted: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the emails and the replies Noda drafted")
    }

    private var texts: some View {
        Button { Haptics.tap(); showTexts = true } label: {
            HStack {
                ScreenHeadline(text: store.texts.count == 1 ? "1 text needs a reply" : "\(store.texts.count) texts need a reply",
                               detail: store.texts.prefix(3).map(\.sender).joined(separator: ", "))
                Image(systemName: Icon.right).foregroundColor(Palette.textDim)
            }
            .row(highlighted: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the texts and the replies Noda drafted")
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if store.lines.isEmpty && !store.thinking {
                        ScreenHeadline(text: "What do you need?")
                        ForEach(Array(ideas.enumerated()), id: \.element) { i, idea in
                            Button { send(idea) } label: {
                                Text(idea).font(TypeScale.body).foregroundColor(Palette.textDim).row()
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .stagger(i)
                        }
                    }
                    ForEach(store.lines) { line in LineView(line: line, fetching: fetching, open: open) }
                    if store.thinking {
                        Text("Thinking").font(TypeScale.body).foregroundColor(Palette.faint).transition(.opacity)
                    }
                    if let job = store.job {
                        Text("\(CrewMember.on(step: job.step)?.name ?? "Noda") is on “\(job.goal)”. Now: \(job.step ?? "planning").")
                            .font(TypeScale.body).foregroundColor(Palette.faint).transition(.opacity)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .animation(Motion.enter, value: store.lines.count)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.lines.count) { _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: store.thinking) { _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: focused) { _ in proxy.scrollTo("end", anchor: .bottom) }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Space.s) {
            TextField("Ask Noda", text: $draft, axis: .vertical)
                .focused($focused).lineLimit(1...5)
                .font(TypeScale.body).foregroundColor(Palette.text)
                .padding(Space.m).frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
                .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                    .stroke(focused ? Palette.accent.opacity(0.7) : Palette.line))
            Button { send(draft) } label: {
                Image(systemName: "arrow.up").font(.system(.body, weight: .semibold))
                    .foregroundColor(Palette.shell).frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .fill(canSend ? Palette.accent : Palette.accent.opacity(0.35)))
            }
            .buttonStyle(.plain).disabled(!canSend)
            .accessibilityLabel("Send")
        }
    }

    private var canSend: Bool { !store.thinking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send(_ text: String) {
        guard !store.thinking else { return }
        Haptics.tap()
        if text == draft { draft = "" }
        Task { await store.ask(text) }
    }

    private func open(_ name: String) {
        guard fetching == nil else { return }
        fetching = name
        Task {
            if let url = await store.file(name) { shared = SharedFile(url: url) } else { Haptics.failure() }
            fetching = nil
        }
    }
}

/// You on the right in a panel; Noda plain on the glass, so the answer reads like text and not a card.
private struct LineView: View {
    let line: NodaLine
    let fetching: String?
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !line.text.isEmpty {
                Text(line.text).font(TypeScale.body)
                    .foregroundColor(line.failed ? Palette.danger : Palette.text)
                    .lineSpacing(3).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel((line.mine ? "You: " : "Noda: ") + line.text)
            }
            if let data = line.image, let ui = UIImage(data: data) {
                Image(uiImage: ui).interpolation(.none).resizable().scaledToFit()
                    .frame(maxWidth: 220).clipShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
                    .accessibilityLabel("Picture Noda made")
            }
            ForEach(line.files, id: \.self) { f in
                Button { open(f) } label: {
                    Label(fetching == f ? "Getting \(f)" : f, systemImage: Icon.export)
                        .font(TypeScale.body).foregroundColor(Palette.accent).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            ForEach(Array(line.links.prefix(5)), id: \.self) { u in
                SwiftUI.Link(u.host ?? u.absoluteString, destination: u)
                    .font(TypeScale.body).tint(Palette.accent).frame(minHeight: 44)
            }
        }
        .padding(line.mine ? Space.m : 0)
        .background {
            if line.mine { RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.key) }
        }
        .frame(maxWidth: .infinity, alignment: line.mine ? .trailing : .leading)
        .padding(line.mine ? .leading : .trailing, Space.xl)
        .transition(.pop(line.mine ? .bottomTrailing : .bottomLeading))
    }
}

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
