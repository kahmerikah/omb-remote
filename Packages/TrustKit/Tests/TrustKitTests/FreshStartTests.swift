import XCTest
@testable import TrustKit

final class FreshStartTests: XCTestCase {
    let cal = Calendar(identifier: .gregorian)
    func d(_ day: Int, _ month: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 10))! }

    func testReturningAfterThreeDays() {
        XCTAssertFalse(FreshStart.isReturning(lastActive: d(5), now: d(7), calendar: cal))
        XCTAssertTrue(FreshStart.isReturning(lastActive: d(4), now: d(7), calendar: cal))
        XCTAssertFalse(FreshStart.isReturning(lastActive: nil, now: d(7), calendar: cal))
    }

    func testOccasions() {
        XCTAssertNotNil(FreshStart.occasion(d(7), calendar: cal))             // Monday
        XCTAssertNotNil(FreshStart.occasion(d(1), calendar: cal))             // 1st
        XCTAssertNil(FreshStart.occasion(d(9), calendar: cal))                // Wednesday the 9th
        XCTAssertTrue(FreshStart.occasion(d(9), birthday: DateComponents(month: 12, day: 9), calendar: cal)!.contains("birthday"))
    }

    func testParksOnlyOverdueOpenItems() {
        let items = [
            CaptureItem(text: "late", kind: .task, due: d(2)),
            CaptureItem(text: "today", kind: .task, due: d(7)),
            CaptureItem(text: "undated", kind: .task),
            CaptureItem(text: "done late", kind: .task, status: .done, due: d(2)),
        ]
        let (out, n) = FreshStart.park(items, now: d(7), calendar: cal)
        XCTAssertEqual(n, 1)
        XCTAssertEqual(out.map(\.status), [.parked, .open, .open, .done])
    }
}
