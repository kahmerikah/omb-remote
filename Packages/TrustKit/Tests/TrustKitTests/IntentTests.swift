import XCTest
@testable import TrustKit

final class PhoneIntentTests: XCTestCase {
    let cal = Calendar.current

    func testAddToCalendarWithTime() throws {
        guard case let .calendarEvent(title, start, hasTime, minutes)? = PhoneIntent.parse("add dentist to my calendar tomorrow at 3pm") else {
            return XCTFail("not a calendar request")
        }
        XCTAssertEqual(title.lowercased(), "dentist")
        XCTAssertTrue(hasTime)
        XCTAssertTrue(cal.isDateInTomorrow(start))
        XCTAssertEqual(cal.component(.hour, from: start), 15)
        XCTAssertEqual(minutes, 60)
    }

    func testPutOnCalendarWithDuration() throws {
        guard case let .calendarEvent(title, _, hasTime, minutes)? = PhoneIntent.parse("Can you put haircut on my calendar tomorrow at 10am for 30 min?") else {
            return XCTFail("not a calendar request")
        }
        XCTAssertEqual(title.lowercased(), "haircut")
        XCTAssertTrue(hasTime)
        XCTAssertEqual(minutes, 30)
    }

    func testScheduleWithoutDateIsToday() throws {
        guard case let .calendarEvent(title, start, hasTime, _)? = PhoneIntent.parse("schedule car wash") else {
            return XCTFail("not a calendar request")
        }
        XCTAssertEqual(title.lowercased(), "car wash")
        XCTAssertFalse(hasTime)
        XCTAssertTrue(cal.isDateInToday(start))
    }

    func testTodo() {
        XCTAssertEqual(PhoneIntent.parse("add milk to my to-do list"), .todo(text: "milk"))
        XCTAssertEqual(PhoneIntent.parse("add call the plumber to my todo list"), .todo(text: "call the plumber"))
        XCTAssertEqual(PhoneIntent.parse("remind me to water the plants"), .todo(text: "water the plants"))
    }

    func testDeviceCommandsAndQuestionsAreNotIntercepted() {
        XCTAssertNil(PhoneIntent.parse("turn on the TV"))
        XCTAssertNil(PhoneIntent.parse("What's on right now?"))
        XCTAssertNil(PhoneIntent.parse("add a light to the living room scene"))
        XCTAssertNil(PhoneIntent.parse("what's on my calendar today?"))
    }
}
