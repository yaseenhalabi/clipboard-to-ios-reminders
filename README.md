# Add to Reminders

A lightweight macOS menu bar app that turns anything on your clipboard into Apple Reminders — instantly. Copy text or a screenshot, press a hotkey, and the app uses Google's Gemini AI to parse out reminder details (title, due date, notes, list) and creates them in the Reminders app for you.

## How It Works

1. Copy something to your clipboard — text, a screenshot of a schedule, a photo of a whiteboard, anything.
2. Press **Cmd + Shift + 7**.
3. Gemini reads the clipboard content, extracts one or more reminders, and creates them in Apple Reminders.
4. You get a macOS notification confirming what was added.

It handles images (screenshots, photos) and plain text. If the content contains multiple reminders, they're all created at once.

## Requirements

- macOS 13 (Ventura) or later
- Swift 5.9+ (included with Xcode 15+)
- A [Google Gemini API key](https://aistudio.google.com/apikey) (free tier works fine)

## Installation

### 1. Clone the repository

```bash
git clone https://github.com/yaseenhalabi/clipboard-to-ios-reminders.git
cd clipboard-to-ios-reminders
```

### 2. Get a Gemini API key

Go to [Google AI Studio](https://aistudio.google.com/apikey) and create an API key. The free tier is sufficient.

### 3. Create the config file

Create a file at `~/.add-to-reminders.conf` with your API key:

```bash
echo "GEMINI_API_KEY=your-api-key-here" > ~/.add-to-reminders.conf
```

Replace `your-api-key-here` with your actual key.

### 4. Build and install

```bash
make install
```

This compiles the app, bundles it into `AddToReminders.app`, and copies it to `/Applications`.

To just build without installing:

```bash
make bundle
```

The app bundle will be at `./AddToReminders.app` — you can double-click it or move it wherever you like.

### 5. Launch the app

Open it from `/Applications`, Spotlight, or the command line:

```bash
open /Applications/AddToReminders.app
```

A checklist icon will appear in your menu bar.

## Permissions

On first launch, macOS will prompt you for three permissions. All three are required:

### Accessibility

The app needs Accessibility access to listen for the global hotkey (Cmd + Shift + 7). macOS will show a prompt — click **Open System Settings** and enable the toggle for **Add to Reminders**.

If you miss the prompt: **System Settings > Privacy & Security > Accessibility** — find Add to Reminders and turn it on.

### Reminders

The app needs access to create reminders. Click **Allow** when prompted.

If you miss the prompt: **System Settings > Privacy & Security > Reminders** — enable Add to Reminders.

### Notifications

The app sends macOS notifications to confirm when reminders are created (or to report errors). Click **Allow** when prompted.

If you miss the prompt: **System Settings > Notifications > Add to Reminders** — enable notifications.

## Usage

| Action | How |
|---|---|
| **Create reminders** | Copy something, then press **Cmd + Shift + 7** |
| **Check status** | Click the checklist icon in the menu bar |
| **Launch at login** | Click the menu bar icon > **Launch at Login** |
| **Quit** | Click the menu bar icon > **Quit** (or Cmd + Q) |

### What you can copy

- **Text** — "Buy groceries tomorrow at 5pm", a pasted list of tasks, meeting notes
- **Screenshots** — a photo of a whiteboard, a screenshot of a class schedule, a calendar image
- **Any image** — the app sends it to Gemini for visual understanding

### Reminder lists

If your copied text mentions a specific Reminders list by name (e.g., "add to my Groceries list"), the app will try to match it. Otherwise, reminders go to your default list.

## Troubleshooting

**"No API key" notification on launch**
Create `~/.add-to-reminders.conf` with your Gemini key (see step 3 above).

**Hotkey not working**
Check that Accessibility is enabled: **System Settings > Privacy & Security > Accessibility**. If you just enabled it, you may need to quit and relaunch the app.

**"Nothing to process" notification**
Your clipboard is empty or contains unsupported content. Copy text or an image first.

**Reminders not appearing**
Check that Reminders permission is granted: **System Settings > Privacy & Security > Reminders**.

**Debug logs**
The app writes API response logs to `/tmp/add-to-reminders-debug.log` for troubleshooting parsing issues.

## Uninstall

```bash
rm -rf /Applications/AddToReminders.app
rm ~/.add-to-reminders.conf
```
