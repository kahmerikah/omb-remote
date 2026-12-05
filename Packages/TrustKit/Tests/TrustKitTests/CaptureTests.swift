import XCTest
@testable import TrustKit

final class CaptureParserTests: XCTestCase {
    let cal = Calendar.current
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!   // Monday

    func testDurationIsPulledOut() {
        let r = CaptureParser.parse("Fix sink 2 hours", now: now)
        XCTAssertEqual(r.title, "Fix sink")
        XCTAssertEqual(r.durationMinutes, 120)
        XCTAssertEqual(CaptureParser.parse("Call bank 30 min", now: now).durationMinutes, 30)
        XCTAssertEqual(CaptureParser.parse("Taxes 1.5h", now: now).durationMinutes, 90)
    }

    func testPlainTextStaysAsIs() {
        let r = CaptureParser.parse("Buy milk", now: now)
        XCTAssertEqual(r.title, "Buy milk")
        XCTAssertNil(r.due)
        XCTAssertNil(r.durationMinutes)
    }

    func testTomorrowAtThree() throws {
        let r = CaptureParser.parse("dentist tomorrow at 3pm", now: Date())
        let due = try XCTUnwrap(r.due)
        XCTAssertTrue(r.hasTime)
        XCTAssertEqual(cal.component(.hour, from: due), 15)
        XCTAssertTrue(cal.isDateInTomorrow(due))
        XCTAssertEqual(r.title.lowercased(), "dentist")
    }

    func testBrainDumpSplitsLines() {
        XCTAssertEqual(CaptureParser.splitDump("- milk\n\n2) call mom\n• renew passport  \n"),
                       ["milk", "call mom", "renew passport"])
    }

    func testOverdue() {
        var c = CaptureItem(text: "x", kind: .task, due: cal.date(byAdding: .day, value: -2, to: now))
        XCTAssertTrue(c.isOverdue(asOf: now))
        c.status = .done
        XCTAssertFalse(c.isOverdue(asOf: now))
    }
}
