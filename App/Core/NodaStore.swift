import Foundation
import SwiftUI
import TrustKit

/// One line of the conversation with Noda.
struct NodaLine: Identifiable, Equatable {
    let id: String
    let mine: Bool
    var text: String
    var image: Data? = nil
    var files: [String] = []
    var links: [URL] = []
    var failed = false
}

struct NodaReply: Decodable {
    let ok: Bool
    let reply: String
    let image: String?
    let file: String?
    let files: [String]
    let links: [String]

    enum CodingKeys: String, CodingKey { case ok, reply, image, file, files, links }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decode(Bool.self, forKey: .ok)) ?? true
        reply = (try? c.decode(String.self, forKey: .reply)) ?? ""
        image = try? c.decode(String.self, forKey: .image)
        file = try? c.decode(String.self, forKey: .file)
        files = (try? c.decode([String].self, forKey: .files)) ?? []
        links = (try? c.decode([String].self, forKey: .links)) ?? []
    }
}

struct NodaApproval: Decodable, Identifiable, Equatable {
    let id: String
    let summary: String
}

/// Something someone is waiting on you to answer, for the reply reminders.
protocol ReplyWaiting: Identifiable where ID == String {
    var who: String { get }
    var about: String { get }
    var due: Date? { get }
    var reminded: Int? { get }
}

/// An email someone is waiting on you to answer. The hub reads the mailbox; nothing here can send.
struct NodaMail: Decodable, Identifiable, Equatable, ReplyWaiting {
    let id: String
    let sender: String
    let address: String
    let subject: String
    let text: String
    let draft: String?
    let remindAt: String?
    let reminded: Int?

    var due: Date? { Fmt.date(remindAt) }
    var who: String { sender }
    var about: String { subject }

    /// Opens a filled-in reply in your own mail app, where you read it and send it.
    func compose(_ body: String) -> URL? {
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject.lowercased().hasPrefix("re:") ? subject : "Re: " + subject),
                        URLQueryItem(name: "body", value: body)]
        return c.url
    }
}

/// A text someone is waiting on you to answer. Your iPhone hands texts to the hub (a Shortcuts automation, or you
/// pasting one in); nothing here can send. Replies open in Messages, where you press Send yourself.
struct NodaText: Decodable, Identifiable, Equatable, ReplyWaiting {
    let id: String
    let sender: String
    let number: String?
    let text: String
    let draft: String?
    let remindAt: String?
    let reminded: Int?

    var due: Date? { Fmt.date(remindAt) }
    var who: String { sender }
    var about: String { text.count > 80 ? String(text.prefix(79)) + "…" : text }
}

/// A job Noda's team is on.
struct NodaJob: Decodable, Equatable {
    let id: String
    let goal: String
    let status: String
    let step: String?
    let result: String?
}

private struct NodaState: Decodable {
    struct Mail: Decodable { let waiting: [NodaMail] }
    struct Texts: Decodable { let waiting: [NodaText] }
    let approvals: [NodaApproval]
    let mail: Mail?
    let texts: Texts?
    let jobs: [NodaJob]?
}
private struct NodaLog: Decodable {
    struct Turn: Decodable { let id: String; let role: String; let text: String }
    let turns: [Turn]
}

/// Talks to Noda on the Home hub. What you type goes only to your own hub, over your tailnet, and the
/// conversation is kept there, not on the phone.
@MainActor
final class NodaStore: ObservableObject {
    @Published private(set) var lines: [NodaLine] = []
    @Published private(set) var approvals: [NodaApproval] = []
    @Published private(set) var thinking = false
    @Published private(set) var deciding: Set<String> = []
    @Published private(set) var mail: [NodaMail] = []
    @Published private(set) var job: NodaJob?
    @Published private(set) var mailBusy: String?
    @Published var mailNote: String?
    @Published private(set) var texts: [NodaText] = []
    @Published private(set) var textBusy: String?
    @Published var textNote: String?
    private var working: Set<String> = []       // team jobs whose answer hasn't been shown yet
    private let link: Link
    private let actions: ActionCenter
    private var loaded = false
    private var generation = 0          // a sign-out makes any reply still on its way stale

    /// Noda thinks on a PS4; a long answer can take a couple of minutes.
    private static let patience: TimeInterval = 180

    init(link: Link, actions: ActionCenter) {
        self.link = link
        self.actions = actions
        actions.register("noda.decide") { [weak self] p in await self?.doDecide(p) ?? .failed }
        actions.register("noda.mail") { [weak self] p in await self?.doMail(p) ?? .failed }
        actions.register("noda.text") { [weak self] p in await self?.doText(p) ?? .failed }
    }

