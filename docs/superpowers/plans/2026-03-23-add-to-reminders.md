# Add to Reminders — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS menu bar app that reads clipboard content (image or text), sends it to Gemini 2.0 Flash for parsing, and creates an Apple Reminder.

**Architecture:** Pure AppKit menu bar app (LSUIElement). Global hotkey triggers a pipeline: clipboard → Gemini API → EventKit reminder → notification. No windows, no dock icon. SPM executable wrapped in an .app bundle via Makefile.

**Tech Stack:** Swift 5.9+, AppKit, EventKit, UserNotifications, URLSession, CGEvent API. No external dependencies.

---

## File Structure

```
add-to-reminders/
├── Package.swift                              # SPM library + executable targets
├── Makefile                                   # Build + bundle into .app
├── Sources/
│   ├── AddToRemindersLib/                     # Library target (all logic, importable by tests)
│   │   ├── AppDelegate.swift                  # Menu bar, status item, wires all managers
│   │   ├── ConfigManager.swift                # Reads ~/.add-to-reminders.conf
│   │   ├── ClipboardReader.swift              # NSPasteboard → image Data or String
│   │   ├── GeminiService.swift                # URLSession POST, prompt, JSON parsing
│   │   ├── ReminderManager.swift              # EventKit: create reminders, list lookup
│   │   ├── NotificationManager.swift          # UNUserNotificationCenter helpers
│   │   └── HotkeyManager.swift               # CGEvent tap, re-entrancy guard
│   └── AddToReminders/                        # Thin executable target (just main.swift)
│       └── main.swift                         # NSApplication manual setup, no @main
├── Resources/
│   └── Info.plist                             # LSUIElement, usage descriptions
├── Tests/AddToRemindersTests/
│   ├── ConfigManagerTests.swift               # Config file parsing tests
│   └── GeminiServiceTests.swift               # JSON response parsing tests
└── docs/
```

> **Note on target split:** SPM executable targets with `main.swift` cannot be `@testable import`ed
> because top-level code runs at import time. All logic lives in the library target
> (`AddToRemindersLib`) so tests can import it. The executable target is a thin wrapper.

---

### Task 1: Project Scaffolding

**Files:**
- Create: `Package.swift`
- Create: `Sources/AddToReminders/main.swift`
- Create: `Sources/AddToRemindersLib/` (library target directory)
- Create: `Resources/Info.plist`
- Create: `Makefile`

- [ ] **Step 1: Create Package.swift**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AddToReminders",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "AddToRemindersLib",
            path: "Sources/AddToRemindersLib"
        ),
        .executableTarget(
            name: "AddToReminders",
            dependencies: ["AddToRemindersLib"],
            path: "Sources/AddToReminders"
        ),
        .testTarget(
            name: "AddToRemindersTests",
            dependencies: ["AddToRemindersLib"],
            path: "Tests/AddToRemindersTests"
        ),
    ]
)
```

- [ ] **Step 2: Create minimal main.swift**

```swift
import Cocoa
import AddToRemindersLib

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
```

- [ ] **Step 3: Create stub AppDelegate.swift**

Create in `Sources/AddToRemindersLib/AppDelegate.swift`. A minimal AppDelegate that just prints "App launched" so we can verify the build works:

```swift
import Cocoa

public class AppDelegate: NSObject, NSApplicationDelegate {
    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        print("AddToReminders launched")
    }
}
```

- [ ] **Step 4: Create Info.plist**

Create `Resources/Info.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.addtoreminders.app</string>
    <key>CFBundleName</key>
    <string>Add to Reminders</string>
    <key>CFBundleDisplayName</key>
    <string>Add to Reminders</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>AddToReminders</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSRemindersUsageDescription</key>
    <string>Add to Reminders needs access to create reminders from your clipboard content.</string>
</dict>
</plist>
```

- [ ] **Step 5: Create Makefile**

```makefile
APP_NAME = AddToReminders
BUILD_DIR = .build/release
APP_BUNDLE = $(APP_NAME).app

.PHONY: build bundle clean install

build:
	swift build -c release

