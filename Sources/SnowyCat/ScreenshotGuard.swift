import AppKit
import ApplicationServices

/// Hides the snow a split second before a screenshot app (Shottr, the system tool…) sees its
/// shortcut. A keyboard event tap holds the matching key press, asks the main thread to hide
/// the overlays, waits for the screen to refresh, then lets the key through unchanged.
///
/// Needs Accessibility permission. Only key-down events are looked at; nothing is stored.
final class ScreenshotGuard {
    enum Kind { case instant, area }

    /// Called on the main thread. Must hide the snow synchronously.
    var onShortcut: (Kind) -> Void = { _ in }
    /// Escape pressed (an area screenshot was probably cancelled). Main thread.
    var onEscape: () -> Void = {}

    private struct Combo: Hashable { let keyCode: Int64; let mods: UInt64 }
    private static let modMask: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]

    private let lock = NSLock()
    private var combos: [Combo: Kind] = [:]
    private var enabled = false
    private var tap: CFMachPort?
    private var tapThread: Thread?
    private var permissionTimer: Timer?

    static var hasPermission: Bool { AXIsProcessTrusted() }

    /// Shows the system "allow Accessibility" prompt and opens the right Settings pane.
    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func configure(enabled: Bool, instantKeys: String, areaKeys: String) {
        var map: [Combo: Kind] = [:]
        for c in Self.parse(instantKeys) { map[c] = .instant }
        for c in Self.parse(areaKeys) { map[c] = .area }
        lock.lock()
        combos = map
        self.enabled = enabled
        lock.unlock()
        if enabled { startIfPossible() }
    }

    // MARK: Tap

    private func startIfPossible() {
        guard tap == nil else { return }
        guard Self.hasPermission else {
            // Permission can be granted while we run: check again every few seconds.
            if permissionTimer == nil {
                let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
                    guard let self, Self.hasPermission else { return }
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.startIfPossible()
                }
                t.tolerance = 1
                RunLoop.main.add(t, forMode: .common)
                permissionTimer = t
            }
            return
        }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: screenshotTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return }
        tap = port
        // Own thread, so a busy main thread never delays typing.
        let thread = Thread {
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "SnowyCat.screenshotGuard"
        thread.qualityOfService = .userInteractive
        thread.start()
        tapThread = thread
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let mods = event.flags.intersection(Self.modMask).rawValue
        lock.lock()
        let kind = enabled ? combos[Combo(keyCode: keyCode, mods: mods)] : nil
        let isEnabled = enabled
        lock.unlock()

        if isEnabled, keyCode == 53, mods == 0 {
            DispatchQueue.main.async { [weak self] in self?.onEscape() }
        }
        guard let kind, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
            return Unmanaged.passUnretained(event)
        }

        // Hide now, and hold the key until the screen no longer shows snow.
        let hidden = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { [weak self] in
            self?.onShortcut(kind)
            hidden.signal()
        }
        _ = hidden.wait(timeout: .now() + 0.25)
        usleep(60_000)   // a few display refreshes for the window server to recomposite
        return Unmanaged.passUnretained(event)
    }

    // MARK: Parsing "shift+cmd+1, ctrl+\"

    private static func parse(_ text: String) -> [Combo] {
        text.split(separator: ",").compactMap { entry in
            let raw = entry.trimmingCharacters(in: .whitespaces).lowercased()
            guard !raw.isEmpty else { return nil }
            // Split on "+", but allow "+" itself as the key ("cmd++").
            var parts = raw.split(separator: "+", omittingEmptySubsequences: true).map(String.init)
            if raw.hasSuffix("++") { parts.append("+") }
            guard let keyName = parts.popLast() else { return nil }
            var flags: CGEventFlags = []
            for p in parts {
                switch p.trimmingCharacters(in: .whitespaces) {
                case "cmd", "command", "⌘": flags.insert(.maskCommand)
                case "shift", "⇧": flags.insert(.maskShift)
                case "ctrl", "control", "⌃": flags.insert(.maskControl)
                case "opt", "option", "alt", "⌥": flags.insert(.maskAlternate)
                default: return nil
                }
            }
            guard let code = keyCodes[keyName.trimmingCharacters(in: .whitespaces)] else { return nil }
            return Combo(keyCode: code, mods: flags.rawValue)
        }
    }

    /// US-layout key codes (physical keys).
    private static let keyCodes: [String: Int64] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "esc": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
}

private func screenshotTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                                   refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<ScreenshotGuard>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
}
