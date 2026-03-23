# Add to Reminders — Design Spec

## Overview

A native macOS menu bar app (Swift/AppKit) that reads the clipboard (image or text), sends it to Gemini 2.0 Flash for parsing, and creates an Apple Reminder with the extracted title, date/time, and optional list assignment. Runs silently in the background with no dock icon.

## App Lifecycle & Menu Bar

- **LSUIElement app** — no dock icon, no main window
- `NSStatusItem` in the menu bar with an SF Symbol icon (e.g., bell or checklist)
- Dropdown menu contains:
  - Status text (e.g., "Ready" or "Last added: Buy groceries")
  - "Quit"
- Launches at login via Login Items (toggleable from menu)

## Global Hotkey & Clipboard Reading

- **Cmd+Shift+7** registered via `CGEvent` tap
- Requires Accessibility permission (prompted on first launch)
- On trigger, reads `NSPasteboard.general`:
  1. Check for image types first (`tiff`, `png`, `jpeg`) — extract as `NSImage`
  2. If no image, check for `string` type
  3. If clipboard is empty or has neither, post notification: "Nothing to process — copy an image or text first"
- Images are converted to JPEG data before sending to the API (smaller payload)

## Gemini API Call

- Plain `URLSession` POST to:
  `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent`
- API key passed as query parameter (`?key=...`), read from config file at launch
- **Image input:** base64-encoded JPEG sent as inline `image/jpeg` part alongside a text prompt
- **Text input:** sent as text-only prompt

### Prompt Design

The prompt instructs Gemini to return structured JSON:

```json
{
  "title": "Dentist appointment",
  "notes": "Dr. Smith, bring insurance card",
  "dueDate": "2026-03-25T14:00:00",
  "list": null
}
```

Fields:
- `title` (required) — short summary for the reminder
- `notes` (optional) — any extra detail from the content
- `dueDate` (optional) — ISO 8601 string, or `null` if no date/time can be determined
- `list` (optional) — name of a specific Reminders list if explicitly mentioned, otherwise `null`

The prompt includes the current date/time so Gemini can resolve relative references ("tomorrow", "next Thursday").

If the API call fails (network error, bad key, rate limit), a macOS notification shows the error.

## Creating the Reminder via EventKit

- `EKEventStore` to access Apple Reminders (prompts for Reminders permission on first launch)
- Creates an `EKReminder` with:
  - `title` from Gemini response
  - `notes` from Gemini response (if present)
  - `dueDateComponents` from parsed ISO 8601 date (if present), with an alarm at the due time
  - Assigned to the matching `EKCalendar` (list) if Gemini returned one and it exists, otherwise the default reminder list
- If the specified list name doesn't match any existing list, fall back to default and mention the fallback in the notification

### Success/Failure Notifications

- **Success:** "Added: Dentist appointment" or "Added: Dentist appointment (Mar 25, 2:00 PM)" if dated
- **Failure:** Notification with the error message

## Config File & First Launch

- Config file at `~/.add-to-reminders.conf`:
  ```
  GEMINI_API_KEY=your-key-here
  ```
- On launch, reads the config file. If missing or key absent, posts notification: "Add your Gemini API key to ~/.add-to-reminders.conf" and menu bar icon shows warning state
- No settings window — config file only
- First launch triggers two system permission prompts:
  1. **Accessibility** (for global hotkey via CGEvent tap)
  2. **Reminders** (for EventKit access)

## Project Structure

```
add-to-reminders/
├── AddToReminders/
│   ├── AppDelegate.swift          # App lifecycle, menu bar setup, login item toggle
│   ├── HotkeyManager.swift        # CGEvent tap registration, hotkey handling
│   ├── ClipboardReader.swift       # NSPasteboard reading (image or text)
│   ├── GeminiService.swift         # URLSession call, prompt construction, JSON parsing
│   ├── ReminderManager.swift       # EventKit: create reminders, list lookup
│   ├── NotificationManager.swift   # UNUserNotificationCenter helpers
│   ├── ConfigManager.swift         # Read ~/.add-to-reminders.conf
│   ├── main.swift                  # NSApplication setup (no storyboard)
│   └── Info.plist                  # LSUIElement, bundle ID, etc.
├── AddToReminders.xcodeproj/
└── README.md
```

## Data Flow

```
Cmd+Shift+7
    → HotkeyManager detects keypress
    → ClipboardReader reads NSPasteboard (image or text)
    → GeminiService sends content to Gemini 2.0 Flash
    → GeminiService parses JSON response
    → ReminderManager creates EKReminder (default list or specified list)
    → NotificationManager posts success/failure notification
```

## Technical Decisions

- **Pure AppKit** — no SwiftUI, no external dependencies
- **No confirmation UI** — fire and forget, fix in Reminders if needed
- **Gemini 2.0 Flash** — fast and cheap, sufficient for parsing screenshots/text
- **JPEG conversion** for images — reduces payload size vs raw TIFF from pasteboard
- **CGEvent tap** for hotkey — reliable, works globally, standard approach for background Mac utilities
- **EventKit** for Reminders — native framework, direct access, no AppleScript indirection