bundle: build
	rm -rf $(APP_BUNDLE)
	mkdir -p $(APP_BUNDLE)/Contents/MacOS
	mkdir -p $(APP_BUNDLE)/Contents/Resources
	cp $(BUILD_DIR)/$(APP_NAME) $(APP_BUNDLE)/Contents/MacOS/
	cp Resources/Info.plist $(APP_BUNDLE)/Contents/
	codesign --force --sign - $(APP_BUNDLE)

clean:
	swift package clean
	rm -rf $(APP_BUNDLE)

install: bundle
	cp -r $(APP_BUNDLE) /Applications/
```

- [ ] **Step 6: Verify build compiles**

Run: `swift build`
Expected: Build succeeds with no errors.

- [ ] **Step 7: Commit**

```bash
git add Package.swift Sources/ Resources/ Makefile
git commit -m "feat: project scaffolding — SPM executable, Info.plist, Makefile"
```

---

### Task 2: ConfigManager

**Files:**
- Create: `Sources/AddToRemindersLib/ConfigManager.swift`
- Create: `Tests/AddToRemindersTests/ConfigManagerTests.swift`

- [ ] **Step 1: Write failing tests for ConfigManager**

```swift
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter ConfigManagerTests 2>&1 | tail -20`
Expected: Compilation error — `ConfigManager` not defined.

- [ ] **Step 3: Implement ConfigManager**

```swift
import Foundation

class ConfigManager {
    let geminiAPIKey: String?

    private static let defaultPath = NSString("~/.add-to-reminders.conf").expandingTildeInPath

    init(configPath: String? = nil) {
        let path = configPath ?? ConfigManager.defaultPath
        self.geminiAPIKey = ConfigManager.loadKey(from: path)
    }

    private static func loadKey(from path: String) -> String? {
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            return nil
        }
        for line in contents.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("GEMINI_API_KEY=") {
                let value = String(trimmed.dropFirst("GEMINI_API_KEY=".count))
                let cleaned = value.trimmingCharacters(in: .whitespaces)
                return cleaned.isEmpty ? nil : cleaned
            }
        }
        return nil
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter ConfigManagerTests 2>&1 | tail -20`
Expected: All 5 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/AddToRemindersLib/ConfigManager.swift Tests/
git commit -m "feat: ConfigManager — reads API key from config file"
```

---

### Task 3: NotificationManager

**Files:**
- Create: `Sources/AddToRemindersLib/NotificationManager.swift`

- [ ] **Step 1: Implement NotificationManager**

```swift
import UserNotifications

class NotificationManager {
    static let shared = NotificationManager()

    private init() {}

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error = error {
                print("Notification authorization error: \(error)")
            }
        }
    }

    func postNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("Failed to post notification: \(error)")
            }
        }
    }
}
```

- [ ] **Step 2: Verify build compiles**

Run: `swift build 2>&1 | tail -5`
Expected: Build succeeds.

- [ ] **Step 3: Commit**

```bash
git add Sources/AddToRemindersLib/NotificationManager.swift
git commit -m "feat: NotificationManager — UNUserNotificationCenter helpers"
```

---

### Task 4: ClipboardReader

**Files:**
- Create: `Sources/AddToRemindersLib/ClipboardReader.swift`

- [ ] **Step 1: Implement ClipboardReader**

```swift
import Cocoa

enum ClipboardContent {
    case image(Data)  // JPEG data, resized
    case text(String)
}

class ClipboardReader {
    /// Reads the general pasteboard and returns image (as JPEG data) or text.
    /// Returns nil if the clipboard is empty or has unsupported content.
    static func read() -> ClipboardContent? {
        let pasteboard = NSPasteboard.general

        // Check for image first
        if let image = NSImage(pasteboard: pasteboard) {
            if let jpegData = resizeAndCompress(image: image) {
                return .image(jpegData)
            }
        }

        // Fall back to text
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            return .text(text)
        }

        return nil
    }

    /// Resize image so longest edge is max 1920px, compress to JPEG at 0.8 quality.
    private static func resizeAndCompress(image: NSImage, maxDimension: CGFloat = 1920, quality: CGFloat = 0.8) -> Data? {
        var size = image.size
        let scale = min(maxDimension / size.width, maxDimension / size.height, 1.0)
        size = NSSize(width: size.width * scale, height: size.height * scale)

        let resized = NSImage(size: size)
        resized.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size),
                   from: NSRect(origin: .zero, size: image.size),
                   operation: .copy,
                   fraction: 1.0)
        resized.unlockFocus()

        guard let tiffData = resized.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }

        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}
```

