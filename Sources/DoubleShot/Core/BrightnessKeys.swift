import AppKit
@preconcurrency import ApplicationServices
@preconcurrency import CoreGraphics

/// While extra brightness is on, the keyboard's brightness keys keep going past 100%, like
/// BetterDisplay: up at a full backlight raises the boost, down lowers the boost before the
/// backlight. Every other key press goes on to macOS untouched.
///
/// Taking a key away from macOS needs an event tap, and that needs Accessibility permission.
@MainActor
final class BrightnessKeys {
    /// Asked on each brightness key press. Return true when the press was used up.
    var handle: ((_ up: Bool) -> Bool)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// A key whose press we took: its release is ours too.
    private var swallowedKey: Int?

    static var hasPermission: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt that sends the user to Privacy & Security > Accessibility.
    static func askPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil, Self.hasPermission else { return }
        // NX_SYSDEFINED: media and brightness keys arrive as system defined events
        let mask = CGEventMask(1 << 14)
        // At the HID level, ahead of every app's session tap: notch apps like Alcove take the
        // brightness keys at the session level for their own HUD, and we'd never see them.
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                let keys = Unmanaged<BrightnessKeys>.fromOpaque(info).takeUnretainedValue()
                return MainActor.assumeIsolated { keys.process(type: type, event: event) }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Log.display.error("Could not watch the brightness keys")
            return
        }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Log.display.notice("Watching the brightness keys")
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        swallowedKey = nil
    }

    private func process(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS turns a slow tap off; turn it straight back on
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let key = (ns.data1 & 0xFFFF0000) >> 16
        let isDown = (ns.data1 & 0xFF00) >> 8 == 0xA
        // NX_KEYTYPE_BRIGHTNESS_UP = 2, NX_KEYTYPE_BRIGHTNESS_DOWN = 3
        guard key == 2 || key == 3 else { return Unmanaged.passUnretained(event) }
        if !isDown {
            if swallowedKey == key {
                swallowedKey = nil
                return nil
            }
            return Unmanaged.passUnretained(event)
        }
        if handle?(key == 2) == true {
            swallowedKey = key
            return nil
        }
        return Unmanaged.passUnretained(event)
    }
}
