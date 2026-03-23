import XCTest
@testable import AddToRemindersLib

final class GeminiServiceTests: XCTestCase {
    func testParsesCompleteResponse() throws {
        let json = """
        {"title": "Dentist appointment", "notes": "Dr. Smith", "dueDate": "2026-03-25T14:00:00", "list": "Health"}
        """
        let result = try GeminiService.parseReminderJSON(json)
        XCTAssertEqual(result.title, "Dentist appointment")
        XCTAssertEqual(result.notes, "Dr. Smith")
        XCTAssertEqual(result.list, "Health")
        XCTAssertNotNil(result.dueDate)

        let calendar = Calendar.current
        XCTAssertEqual(calendar.component(.year, from: result.dueDate!), 2026)
        XCTAssertEqual(calendar.component(.month, from: result.dueDate!), 3)
        XCTAssertEqual(calendar.component(.day, from: result.dueDate!), 25)
        XCTAssertEqual(calendar.component(.hour, from: result.dueDate!), 14)
        XCTAssertEqual(calendar.component(.minute, from: result.dueDate!), 0)
    }

    func testParsesMinimalResponse() throws {
        let json = """
        {"title": "Buy groceries", "notes": null, "dueDate": null, "list": null}
        """
        let result = try GeminiService.parseReminderJSON(json)
        XCTAssertEqual(result.title, "Buy groceries")
        XCTAssertNil(result.notes)
        XCTAssertNil(result.dueDate)
        XCTAssertNil(result.list)
    }

    func testThrowsOnMissingTitle() {
        let json = """
        {"notes": "some notes", "dueDate": null, "list": null}
        """
        XCTAssertThrowsError(try GeminiService.parseReminderJSON(json))
    }

    func testThrowsOnInvalidJSON() {
        XCTAssertThrowsError(try GeminiService.parseReminderJSON("not json at all"))
    }

    func testParsesResponseWithMissingOptionalFields() throws {
        let json = """
        {"title": "Quick note"}
        """
        let result = try GeminiService.parseReminderJSON(json)
        XCTAssertEqual(result.title, "Quick note")
        XCTAssertNil(result.notes)
        XCTAssertNil(result.dueDate)
        XCTAssertNil(result.list)
    }
}