- [ ] **Step 2: Verify build compiles**

Run: `swift build 2>&1 | tail -5`
Expected: Build succeeds.

- [ ] **Step 3: Commit**

```bash
git add Sources/AddToRemindersLib/ClipboardReader.swift
git commit -m "feat: ClipboardReader — reads images/text from pasteboard with JPEG resize"
```

---

### Task 5: GeminiService

**Files:**
- Create: `Sources/AddToRemindersLib/GeminiService.swift`
- Create: `Tests/AddToRemindersTests/GeminiServiceTests.swift`

- [ ] **Step 1: Write failing tests for GeminiService JSON parsing**

```swift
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --filter GeminiServiceTests 2>&1 | tail -20`
Expected: Compilation error — `GeminiService` not defined.

- [ ] **Step 3: Implement GeminiService**

```swift
import Foundation

struct ParsedReminder {
    let title: String
    let notes: String?
    let dueDate: Date?
    let list: String?
}

enum GeminiError: Error, LocalizedError {
    case missingAPIKey
    case networkError(String)
    case parseError(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No API key configured"
        case .networkError(let msg):
            return "Network error: \(msg)"
        case .parseError(let msg):
            return msg
        }
    }
}

class GeminiService {
    private let apiKey: String
    private let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent"

    init(apiKey: String) {
        self.apiKey = apiKey
    }

    /// Parse the JSON string returned by Gemini into a ParsedReminder.
    static func parseReminderJSON(_ jsonString: String) throws -> ParsedReminder {
        guard let data = jsonString.data(using: .utf8) else {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        let json: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw GeminiError.parseError("Couldn't parse content — try again")
            }
            json = parsed
        } catch {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        guard let title = json["title"] as? String, !title.isEmpty else {
            throw GeminiError.parseError("Couldn't parse content — try again")
        }

        let notes = json["notes"] as? String
        let list = json["list"] as? String

        var dueDate: Date? = nil
        if let dateString = json["dueDate"] as? String {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            formatter.timeZone = TimeZone.current
            dueDate = formatter.date(from: dateString)
        }

        return ParsedReminder(title: title, notes: notes, dueDate: dueDate, list: list)
    }

    /// Send clipboard content to Gemini and get a parsed reminder back.
    func parseClipboardContent(_ content: ClipboardContent, completion: @escaping (Result<ParsedReminder, Error>) -> Void) {
        let now = DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .short)
        let tz = TimeZone.current.identifier

        let systemPrompt = """
        You are a reminder extraction assistant. Analyze the provided content and extract reminder information.
        Return a JSON object with these fields:
        - "title": (required) a short summary for the reminder
        - "notes": (optional, null if none) any extra detail
        - "dueDate": (optional, null if none) ISO 8601 datetime as "YYYY-MM-DDTHH:MM:SS" with NO timezone offset
        - "list": (optional, null if none) a specific Reminders list name ONLY if the user explicitly mentions one

        Current date/time: \(now)
        User's timezone: \(tz)

        Return ONLY the JSON object, no other text.
        """

        var parts: [[String: Any]] = [
            ["text": systemPrompt]
        ]

        switch content {
        case .image(let jpegData):
            parts.append([
                "inline_data": [
                    "mime_type": "image/jpeg",
                    "data": jpegData.base64EncodedString()
                ]
            ])
            parts.append(["text": "Extract reminder information from this image."])
        case .text(let text):
            parts.append(["text": "Extract reminder information from this text:\n\n\(text)"])
        }

        let requestBody: [String: Any] = [
            "contents": [
                ["parts": parts]
            ],
            "generationConfig": [
                "responseMimeType": "application/json"
            ]
        ]

        guard let url = URL(string: "\(endpoint)?key=\(apiKey)") else {
            completion(.failure(GeminiError.networkError("Invalid URL")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        } catch {
            completion(.failure(GeminiError.networkError("Failed to encode request")))
            return
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(GeminiError.networkError(error.localizedDescription)))
                return
            }

            guard let data = data else {
                completion(.failure(GeminiError.networkError("No data received")))
                return
            }

            // Parse the Gemini API response envelope
            do {
                guard let responseJSON = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let candidates = responseJSON["candidates"] as? [[String: Any]],
                      let firstCandidate = candidates.first,
                      let candidateContent = firstCandidate["content"] as? [String: Any],
                      let responseParts = candidateContent["parts"] as? [[String: Any]],
                      let textPart = responseParts.first?["text"] as? String else {

                    // Check for error response from API
                    if let responseJSON = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let error = responseJSON["error"] as? [String: Any],
                       let message = error["message"] as? String {
                        completion(.failure(GeminiError.networkError(message)))
                        return
                    }

                    completion(.failure(GeminiError.parseError("Couldn't parse content — try again")))
                    return
                }

                let reminder = try GeminiService.parseReminderJSON(textPart)
                completion(.success(reminder))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `swift test --filter GeminiServiceTests 2>&1 | tail -20`
Expected: All 5 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/AddToRemindersLib/GeminiService.swift Tests/AddToRemindersTests/GeminiServiceTests.swift
git commit -m "feat: GeminiService — Gemini API integration with JSON parsing"
```

