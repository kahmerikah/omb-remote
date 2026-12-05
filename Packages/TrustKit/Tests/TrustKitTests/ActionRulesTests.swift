import XCTest
@testable import TrustKit

final class ActionPolicyTests: XCTestCase {
    func testOutboundAndDestructiveKindsCanNeverBeAutomatic() {
        var p = ActionPolicy()
        for kind in [ActionKind.send, .pay, .moveMoney, .cancel, .delete, .call, .share, .book, .reschedule] {
            XCTAssertEqual(kind.floor, .askFirst, "\(kind)")
            XCTAssertThrowsError(try p.set(.auto, for: kind)) { err in
                XCTAssertEqual(err as? ActionPolicy.Failure, .belowFloor(kind))
            }
            XCTAssertGreaterThanOrEqual(p.mode(for: kind), .askFirst)
            XCTAssertFalse(ActionPolicy.allowedModes(for: kind).contains(.auto))
        }
    }

    func testStricterIsAllowed() throws {
        var p = ActionPolicy()
        try p.set(.remindOnly, for: .pay)
        XCTAssertEqual(p.mode(for: .pay), .remindOnly)
        try p.set(.askFirst, for: .deviceControl)
        XCTAssertEqual(p.mode(for: .deviceControl), .askFirst)
        p.reset(.deviceControl)
        XCTAssertEqual(p.mode(for: .deviceControl), .auto)
    }

    func testTamperedPolicyIsClampedToTheFloor() throws {
        // A stored policy saying "pay: auto" (from an old version or an edit) still reads as Ask-first.
        let json = #"{"overrides":{"pay":0,"send":0}}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(ActionPolicy.self, from: json)
        XCTAssertEqual(p.mode(for: .pay), .askFirst)
        XCTAssertEqual(p.mode(for: .send), .askFirst)
    }

    func testLowStakesDefaultToAuto() {
        let p = ActionPolicy()
        for kind in [ActionKind.tag, .sort, .remind, .markRead, .sync, .deviceControl, .listEdit] {
            XCTAssertEqual(p.mode(for: kind), .auto, "\(kind)")
        }
    }
}

final class ActionGateTests: XCTestCase {
    private func req(_ kind: ActionKind, _ prov: Provenance, summary: String = "Do it") -> ActionRequest {
        ActionRequest(kind: kind, action: "test.\(kind.rawValue)", params: ["x": "1"], summary: summary, provenance: prov)
    }

    func testDirectUserActionsRun() {
        XCTAssertEqual(ActionGate.decide(req(.delete, .user), policy: ActionPolicy()), .execute)
    }

    func testAssistantNeedsApprovalForOutbound() {
        for kind in ActionKind.allCases where kind.isOutbound {
            XCTAssertEqual(ActionGate.decide(req(kind, .assistant), policy: ActionPolicy()), .propose, "\(kind)")
        }
    }

    func testOutsideContentCanNeverRunAnOutboundAction() throws {
        // Even if a floor were somehow lowered, an email can only ever produce a proposal.
        let fromEmail = Provenance.external(source: "an email")
        for kind in ActionKind.allCases where kind.isOutbound {
            XCTAssertNotEqual(ActionGate.decide(req(kind, fromEmail), policy: ActionPolicy()), .execute, "\(kind)")
        }
    }

    func testOutsideContentCanStillDoLowStakesWork() {
        XCTAssertEqual(ActionGate.decide(req(.tag, .external(source: "an email")), policy: ActionPolicy()), .execute)
    }

    func testApprovalRunsOnlyTheExactProposal() {
        let r = req(.send, .assistant, summary: "Text Mom: running late")
        let proposal = Proposal(request: r, remindOnly: false)
        let token = ApprovalToken.userApproved(proposal)!
        XCTAssertEqual(ActionGate.decide(r, policy: ActionPolicy(), approval: token), .execute)

        var changed = r
        changed.params["to"] = "someone else"
        if case .refuse = ActionGate.decide(changed, policy: ActionPolicy(), approval: token) {} else {
            XCTFail("A changed request must not reuse an approval")
        }
    }

    func testRemindOnlyNeverRuns() throws {
        var p = ActionPolicy()
        try p.set(.remindOnly, for: .pay)
        let r = req(.pay, .assistant)
        XCTAssertEqual(ActionGate.decide(r, policy: p), .remindOnly)
        XCTAssertNil(ApprovalToken.userApproved(Proposal(request: r, remindOnly: true)))
        let token = ApprovalToken.userApproved(Proposal(request: r, remindOnly: false))!
        if case .refuse = ActionGate.decide(r, policy: p, approval: token) {} else { XCTFail("Remind-only ran") }
    }
}

final class TrustStateTests: XCTestCase {
    func testLogIsNewestFirstAndCapped() {
        var s = TrustState()
        let r = ActionRequest(kind: .tag, action: "t", summary: "tag")
        for _ in 0..<(TrustState.maxEntries + 10) { s.log(AuditEntry(request: r, mode: .auto, decision: .automatic)) }
        XCTAssertEqual(s.entries.count, TrustState.maxEntries)
        let last = AuditEntry(request: r, mode: .auto, decision: .automatic, note: "newest")
        s.log(last)
        XCTAssertEqual(s.entries.first?.note, "newest")
    }

    func testRoundTripsThroughDisk() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = TrustFile(url: url)
        var s = TrustState()
        try s.policy.set(.remindOnly, for: .pay)
        let r = ActionRequest(kind: .send, action: "msg.send", params: ["to": "Mom"], summary: "Text Mom",
                              provenance: .external(source: "a text"))
        s.proposals.append(Proposal(request: r, remindOnly: false))
        s.log(AuditEntry(request: r, mode: .askFirst, decision: .proposed,
                         undo: UndoRecipe(action: "x", params: [:], label: "Undo")))
        try file.save(s)
        let back = file.load()
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.policy.mode(for: .pay), .remindOnly)
    }
}
