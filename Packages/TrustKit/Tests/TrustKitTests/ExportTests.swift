import XCTest
@testable import TrustKit

final class ExportTests: XCTestCase {
    func testCSVQuotesAndNeutralizesFormulas() {
        let csv = CSVWriter.write(header: ["a", "b"], rows: [["x, y", "say \"hi\""], ["=SUM(A1)", "line\nbreak"]])
        XCTAssertEqual(csv, "a,b\r\n\"x, y\",\"say \"\"hi\"\"\"\r\n'=SUM(A1),\"line\nbreak\"\r\n")
    }

    func testICSEscapesAndFolds() {
        let start = Date(timeIntervalSince1970: 1_796_000_000)
        let long = String(repeating: "Dentist, then pharmacy; ", count: 6)
        let ics = ICSWriter.write([ICSWriter.Event(uid: "e1", title: long, start: start, location: "Main St, Suite 2")],
                                  name: "Home agenda", now: start)
        XCTAssertTrue(ics.hasPrefix("BEGIN:VCALENDAR\r\n"))
        XCTAssertTrue(ics.contains("LOCATION:Main St\\, Suite 2\r\n"))
        XCTAssertTrue(ics.contains("DTSTART:"))
        for line in ics.components(separatedBy: "\r\n") { XCTAssertLessThanOrEqual(line.utf8.count, 75) }
        // Unfolding gives back the escaped summary.
        let unfolded = ics.replacingOccurrences(of: "\r\n ", with: "")
        XCTAssertTrue(unfolded.contains("SUMMARY:" + ICSWriter.text(long)))
    }

    func testAuditCSVRow() {
        let r = ActionRequest(kind: .send, action: "m", summary: "Text Mom", provenance: .external(source: "a text"))
        let e = AuditEntry(request: r, mode: .askFirst, decision: .declined)
        XCTAssertEqual(e.csvRow.count, AuditEntry.csvHeader.count)
        XCTAssertEqual(e.csvRow[4], "From a text")
    }
}
