import AppKit
import Metal
import QuartzCore

/// The two display jobs Double Shot does for the Mac's own screen: extra brightness on XDR
/// screens, and turning the screen off while a monitor is plugged in.
///
/// Extra brightness: a 1 pixel, almost fully see-through window shows HDR content, which makes
/// macOS open up the XDR headroom. Then the backlight goes to 100% and the gamma table is scaled
/// past 1.0, so normal content uses some of that headroom. Measured against BetterDisplay
/// (23 Nov 2026): it does the same, backlight 100% and gamma 1 + 1.0965 per 100% above 100,
/// so its 160% is a gamma of 1.658. We use the same numbers. The panel never goes past what macOS allows it, and gamma
/// changes go away by themselves when the app quits or crashes.
///
/// Screen off: the Mac's screen mirrors the monitor with its backlight and picture at zero, so it
/// looks off and every window lives on the monitor. It is never really disconnected: with the
/// Mac's screen disconnected macOS has nowhere else to go when the HDMI cable comes out, keeps
/// the gone monitor as a ghost and the Mac stays dark (seen 23 Nov 2026). A mirrored screen keeps
/// macOS noticing the unplug in about a second, and then we light it back up.
@MainActor
final class BuiltInScreen {
    let prefs = Preferences.shared

    /// Fired when what the menu should show changed.
    var onChange: (() -> Void)?

    private(set) var isBoosting = false
    /// Why extra brightness is paused right now, for the menu. nil when it runs or is off.
    private(set) var pauseReason: String?

    private var trigger: EDRTrigger?
    let keys = BrightnessKeys()
    /// Extra brightness was on at the last look: turning it on pushes the backlight to 100% once.
    private var wasEnabled = false
    private var displaysAsleep = false
    private var timer: Timer?
    private var settleWork: DispatchWorkItem?

    /// The backlight level from before extra brightness pushed it to 100%, put back when it's turned off.
    private static let brightnessBeforeKey = "brightnessBeforeBoost"

    /// Older builds disconnected the screen; a leftover gets undone at launch.
    private static let disabledKey = "builtInDisabledByUs"
    /// Remembered while we hold the screen dark, so a crash can be undone at the next launch:
    /// the backlight level before, and whether the mirroring was ours.
    private static let darkKey = "builtInDarkByUs"
    /// The display layout we last acted on. Extra brightness itself makes macOS post screen
    /// change notes (the HDR headroom changes); reacting to those switched it off and on in a loop.
    private var layout = ""

    // MARK: - Life cycle

