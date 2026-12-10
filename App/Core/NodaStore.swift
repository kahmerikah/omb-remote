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

private struct NodaState: Decodable { let approvals: [NodaApproval] }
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
    }

    func refresh() async {
        guard link.isConfigured, link.signedIn else { return }
        let g = generation
        if let s: NodaState = try? await link.client.get("crew/state"), g == generation { approvals = s.approvals }
        guard !loaded, !thinking, let log: NodaLog = try? await link.client.get("crew/log"), g == generation else { return }
        loaded = true
        if lines.isEmpty {
            lines = log.turns.reversed().map { NodaLine(id: $0.id, mine: $0.role == "user", text: $0.text) }
        }
    }

    func ask(_ text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !thinking else { return }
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
    }
}
