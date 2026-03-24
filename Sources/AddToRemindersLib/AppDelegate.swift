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
        NSLog("[AppDelegate] handleHotkey called")
        guard let service = geminiService else {
            NSLog("[AppDelegate] No geminiService — missing API key")
            NotificationManager.shared.postNotification(
                title: "Add to Reminders",
                body: "No API key configured. Add it to ~/.add-to-reminders.conf"
            )
            return
        }

        guard !hotkeyManager.isProcessing else {
            NSLog("[AppDelegate] Skipped — still processing previous request")
            return
        }

        guard let content = ClipboardReader.read() else {
            NSLog("[AppDelegate] Clipboard empty")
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
                case .success(let reminders):
                    self?.createReminders(from: reminders)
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

    private func createReminders(from reminders: [ParsedReminder]) {
        var created: [String] = []
        var errors: [String] = []

        for parsed in reminders {
            do {
                _ = try reminderManager.createReminder(from: parsed)
                created.append(parsed.title)
            } catch {
                errors.append("\(parsed.title): \(error.localizedDescription)")
            }
        }

        if !created.isEmpty {
            let title = created.count == 1
                ? "Added 1 reminder"
                : "Added \(created.count) reminders"
            let body = created.joined(separator: "\n")
            updateStatus("Last: \(created.count) reminder\(created.count == 1 ? "" : "s")")
            NotificationManager.shared.postNotification(title: title, body: body)
        }

        if !errors.isEmpty {
            updateStatus("Error")
            NotificationManager.shared.postNotification(
                title: "Add to Reminders — \(errors.count) failed",
                body: errors.joined(separator: "\n")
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