    func start() {
        // A previous run that crashed may have left the Mac's screen off
        if let id = UserDefaults.standard.object(forKey: Self.disabledKey) as? UInt32 {
            Self.setEnabled(true, display: id)
            UserDefaults.standard.removeObject(forKey: Self.disabledKey)
        }

        undoDark(unmirror: false)
        layout = Self.layoutSignature
        keys.handle = { [weak self] up in self?.brightnessKey(up: up) ?? false }

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displaysAsleep = true
                self?.update()
            }
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displaysAsleep = false
                self?.settle()
            }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settle() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Self.layoutSignature
                guard now != self.layout else { return }
                self.layout = now
                self.settle()
            }
        }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        // Night Shift, True Tone and color profile changes can reset the gamma table: put it back
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    /// Everything back to normal, called on quit.
    func shutdown() {
        timer?.invalidate()
        keys.stop()
        stopBoost()
        restoreBacklight()
        undoDark(unmirror: true)
    }

    /// Screens just changed (plugged, unplugged, woke, lid opened): wait for macOS to finish
    /// moving windows around, then look again. Acting in the middle of it can leave a dark screen.
    private func settle() {
        stopBoost()
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.update() }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    // MARK: - Deciding

    func update() {
        updateScreenOff()
        updateBoost()
    }

    private func updateScreenOff() {
        let monitor = Self.monitor
        let isDark = UserDefaults.standard.dictionary(forKey: Self.darkKey) != nil
        guard prefs.screenOffWithMonitor, let monitor, !SystemState.isLidClosed,
              let builtIn = Self.onlineBuiltIn else {
            if isDark {
                Log.display.notice("Lighting the Mac's screen back up")
                undoDark(unmirror: monitor != nil)
                onChange?()
            }
            return
        }
        if !isDark {
            Log.display.notice("A monitor is in, the Mac's screen goes dark")
            let mirroredByUs = CGDisplayMirrorsDisplay(builtIn) != monitor
            UserDefaults.standard.set([
                "display": builtIn,
                "backlight": Self.backlight(display: builtIn) ?? 0.5,
                "mirroredByUs": mirroredByUs,
            ], forKey: Self.darkKey)
            if mirroredByUs { Self.mirror(builtIn, of: monitor) }
            Self.setBacklight(0, display: builtIn)
            onChange?()
        }
        // Black picture on top of a zero backlight: the XDR's lowest backlight still glows a little.
        // Put back every tick, since color profile changes and our own boost reset reset it.
        if !Self.gammaIs(0, display: builtIn) {
            Self.setGamma(0, display: builtIn)
        }
    }

    /// Backlight and picture back, and the mirroring undone when it was ours and a monitor is still in.
    private func undoDark(unmirror: Bool) {
        if let old = UserDefaults.standard.object(forKey: Self.disabledKey) as? UInt32 {
            Self.setEnabled(true, display: old)
            UserDefaults.standard.removeObject(forKey: Self.disabledKey)
        }
        guard let dark = UserDefaults.standard.dictionary(forKey: Self.darkKey) else { return }
        UserDefaults.standard.removeObject(forKey: Self.darkKey)
        let display = (dark["display"] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        CGDisplayRestoreColorSyncSettings()
        if let level = (dark["backlight"] as? NSNumber)?.floatValue {
            Self.setBacklight(max(level, 0.1), display: display)
        }
        if unmirror, dark["mirroredByUs"] as? Bool == true, CGDisplayMirrorsDisplay(display) != kCGNullDirectDisplay {
            Self.mirror(display, of: kCGNullDirectDisplay)
        }
    }

    private func updateBoost() {
        let reason = prefs.extraBrightness ? boostBlocker : nil
        if reason != pauseReason {
            pauseReason = reason
            onChange?()
        }
        if prefs.extraBrightness, BrightnessKeys.hasPermission {
            keys.start()
        } else {
            keys.stop()
        }
        if !prefs.extraBrightness {
            wasEnabled = false
            restoreBacklight()
        }
        guard prefs.extraBrightness, reason == nil,
              let screen = Self.builtInScreen, let id = screen.displayID else {
            stopBoost()
            return
        }
        let factor = Self.gamma(forPercent: prefs.extraBrightnessLevel)
        if trigger?.screen != screen {
            trigger?.close()
            trigger = EDRTrigger(screen: screen)
        }
        if !Self.gammaIs(factor, display: id) {
            Self.setGamma(factor, display: id)
        }
        if !wasEnabled {
            wasEnabled = true
            // Like BetterDisplay: the boost sits on top of a full backlight. Only when it's turned
            // on: after that the brightness keys and the user own the backlight.
            if let current = Self.backlight(display: id), current < 0.999 {
                if UserDefaults.standard.object(forKey: Self.brightnessBeforeKey) == nil {
                    UserDefaults.standard.set(current, forKey: Self.brightnessBeforeKey)
                }
                Self.setBacklight(1, display: id)
            }
        }
        if !isBoosting {
            isBoosting = true
            Log.display.notice("Extra brightness on at \(self.prefs.extraBrightnessLevel)%")
            onChange?()
        }
    }

    /// nil when extra brightness can run.
    private var boostBlocker: String? {
        guard Self.supportsExtraBrightness else { return "Needs an XDR screen" }
        if displaysAsleep || SystemState.isLidClosed || Self.builtInScreen == nil { return "Paused, screen is off" }
        if prefs.heatGuard, ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
            return "Paused, your Mac is warm"
        }
        if prefs.batteryGuard, let battery = SystemState.battery, battery.isOnBattery,
           battery.percent <= prefs.batteryGuardPercent {
            return "Paused, battery is low"
        }
        return nil
    }

    private func stopBoost() {
        trigger?.close()
        trigger = nil
        guard isBoosting else { return }
        isBoosting = false
        // Puts back the color profile's own table on every display, as macOS had it
        CGDisplayRestoreColorSyncSettings()
        if let dark = UserDefaults.standard.dictionary(forKey: Self.darkKey),
           let display = (dark["display"] as? NSNumber)?.uint32Value {
            Self.setGamma(0, display: display)
        }
        Log.display.notice("Extra brightness off")
        onChange?()
    }

    // MARK: - Screens

    var isScreenHeldOff: Bool {
        UserDefaults.standard.dictionary(forKey: Self.darkKey) != nil
    }

    static var builtInScreen: NSScreen? {
        NSScreen.screens.first { $0.displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false }
    }

    /// Only XDR screens (14 and 16 inch MacBook Pro, Pro Display XDR) have headroom to give.
    #if DEBUG
    /// Set by Preview, to see the brightness row on a Mac without an XDR screen.
    static var pretendXDR = false
    #endif

    static var supportsExtraBrightness: Bool {
        #if DEBUG
        if pretendXDR { return true }
        #endif
        guard let screen = builtInScreen else {
            // Screen held off or lid closed: answer from what we saw last
            return UserDefaults.standard.bool(forKey: "builtInHasXDR")
        }
        let xdr = screen.maximumPotentialExtendedDynamicRangeColorComponentValue >= 2
        UserDefaults.standard.set(xdr, forKey: "builtInHasXDR")
        return xdr
    }

    private static var activeDisplays: [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return [] }
        return Array(displays.prefix(Int(count)))
    }

    private static var onlineDisplays: [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return [] }
        return Array(displays.prefix(Int(count)))
    }

    private static var onlineBuiltIn: CGDirectDisplayID? {
        onlineDisplays.first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// A plugged in monitor that shows its own picture (the one others mirror, if any).
    private static var monitor: CGDirectDisplayID? {
        activeDisplays.first { CGDisplayIsBuiltin($0) == 0 && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
    }

    /// Which displays are in and who mirrors whom. Not sizes or HDR headroom.
    private static var layoutSignature: String {
        onlineDisplays.map { "\($0)>\(CGDisplayMirrorsDisplay($0))" }.joined(separator: ",")
    }

    private static func mirror(_ display: CGDirectDisplayID, of master: CGDirectDisplayID) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return }
        guard CGConfigureDisplayMirrorOfDisplay(config, display, master) == .success else {
            CGCancelDisplayConfiguration(config)
            return
        }
        CGCompleteDisplayConfiguration(config, .forSession)
    }

    @discardableResult
    private static func setEnabled(_ enabled: Bool, display: CGDirectDisplayID) -> Bool {
        guard let configure = configureDisplayEnabled else {
            Log.display.error("CGSConfigureDisplayEnabled is missing on this macOS")
            return false
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        let result = configure(config, display, enabled)
        guard result == 0 else {
            CGCancelDisplayConfiguration(config)
            Log.display.error("Screen \(enabled ? "on" : "off") failed: \(result)")
            return false
        }
        return CGCompleteDisplayConfiguration(config, .forSession) == .success
    }

    private typealias ConfigureEnabled = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> Int32

    private static let configureDisplayEnabled: ConfigureEnabled? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(handle, "CGSConfigureDisplayEnabled") else { return nil }
        return unsafeBitCast(symbol, to: ConfigureEnabled.self)
    }()

    // MARK: - Keys

    /// Brightness keys while extra brightness runs: above a full backlight they move the boost in
    /// steps of 10%, below it they're left to macOS.
    private func brightnessKey(up: Bool) -> Bool {
        guard isBoosting, let id = Self.builtInScreen?.displayID else { return false }
        let range = Preferences.brightnessRange
        if up {
            guard (Self.backlight(display: id) ?? 0) >= 0.999 else { return false }
            prefs.extraBrightnessLevel = min(prefs.extraBrightnessLevel + 10, range.upperBound)
            return true
        }
        guard prefs.extraBrightnessLevel > range.lowerBound else { return false }
        prefs.extraBrightnessLevel = max(prefs.extraBrightnessLevel - 10, range.lowerBound)
        return true
    }

    // MARK: - Backlight

    private func restoreBacklight() {
        guard let before = UserDefaults.standard.object(forKey: Self.brightnessBeforeKey) as? Float else { return }
        UserDefaults.standard.removeObject(forKey: Self.brightnessBeforeKey)
        guard let id = Self.builtInScreen?.displayID else { return }
        Self.setBacklight(before, display: id)
    }

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static func backlight(display: CGDirectDisplayID) -> Float? {
        guard let symbol = dlsym(displayServices, "DisplayServicesGetBrightness") else { return nil }
        var value: Float = 0
        return unsafeBitCast(symbol, to: GetBrightness.self)(display, &value) == 0 ? value : nil
    }

    private static func setBacklight(_ value: Float, display: CGDirectDisplayID) {
        guard let symbol = dlsym(displayServices, "DisplayServicesSetBrightness") else { return }
        _ = unsafeBitCast(symbol, to: SetBrightness.self)(display, min(max(value, 0), 1))
    }

    // MARK: - Gamma

    /// BetterDisplay's curve: 160% is a gamma of 1.658.
    static func gamma(forPercent percent: Int) -> Float {
        1 + Float(percent - 100) / 100 * 1.0965
    }

    private static func setGamma(_ factor: Float, display: CGDirectDisplayID) {
        var table = (0..<256).map { Float($0) / 255 * factor }
        CGSetDisplayTransferByTable(display, 256, &table, &table, &table)
    }

    private static func gammaIs(_ factor: Float, display: CGDirectDisplayID) -> Bool {
        var red = [CGGammaValue](repeating: 0, count: 256), green = red, blue = red
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(display, 256, &red, &green, &blue, &count) == .success, count > 0 else { return false }
        return abs(red[Int(count) - 1] - factor) < 0.01
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// One nearly invisible HDR pixel in the corner. While it's on screen macOS keeps the XDR
/// headroom open, which is what lets the scaled gamma table go brighter than normal white.
@MainActor
private final class EDRTrigger {
    let screen: NSScreen
    private let window: NSWindow
    private let layer = CAMetalLayer()
    private let queue: MTLCommandQueue?

    init(screen: NSScreen) {
        self.screen = screen
        window = NSWindow(contentRect: NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 1, height: 1),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.sharingType = .none
        // Fully transparent windows are skipped by macOS and would not open the headroom
        window.alphaValue = 0.01

        let device = MTLCreateSystemDefaultDevice()
        queue = device?.makeCommandQueue()
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.wantsExtendedDynamicRangeContent = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        layer.isOpaque = false
        layer.drawableSize = CGSize(width: 1, height: 1)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        view.wantsLayer = true
        view.layer = layer
        window.contentView = view
        window.orderFrontRegardless()
        draw()
    }

    func draw() {
        guard let queue, let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 16, green: 16, blue: 16, alpha: 1)
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    func close() {
        window.orderOut(nil)
        window.close()
    }
}