    func refresh() async {
        guard link.isConfigured, link.signedIn else { return }
        let g = generation
        if let s: NodaState = try? await link.client.get("crew/state"), g == generation {
            if approvals != s.approvals { approvals = s.approvals }
            showJobs(s.jobs ?? [])
            let waiting = s.mail?.waiting ?? []
            if mail != waiting { mail = waiting }
            await Notifier.shared.remindToReply(waiting)
            let textsWaiting = s.texts?.waiting ?? []
            if texts != textsWaiting { texts = textsWaiting }
            await Notifier.shared.remindToText(textsWaiting)
        }
        await sendHeldTexts()
        guard !loaded, !thinking, let log: NodaLog = try? await link.client.get("crew/log"), g == generation else { return }
        loaded = true
        if lines.isEmpty {
            lines = log.turns.reversed().map { NodaLine(id: $0.id, mine: $0.role == "user", text: $0.text) }
        }
    }

    func ask(_ text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !thinking else { return }
        // Calendar and to-do requests are done right here on the phone, so they never reach the hub's device
        // commands (which once answered "add … to my calendar" with a TV's state).
        if let intent = PhoneIntent.parse(t) {
            lines.append(NodaLine(id: UUID().uuidString, mine: true, text: t))
            lines.append(NodaLine(id: UUID().uuidString, mine: false, text: await PhoneActions.run(intent)))
            return
        }
        let g = generation
        lines.append(NodaLine(id: UUID().uuidString, mine: true, text: t))
        thinking = true
        defer { if g == generation { thinking = false } }
        do {
            let r: NodaReply = try await BackgroundGuard.run("omb.noda") {
                try await link.client.post("crew/ask", ["text": t], timeout: Self.patience)
            }
            guard g == generation else { return }
            var line = NodaLine(id: UUID().uuidString, mine: false, text: r.reply)
            line.files = [r.file].compactMap { $0 } + r.files
            line.links = r.links.compactMap { URL(string: $0) }.filter { $0.scheme == "https" || $0.scheme == "http" }
            if let path = r.image, let name = path.split(separator: "/").last {
                line.image = try? await link.client.data("crew/media/\(name)")
            }
            guard g == generation else { return }
            lines.append(line)
            await refresh()
        } catch {
            guard g == generation else { return }
            let e = (error as? APIError) ?? .unreachable
            if e == .signedOut { link.fail(e) }
            lines.append(NodaLine(id: UUID().uuidString, mine: false, text: e.message, failed: true))
        }
    }

    /// The job in hand, and the answer to any that just finished.
    private func showJobs(_ jobs: [NodaJob]) {
        let now = jobs.first { $0.status == "working" }
        if job != now { job = now }
        for j in jobs.reversed() {
            if j.status == "working" {
                working.insert(j.id)
            } else if working.remove(j.id) != nil, let text = j.result {
                lines.append(NodaLine(id: j.id, mine: false, text: text, failed: j.status == "failed"))
            }
        }
    }

    /// Done, remind me tomorrow, rewrite, or save to your Drafts. Only buttons you press call this.
    func act(_ m: NodaMail, _ what: String, text: String = "") async {
        let kind: ActionKind
        let summary: String
        switch what {
        case "done": kind = .markRead; summary = "Finished with \(m.sender)'s email"
        case "later": kind = .remind; summary = "Remind me tomorrow about \(m.sender)'s email"
        case "drafts": kind = .listEdit; summary = "Save a reply to \(m.sender) in Drafts"
        default: kind = .listEdit; summary = "Write a reply to \(m.sender)"
        }
        // The draft itself stays out of the activity log, so it's handed over here and not in the params.
        mailText = text
        await actions.submit(ActionRequest(kind: kind, action: "noda.mail", params: ["id": m.id, "do": what], summary: summary))
    }

    private var mailText = ""

    private func doMail(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let what = p["do"], mailBusy == nil else { return .failed }
        mailBusy = id
        mailNote = nil
        defer { mailBusy = nil }
        let body: [String: Any] = ["do": what, "when": "tomorrow", "text": mailText]
        do {
            let r: NodaReply = try await BackgroundGuard.run("omb.noda") {
                try await link.client.post("crew/mail/\(id)", body, timeout: Self.patience)
            }
            if !r.ok || what == "drafts" || what == "later" { mailNote = r.reply }
            await refresh()
            return .init(ok: r.ok)
        } catch {
            mailNote = ((error as? APIError) ?? .unreachable).message
            return .failed
        }
    }

    // MARK: texts

    /// Done, remind me tomorrow, or rewrite. Only buttons you press call this.
    func act(_ t: NodaText, _ what: String, text: String = "") async {
        let kind: ActionKind
        let summary: String
        switch what {
        case "done": kind = .markRead; summary = "Finished with \(t.sender)'s text"
        case "later": kind = .remind; summary = "Remind me tomorrow about \(t.sender)'s text"
        default: kind = .listEdit; summary = "Write a reply to \(t.sender)"
        }
        textWish = text
        await actions.submit(ActionRequest(kind: kind, action: "noda.text", params: ["id": t.id, "do": what], summary: summary))
    }

