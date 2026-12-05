import XCTest
@testable import TrustKit

final class NotificationRouterTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c
    }()

    /// 2026-12-07 is a Monday.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func item(_ u: Urgency, _ c: LifeContext = .personal) -> NotifyItem {
        NotifyItem(id: UUID().uuidString, title: "t", body: "b", urgency: u, context: c, category: "test")
    }

    func testSafetyAlwaysInterrupts() {
        let s = NotifySettings()
        for focus in [true, false] {
            XCTAssertEqual(NotificationRouter.route(item(.safety, .work), settings: s, focusActive: focus, now: at(7, 23), calendar: cal),
                           .interrupt(timeSensitive: true))
            XCTAssertEqual(NotificationRouter.route(item(.timeCritical), settings: s, focusActive: focus, now: at(7, 10), calendar: cal),
                           .interrupt(timeSensitive: true))
        }
    }

    func testNormalItemsWaitForTheNextDigest() {
        let s = NotifySettings()   // morning 7:00, midday off, evening 20:00
        XCTAssertEqual(NotificationRouter.route(item(.normal), settings: s, focusActive: false, now: at(7, 10), calendar: cal), .digest(.evening))
        XCTAssertEqual(NotificationRouter.route(item(.normal), settings: s, focusActive: false, now: at(7, 21), calendar: cal), .digest(.morning))
        var m = s; m.middayOn = true
        XCTAssertEqual(NotificationRouter.route(item(.normal), settings: m, focusActive: false, now: at(7, 10), calendar: cal), .digest(.midday))
    }

    func testLowPriorityGoesInTheMorningBrief() {
        XCTAssertEqual(NotificationRouter.route(item(.low), settings: NotifySettings(), focusActive: false, now: at(7, 10), calendar: cal),
                       .digest(.morning))
    }

    func testOffHoursGuardSendsWorkToTheMorning() {
        let s = NotifySettings()
        // Monday 19:00, after the 18:00 cutoff
        XCTAssertEqual(NotificationRouter.route(item(.normal, .work), settings: s, focusActive: false, now: at(7, 19), calendar: cal),
                       .digest(.morning))
        // Saturday 11:00 is not a work day
        XCTAssertEqual(NotificationRouter.route(item(.normal, .work), settings: s, focusActive: false, now: at(12, 11), calendar: cal),
                       .digest(.morning))
        // Monday 10:00 is work time: next digest as usual
        XCTAssertEqual(NotificationRouter.route(item(.normal, .work), settings: s, focusActive: false, now: at(7, 10), calendar: cal),
                       .digest(.evening))
        var off = s; off.offHoursOn = false
        XCTAssertEqual(NotificationRouter.route(item(.normal, .work), settings: off, focusActive: false, now: at(7, 19), calendar: cal),
                       .digest(.evening))   // guard off: 19:00 → the 20:00 wrap-up
    }

    func testEveningWrapUpLeavesOutNonUrgentWork() {
        let s = NotifySettings()
        let q = [item(.normal, .work), item(.normal), item(.low, .work)]
        XCTAssertEqual(NotificationRouter.digestItems(q, slot: .evening, settings: s).count, 1)
        XCTAssertEqual(NotificationRouter.digestItems(q, slot: .morning, settings: s).count, 3)
    }

    func testNextFireRollsToTomorrow() {
        let s = NotifySettings()
        XCTAssertEqual(NotificationRouter.nextFire(.morning, after: at(7, 6), settings: s, calendar: cal), at(7, 7))
        XCTAssertEqual(NotificationRouter.nextFire(.morning, after: at(7, 8), settings: s, calendar: cal), at(8, 7))
    }
}

final class AutomationRunTests: XCTestCase {
    func testFailuresAndStaleDataNeedAttention() {
        let now = Date()
        var r = AutomationRun(id: "bank", title: "Bank sync", staleAfter: 3 * 86_400)
        XCTAssertFalse(r.needsAttention(now: now))                 // never ran yet: nothing to report
        r.record(ok: true, at: now.addingTimeInterval(-4 * 86_400))
        XCTAssertTrue(r.isStale(now: now))
        r.record(ok: true, at: now)
        XCTAssertFalse(r.needsAttention(now: now))
        r.record(ok: false, note: "timed out", at: now)
        XCTAssertTrue(r.needsAttention(now: now))
        XCTAssertNotNil(r.lastOK)
    }
}