---

### Task 6: ReminderManager

**Files:**
- Create: `Sources/AddToRemindersLib/ReminderManager.swift`

- [ ] **Step 1: Implement ReminderManager**

```swift
import EventKit

class ReminderManager {
    private let eventStore = EKEventStore()

    /// Request access to Reminders. Call on app launch.
    func requestAccess(completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToReminders { granted, error in
                if let error = error {
                    print("Reminders access error: \(error)")
                }
                completion(granted)
            }
        } else {
            eventStore.requestAccess(to: .reminder) { granted, error in
                if let error = error {
                    print("Reminders access error: \(error)")
                }
                completion(granted)
            }
        }
    }

    /// Create a reminder from a ParsedReminder.
    /// Returns a formatted success message or throws on failure.
    func createReminder(from parsed: ParsedReminder) throws -> String {
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = parsed.title
        reminder.notes = parsed.notes

        // Find the target calendar (list)
        var usedFallback = false
        if let listName = parsed.list {
            let calendars = eventStore.calendars(for: .reminder)
            if let match = calendars.first(where: { $0.title.lowercased() == listName.lowercased() }) {
                reminder.calendar = match
            } else {
                reminder.calendar = eventStore.defaultCalendarForNewReminders()
                usedFallback = true
            }
        } else {
            reminder.calendar = eventStore.defaultCalendarForNewReminders()
        }

        // Set due date and alarm
        if let dueDate = parsed.dueDate {
            let calendar = Calendar.current
            reminder.dueDateComponents = calendar.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: dueDate
            )
            let alarm = EKAlarm(absoluteDate: dueDate)
            reminder.addAlarm(alarm)
        }

        try eventStore.save(reminder, commit: true)

        // Build success message
        var message = "Added: \(parsed.title)"
        if let dueDate = parsed.dueDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d, h:mm a"
            message += " (\(formatter.string(from: dueDate)))"
        }
        if usedFallback, let listName = parsed.list {
            message += " (list \"\(listName)\" not found, used default)"
        }
        return message
    }
}
```

- [ ] **Step 2: Verify build compiles**

Run: `swift build 2>&1 | tail -5`
Expected: Build succeeds.

- [ ] **Step 3: Commit**

```bash
git add Sources/AddToRemindersLib/ReminderManager.swift
git commit -m "feat: ReminderManager — EventKit reminder creation with list lookup"
```

---

### Task 7: HotkeyManager

**Files:**
- Create: `Sources/AddToRemindersLib/HotkeyManager.swift`

- [ ] **Step 1: Implement HotkeyManager**