    private var textWish = ""

    private func doText(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"], let what = p["do"], textBusy == nil else { return .failed }
        textBusy = id
        textNote = nil
        defer { textBusy = nil }
        let body: [String: Any] = ["do": what, "when": "tomorrow", "text": textWish]
        do {
            let r: NodaReply = try await BackgroundGuard.run("omb.noda") {
                try await link.client.post("crew/texts/\(id)", body, timeout: Self.patience)
            }
            if !r.ok || what == "later" { textNote = r.reply }
            await refresh()
            return .init(ok: r.ok)
        } catch {
            textNote = ((error as? APIError) ?? .unreachable).message
            return .failed
        }
    }

    /// Hands a text you got to Noda, which decides whether it needs an answer and drafts one. If the hub can't be
    /// reached the text waits on the phone and goes the next time Noda checks in.
    @discardableResult
    func receive(from sender: String, number: String?, text: String) async -> String {
        let t = HeldText(sender: sender.trimmingCharacters(in: .whitespacesAndNewlines),
                         number: number?.trimmingCharacters(in: .whitespacesAndNewlines),
                         text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !t.text.isEmpty else { return "That text was empty." }
        if let r = await deliver(t) { await refresh(); return r }
        HeldText.hold(t)
        return "Noda's hub isn't reachable right now. The text will go to Noda the next time it can."
    }

    private func deliver(_ t: HeldText) async -> String? {
        guard link.isConfigured, link.signedIn else { return nil }
        var body: [String: Any] = ["from": t.sender.isEmpty ? (t.number ?? "Someone") : t.sender, "text": t.text]
        if let n = t.number, !n.isEmpty { body["number"] = n }
        guard let r: NodaReply = try? await link.client.post("crew/texts", body, timeout: 30) else { return nil }
        return r.reply
    }

    private func sendHeldTexts() async {
        let held = HeldText.all()
        guard !held.isEmpty else { return }
        var left: [HeldText] = []
        for t in held where await deliver(t) == nil { left.append(t) }
        HeldText.replace(with: left)
        if left.count < held.count, let s: NodaState = try? await link.client.get("crew/state") {
            let w = s.texts?.waiting ?? []
            if texts != w { texts = w }
            await Notifier.shared.remindToText(w)
        }
    }

    /// A file Noda made, saved where the share sheet can reach it.
    func file(_ name: String) async -> URL? {
        guard !name.contains("/"), !name.contains("\\"),
              let data = try? await link.client.data("crew/out/\(name)") else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            return nil
        }
    }

    /// Only the Approve and No buttons call this, so it is always you deciding.
    func decide(_ a: NodaApproval, yes: Bool) async {
        await actions.submit(ActionRequest(kind: .deviceControl, action: "noda.decide", params: ["id": a.id, "yes": yes ? "1" : "0"],
                                           summary: (yes ? "Let Noda: " : "Tell Noda no: ") + a.summary))
    }

    private func doDecide(_ p: [String: String]) async -> ActionCenter.Result {
        guard let id = p["id"] else { return .failed }
        let yes = p["yes"] == "1"
        deciding.insert(id)
        defer { deciding.remove(id) }
        do {
            let r: NodaReply = try await BackgroundGuard.run("omb.noda") {
                try await link.client.post("crew/approvals/\(id)", ["approve": yes], timeout: 60)
            }
            approvals.removeAll { $0.id == id }
            lines.append(NodaLine(id: UUID().uuidString, mine: false, text: r.reply, failed: !r.ok))
            return .init(ok: r.ok)
        } catch {
            let e = (error as? APIError) ?? .unreachable
            lines.append(NodaLine(id: UUID().uuidString, mine: false, text: e.message, failed: true))
            return .failed
        }
    }

    func clear() {
        generation += 1
        lines = []; approvals = []; thinking = false; loaded = false
        mail = []; job = nil; mailNote = nil; working = []
        texts = []; textNote = nil
        Task {
            await Notifier.shared.remindToReply([])
            await Notifier.shared.remindToText([])
        }
    }
}

/// Texts waiting for the hub. Kept in a protected file on the phone, never in the activity log.
struct HeldText: Codable, Equatable {
    let sender: String
    let number: String?
    let text: String

    private static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("held-texts.json")
    }

    static func all() -> [HeldText] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([HeldText].self, from: $0) } ?? []
    }

    static func hold(_ t: HeldText) { replace(with: Array((all() + [t]).suffix(50))) }

    static func replace(with list: [HeldText]) {
        if list.isEmpty { try? FileManager.default.removeItem(at: url); return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(list).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
