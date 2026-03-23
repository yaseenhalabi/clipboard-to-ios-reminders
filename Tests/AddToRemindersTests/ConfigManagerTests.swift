import XCTest
@testable import AddToRemindersLib

final class ConfigManagerTests: XCTestCase {
    var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testParsesValidConfig() {
        let configPath = tempDir.appendingPathComponent(".add-to-reminders.conf").path
        try! "GEMINI_API_KEY=test-key-123".write(toFile: configPath, atomically: true, encoding: .utf8)

        let config = ConfigManager(configPath: configPath)
        XCTAssertEqual(config.geminiAPIKey, "test-key-123")
    }

    func testReturnNilForMissingFile() {
        let config = ConfigManager(configPath: "/nonexistent/path/.conf")
        XCTAssertNil(config.geminiAPIKey)
    }

    func testReturnNilForMissingKey() {
        let configPath = tempDir.appendingPathComponent(".add-to-reminders.conf").path
        try! "OTHER_KEY=value".write(toFile: configPath, atomically: true, encoding: .utf8)

        let config = ConfigManager(configPath: configPath)
        XCTAssertNil(config.geminiAPIKey)
    }

    func testHandlesWhitespaceAroundValue() {
        let configPath = tempDir.appendingPathComponent(".add-to-reminders.conf").path
        try! "GEMINI_API_KEY= test-key-456 ".write(toFile: configPath, atomically: true, encoding: .utf8)

        let config = ConfigManager(configPath: configPath)
        XCTAssertEqual(config.geminiAPIKey, "test-key-456")
    }

    func testHandlesMultipleLines() {
        let configPath = tempDir.appendingPathComponent(".add-to-reminders.conf").path
        try! "OTHER=foo\nGEMINI_API_KEY=my-key\nANOTHER=bar".write(toFile: configPath, atomically: true, encoding: .utf8)

        let config = ConfigManager(configPath: configPath)
        XCTAssertEqual(config.geminiAPIKey, "my-key")
    }
}
