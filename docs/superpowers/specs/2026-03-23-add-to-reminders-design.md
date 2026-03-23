# Add to Reminders — Design Spec

## Overview

A native macOS menu bar app (Swift/AppKit) that reads the clipboard (image or text), sends it to Gemini 2.0 Flash for parsing, and creates an Apple Reminder with the extracted title, date/time, and optional list assignment. Runs silently in the background with no dock icon.

**Minimum deployment target:** macOS 13 Ventura (required for `SMAppService` Login Items API).

## App Lifecycle & Menu Bar

- **LSUIElement app** — no dock icon, no main window
- `NSStatusItem` in the menu bar with an SF Symbol icon (e.g., bell or checklist)
- Dropdown menu contains:
  - Status text (e.g., "Ready" or "Last added: Buy groceries")
  - "Launch at Login" toggle (uses `SMAppService` on macOS 13+)
  - "Quit"

## Global Hotkey & Clipboard Reading

- **Cmd+Shift+7** registered via `CGEvent` tap
- Requires Accessibility permission (prompted on first launch). If permission is later revoked, check `AXIsProcessTrusted()` on each trigger attempt and show a menu bar warning + notification if untrusted.
- **Re-entrancy guard:** ignore hotkey presses while a request is already in-flight (prevents duplicate reminders from rapid presses)
- On trigger, reads `NSPasteboard.general`:
  1. Check for image types first (`tiff`, `png`, `jpeg`) — extract as `NSImage`
  2. If no image, check for `string` type
  3. If clipboard is empty or has neither, post notification: "Nothing to process — copy an image or text first"
- Images are converted to JPEG data (max 1920px on longest edge, ~0.8 compression quality) before sending to the API. This keeps payloads well under Gemini's 20 MB inline limit.

## Gemini API Call

- Plain `URLSession` POST to:
  `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent`
- API key passed as query parameter (`?key=...`), read from config file at launch
- **Image input:** base64-encoded JPEG sent as inline `image/jpeg` part alongside a text prompt
- **Text input:** sent as text-only prompt
- Set `responseMimeType: "application/json"` in the generation config to force structured JSON output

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

The prompt includes the current date/time and the user's local timezone (from `TimeZone.current`) so Gemini can resolve relative references ("tomorrow", "next Thursday"). All returned datetimes are treated as local time (no timezone offset in the ISO string).

**Error handling:**
- Network error, bad key, rate limit → notification with the error
- 200 OK but JSON is unparseable or missing `title` → notification: "Couldn't parse content — try again"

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

- Config file at `~/.add-to-reminders.conf`, one key per line, `KEY=value` format (no quoting, no comments):
  ```
  GEMINI_API_KEY=your-key-here
  ```
- On launch, reads the config file. If missing or key absent, posts notification: "Add your Gemini API key to ~/.add-to-reminders.conf" and menu bar icon shows warning state
- No settings window — config file only
- First launch triggers three system permission prompts:
  1. **Accessibility** (for global hotkey via CGEvent tap)
  2. **Reminders** (for EventKit access)
  3. **Notifications** (for `UNUserNotificationCenter` — request authorization on first launch)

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
│   ├── main.swift                  # Manual NSApplication.shared.run() setup (no storyboard, no @main)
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
