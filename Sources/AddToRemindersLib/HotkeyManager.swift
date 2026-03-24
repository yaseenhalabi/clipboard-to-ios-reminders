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
        let trusted = AXIsProcessTrusted()
        NSLog("[HotkeyManager] AXIsProcessTrusted = \(trusted)")
        guard trusted else {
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
        NSLog("[HotkeyManager] Event tap created and enabled successfully")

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

        // Debug: log key events with Cmd+Shift held
        if activeModifiers == requiredModifiers {
            NSLog("[HotkeyManager] Cmd+Shift + keyCode=\(keyCode) (expecting 26 for '7')")
        }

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