```swift
import Cocoa

public class HotkeyManager {
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapCheckTimer: Timer?
    public var onHotkey: (() -> Void)?
    public var onTapDisabled: (() -> Void)?

    /// Whether a request is currently in-flight. Set by the caller.
    public var isProcessing = false

    public init() {}

    /// Start listening for Cmd+Shift+7 globally.
    /// Returns false if the event tap couldn't be created (no Accessibility permission).
    @discardableResult
    public func start() -> Bool {
        guard AXIsProcessTrusted() else {
            promptForAccessibility()
            return false
        }

        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, _, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()
                return manager.handleEvent(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            promptForAccessibility()
            return false
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        // Periodically check if the tap was disabled (e.g., Accessibility permission revoked)
        tapCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.checkTapStatus()
        }

        return true
    }

    public func stop() {
        tapCheckTimer?.invalidate()
        tapCheckTimer = nil
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func checkTapStatus() {
        guard let tap = eventTap else { return }
        if !CGEvent.tapIsEnabled(tap: tap) {
            // Try to re-enable; if Accessibility was revoked this will fail silently
            if AXIsProcessTrusted() {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                onTapDisabled?()
            }
        }
    }

    private func handleEvent(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        // Cmd+Shift+7: keyCode 26 is "7" on US keyboard
        let flags = event.flags
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)

        // Check for exactly Cmd+Shift (mask out irrelevant bits like caps lock)
        let modifierMask: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]
        let requiredModifiers: CGEventFlags = [.maskCommand, .maskShift]
        let activeModifiers = flags.intersection(modifierMask)

        if keyCode == 26 && activeModifiers == requiredModifiers {
            if !isProcessing {
                DispatchQueue.main.async { [weak self] in
                    self?.onHotkey?()
                }
            }
            return nil  // Consume the event
        }

        return Unmanaged.passUnretained(event)
    }

    private func promptForAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }
}
```

- [ ] **Step 2: Verify build compiles**

Run: `swift build 2>&1 | tail -5`
Expected: Build succeeds.

- [ ] **Step 3: Commit**

```bash
git add Sources/AddToRemindersLib/HotkeyManager.swift
git commit -m "feat: HotkeyManager — CGEvent tap for Cmd+Shift+7 with re-entrancy guard"
```

---

### Task 8: AppDelegate — Wire Everything Together

**Files:**
- Modify: `Sources/AddToRemindersLib/AppDelegate.swift`

- [ ] **Step 1: Implement full AppDelegate**

Replace the stub AppDelegate with the full implementation. Note: permissions are requested **first**, before setting up the Gemini service (which may post a notification about a missing API key).

```swift
import Cocoa
import ServiceManagement

public class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenuItem: NSMenuItem!
    private let configManager = ConfigManager()
    private let hotkeyManager = HotkeyManager()
    private let reminderManager = ReminderManager()
    private var geminiService: GeminiService?

    private var lastStatus = "Ready"

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        requestPermissions()
        setupGeminiService()
        setupHotkey()
    }

    // MARK: - Setup

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Add to Reminders")
        }

        let menu = NSMenu()

        statusMenuItem = NSMenuItem(title: lastStatus, action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        menu.addItem(NSMenuItem.separator())

        let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLoginItem(_:)), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = isLoginItemEnabled() ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func requestPermissions() {
        // Request notification authorization FIRST, before any code path that posts notifications
        NotificationManager.shared.requestAuthorization()
        reminderManager.requestAccess { granted in
            if !granted {
                DispatchQueue.main.async {
                    self.updateStatus("⚠ No Reminders access")
                }
            }
        }
    }

    private func setupGeminiService() {
        if let key = configManager.geminiAPIKey {
            geminiService = GeminiService(apiKey: key)
            updateStatus("Ready")
        } else {
            geminiService = nil
            updateStatus("⚠ No API key")
            NotificationManager.shared.postNotification(
                title: "Add to Reminders",
                body: "Add your Gemini API key to ~/.add-to-reminders.conf"
            )
        }
    }

    private func setupHotkey() {
        hotkeyManager.onHotkey = { [weak self] in
            self?.handleHotkey()
        }
        hotkeyManager.onTapDisabled = { [weak self] in
            DispatchQueue.main.async {
                self?.updateStatus("⚠ Accessibility revoked")
                NotificationManager.shared.postNotification(
                    title: "Add to Reminders",
                    body: "Accessibility permission was revoked. Re-enable it in System Settings > Privacy & Security > Accessibility."
                )
            }
        }
        hotkeyManager.start()
    }

    // MARK: - Hotkey Handler

    private func handleHotkey() {
        guard let service = geminiService else {
            NotificationManager.shared.postNotification(
                title: "Add to Reminders",
                body: "No API key configured. Add it to ~/.add-to-reminders.conf"
            )
            return
        }

        guard !hotkeyManager.isProcessing else { return }

        guard let content = ClipboardReader.read() else {
            NotificationManager.shared.postNotification(
                title: "Add to Reminders",
                body: "Nothing to process — copy an image or text first"
            )
            return
        }

        hotkeyManager.isProcessing = true
        updateStatus("Processing...")

        service.parseClipboardContent(content) { [weak self] result in
            DispatchQueue.main.async {
                self?.hotkeyManager.isProcessing = false
                switch result {
                case .success(let parsed):
                    self?.createReminder(from: parsed)
                case .failure(let error):
                    self?.updateStatus("Error")
                    NotificationManager.shared.postNotification(
                        title: "Add to Reminders — Error",
                        body: error.localizedDescription
                    )
                }
            }
        }
    }

    private func createReminder(from parsed: ParsedReminder) {
        do {
            let message = try reminderManager.createReminder(from: parsed)
            updateStatus("Last: \(parsed.title)")
            NotificationManager.shared.postNotification(
                title: "Add to Reminders",
                body: message
            )
        } catch {
            updateStatus("Error")
            NotificationManager.shared.postNotification(
                title: "Add to Reminders — Error",
                body: "Failed to create reminder: \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Menu Actions

    @objc private func toggleLoginItem(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        do {
            if sender.state == .on {
                try service.unregister()
                sender.state = .off
            } else {
                try service.register()
                sender.state = .on
            }
        } catch {
            print("Login item toggle failed: \(error)")
        }
    }

    private func isLoginItemEnabled() -> Bool {
        return SMAppService.mainApp.status == .enabled
    }

    @objc private func quit() {
        hotkeyManager.stop()
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Helpers

    private func updateStatus(_ text: String) {
        lastStatus = text
        statusMenuItem?.title = text
    }
}
```

