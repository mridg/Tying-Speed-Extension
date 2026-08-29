import Foundation
import CoreGraphics
import IOKit.hid
import ApplicationServices
import os.log

/// Watches global key-down events through a listen-only CGEventTap and reports
/// each press as a `KeyKind` plus a timestamp. It deliberately never inspects
/// the character produced (`.keyboardEventUnicodeString` is never read), so no
/// record of *what* was typed can exist.
final class KeystrokeMonitor {

    /// Called for every counted keystroke. Invoked on the tap's background thread.
    var onEvent: ((KeyKind, Date) -> Void)?

    /// True once `CGEvent.tapCreate` has handed us a port in the current session.
    private(set) var tapCreated = false
    /// True once we have actually received at least one key event — the only
    /// fully reliable proof that Input Monitoring is working for this build.
    private(set) var hasSeenEvent = false
    private(set) var isRunning = false

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var runLoopRef: CFRunLoop?
    private var thread: Thread?
    private let log = Logger(subsystem: "com.typespeed.TypeSpeed", category: "monitor")

    // MARK: Permission (Input Monitoring)

    enum Access { case granted, denied, unknown }

    func accessStatus() -> Access {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: return .granted
        case kIOHIDAccessTypeDenied: return .denied
        default: return .unknown
        }
    }

    /// Triggers the one-time system "Input Monitoring" prompt if status is unknown.
    @discardableResult
    func requestAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// Some macOS builds also gate keyboard taps behind Accessibility. Prompting
    /// for it too is harmless and closes a common "granted but nothing happens"
    /// gap.
    func requestAccessibilityIfNeeded() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let t = Thread { [weak self] in self?.runLoop() }
        t.name = "com.typespeed.KeystrokeTap"
        t.qualityOfService = .userInitiated
        thread = t
        t.start()
    }

    func stop() {
        guard isRunning else { return }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let loop = runLoopRef {
            if let source = runLoopSource {
                CFRunLoopRemoveSource(loop, source, .commonModes)
            }
            CFRunLoopStop(loop)
        }
        tap = nil
        runLoopSource = nil
        runLoopRef = nil
        thread = nil
        isRunning = false
        tapCreated = false
    }

    /// Tear the tap down and build it again. Cheap, and the reliable way to pick
    /// up an Input Monitoring grant that arrived after launch without forcing the
    /// user to relaunch the whole app.
    func restart() {
        stop()
        start()
    }

    private func runLoop() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: keystrokeTapCallback,
            userInfo: refcon
        ) else {
            log.error("Failed to create event tap — Input Monitoring not granted for this build")
            tapCreated = false
            isRunning = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let loop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(loop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.tap = tap
        self.runLoopSource = source
        self.runLoopRef = loop
        self.tapCreated = true
        log.info("Keystroke monitor tap created")

        CFRunLoopRun()

        log.info("Keystroke monitor run loop exited")
    }

    // MARK: Event handling

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        // The system disables a tap if the callback is ever too slow, or on a
        // user-input burst. Re-enable and move on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard type == .keyDown else { return }

        hasSeenEvent = true

        // Ignore auto-repeat (holding a key down should not inflate speed).
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }

        // Ignore command/control chords — those are shortcuts, not typing.
        let flags = event.flags
        if flags.contains(.maskCommand) || flags.contains(.maskControl) { return }

        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard let kind = KeyCodes.classify(Int(code)) else { return }
        onEvent?(kind, Date())
    }
}

private func keystrokeTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let refcon {
        let monitor = Unmanaged<KeystrokeMonitor>.fromOpaque(refcon).takeUnretainedValue()
        monitor.handle(type: type, event: event)
    }
    // Listen-only: always pass the event through untouched.
    return Unmanaged.passUnretained(event)
}

/// Maps hardware key codes to a coarse bucket. Anything not listed and not a
/// known navigation/function key is treated as a character.
enum KeyCodes {
    private static let wordBreak: Set<Int> = [49 /*space*/, 36 /*return*/, 76 /*keypad enter*/, 48 /*tab*/]
    private static let deletes: Set<Int> = [51 /*delete*/, 117 /*forward delete*/]
    private static let ignored: Set<Int> = [
        53,  // escape
        57,  // caps lock
        123, 124, 125, 126,            // arrow keys
        115, 116, 119, 121,            // home, page up, end, page down
        114,                           // help / insert
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, // F1–F12
        105, 107, 113,                 // F13–F15
        106, 64, 79, 80,               // F16–F19
        110,                           // application / menu key
        145, 144, 160, 131,            // brightness / illumination
        63,                            // fn
    ]

    static func classify(_ code: Int) -> KeyKind? {
        if wordBreak.contains(code) { return .wordBreak }
        if deletes.contains(code) { return .delete }
        if ignored.contains(code) { return nil }
        return .character
    }
}