- [ ] **Step 2: Verify build compiles**

Run: `swift build 2>&1 | tail -5`
Expected: Build succeeds.

- [ ] **Step 3: Commit**

```bash
git add Sources/AddToRemindersLib/AppDelegate.swift
git commit -m "feat: AppDelegate — menu bar, hotkey wiring, full data flow"
```

---

### Task 9: Build, Bundle & Manual Testing

**Files:**
- No new files

- [ ] **Step 1: Run all tests**

Run: `swift test 2>&1 | tail -20`
Expected: All tests pass (ConfigManagerTests + GeminiServiceTests).

- [ ] **Step 2: Build the .app bundle**

Run: `make bundle 2>&1`
Expected: `AddToReminders.app` is created in the project root with the binary and Info.plist inside.

- [ ] **Step 3: Verify the bundle structure**

Run: `ls -la AddToReminders.app/Contents/ && ls -la AddToReminders.app/Contents/MacOS/`
Expected: `Info.plist` in Contents, `AddToReminders` binary in MacOS.

- [ ] **Step 4: Create test config file**

Run: `echo "GEMINI_API_KEY=your-key-here" > ~/.add-to-reminders.conf`
(Replace `your-key-here` with an actual Gemini API key for real testing.)

- [ ] **Step 5: Launch the app and test manually**

Run: `open AddToReminders.app`

Test checklist:
1. Menu bar icon appears (checklist symbol)
2. Clicking icon shows dropdown with status, "Launch at Login", and "Quit"
3. Copy some text to clipboard (e.g., "Dentist appointment tomorrow at 2pm")
4. Press Cmd+Shift+7
5. Notification appears with the created reminder details
6. Check Apple Reminders — the reminder should be there
7. Copy a screenshot to clipboard (Cmd+Ctrl+Shift+4), press Cmd+Shift+7, verify it works with images
8. Quit the app from the menu bar

- [ ] **Step 6: Commit any fixes from manual testing**

```bash
git add -A
git commit -m "fix: adjustments from manual testing"
```
(Only if changes were needed.)

- [ ] **Step 7: Final commit — install to Applications**

Run: `make install`
Expected: `AddToReminders.app` copied to `/Applications/`.

```bash
git add -A
git commit -m "chore: finalize build and bundle"
```
