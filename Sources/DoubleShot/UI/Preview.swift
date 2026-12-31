#if DEBUG
import AppKit
import SwiftUI

/// Shows one window for a screenshot: DS_PREVIEW picks it, DS_STATE the state, DS_LOOK light or dark.
/// Prints the window number, so `screencapture -l` can take just that window.
@MainActor
enum Preview {
    /// The SwiftUI half of DS_FRONT.
    struct Front: ViewModifier {
        func body(content: Content) -> some View {
            if ProcessInfo.processInfo.environment["DS_FRONT"] != "1" {
                content
            } else if #available(macOS 15, *) {
                content.environment(\.controlActiveState, .key).environment(\.appearsActive, true)
            } else {
                content.environment(\.controlActiveState, .key)
            }
        }
    }

    private static var kept: [Any] = []
    private static var region = ""

    static func run(_ scene: String) -> Never {
        setlinebuf(stdout)
        let env = ProcessInfo.processInfo.environment
        let engine = AwakeEngine()
        engine.pretend(env["DS_STATE"] ?? "on")
        if let level = env["DS_LEVEL"].flatMap({ Int($0) }) { engine.prefs.extraBrightnessLevel = level }
        if let bright = env["DS_BRIGHT"] { engine.prefs.extraBrightness = bright == "1"; BuiltInScreen.pretendXDR = bright != "0" }
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: env["DS_LOOK"] == "light" ? .aqua : .darkAqua)
        if let icon = env["DS_ICON"].flatMap({ NSImage(contentsOfFile: $0) }) { NSApp.applicationIconImage = icon }
        NSApp.finishLaunching()
        // DS_FRONT=1 draws windows as the front one, without taking the keyboard from anyone
        if env["DS_FRONT"] == "1" {
            for (owner, name): (AnyClass, String) in [(NSWindow.self, "isKeyWindow"), (NSWindow.self, "isMainWindow"), (NSWindow.self, "_hasActiveAppearance"), (NSWindow.self, "_hasKeyAppearance"),
                                  (NSWindow.self, "_hasMainAppearance"), (NSApplication.self, "isActive")] {
                guard let method = class_getInstanceMethod(owner, NSSelectorFromString(name)) else { continue }
                method_setImplementation(method, imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool))
            }
        }

        if env["DS_NEW"] == "1" { engine.updates.pretendNew() }

        let window: NSWindow
        if scene == "panel" {
            let panel = PanelController(engine: engine, screen: BuiltInScreen()) { print("settings opened: \($0.rawValue)") }
            let top = NSScreen.screens[0].visibleFrame
            window = panel.showForPreview(at: NSPoint(x: top.minX + 300, y: top.maxY - 40))
            kept.append(panel)
            test(window, engine)
        } else if scene == "welcome" {
            let welcome = WelcomeWindowController(engine: engine) { _ in }
            welcome.show()
            kept.append(welcome)
            window = welcome.window!
        } else {
            let settings = SettingsWindowController(engine: engine)
            settings.show(SettingsTab(rawValue: scene) ?? .general)
            kept.append(settings)
            window = settings.window!
        }
        // Glass needs something real behind it: the desktop picture, under our window only
        if let file = env["DS_BACKDROP"], let image = NSImage(contentsOfFile: file) {
            let area = window.frame.insetBy(dx: -76, dy: -60)
            let back = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
            let view = NSView(frame: NSRect(origin: .zero, size: area.size))
            view.wantsLayer = true
            view.layer?.contents = image
            view.layer?.contentsGravity = .resizeAspectFill
            back.contentView = view
            back.level = .floating
            back.orderFront(nil)
            window.level = .popUpMenu
            window.makeKeyAndOrderFront(nil)
            kept.append(back)
            let top = NSScreen.screens[0].frame.maxY
            region = "\(Int(area.minX)),\(Int(top - area.maxY)),\(Int(area.width)),\(Int(area.height))"
        }
        // DS_QUIET leaves the app in the background
        if env["DS_QUIET"] != "1" { NSApp.activate(ignoringOtherApps: true) }
        window.makeKeyAndOrderFront(nil)
        if env["DS_FRONT"] == "1" { window.becomeKey(); window.becomeMain() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            print("\(window.windowNumber) \(region)")
            fflush(stdout)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Double(env["DS_STAY"] ?? "") ?? 15)) { exit(0) }
        NSApp.run()
        exit(0)
    }

    /// DS_WATCH=1 prints every change. DS_CLICKS="150,80 40,200>200,200" presses, or drags between, points of
    /// the panel (from its top left) inside this app only, so the real mouse stays free. DS_REC=folder saves
    /// what the panel draws as pictures, DS_SCALE pixels per point.
    private static func test(_ window: NSWindow, _ engine: AwakeEngine) {
        let env = ProcessInfo.processInfo.environment
        func every(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
            RunLoop.main.add(Timer(timeInterval: seconds, repeats: true) { _ in MainActor.assumeIsolated { work() } }, forMode: .common)
        }
        if env["DS_WATCH"] == "1" {
            var last = ""
            every(0.05) {
                let words = StatusWords(engine: engine), prefs = engine.prefs
                let line = "\(words.title) | \(words.detail) | screen off \(prefs.screenOffWithMonitor) | lid \(prefs.lidClosed) | agents \(prefs.agentMode) | bright \(prefs.extraBrightness) \(prefs.extraBrightnessLevel)"
                if line != last { print("  \(line)"); last = line }
            }
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated {
                guard let menu = object as? NSMenu else { return }
                print("  menu: \(menu.items.map(\.title))")
                menu.cancelTracking()
            }
        }
        for (index, click) in (env["DS_CLICKS"] ?? "").split(separator: " ").enumerated() {
            let ends = click.split(separator: ">").map { $0.split(separator: ",").compactMap { Double($0) } }
            let from = ends[0], to = ends[ends.count - 1], steps = ends.count > 1 ? 12 : 0
            func send(_ type: NSEvent.EventType, _ share: Double) {
                let margin = 44.0
                let point = NSPoint(x: margin + from[0] + (to[0] - from[0]) * share,
                                    y: window.frame.height - margin - from[1] - (to[1] - from[1]) * share)
                window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: index, clickCount: 1, pressure: 1)!)
            }
            let start = 1.2 + Double(index) * (Double(env["DS_GAP"] ?? "") ?? 0.8)
            DispatchQueue.main.asyncAfter(deadline: .now() + start) { print("press \(click)"); send(.leftMouseDown, 0) }
            for step in 0..<steps {
                DispatchQueue.main.asyncAfter(deadline: .now() + start + 0.05 + Double(step) * 0.04) { send(.leftMouseDragged, Double(step + 1) / Double(steps)) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + start + 0.12 + Double(steps) * 0.04) { send(.leftMouseUp, 1) }
        }
        if let folder = env["DS_REC"], let view = window.contentView {
            // Named by the milliseconds since the start
            let began = ProcessInfo.processInfo.systemUptime
            every(1 / 60) {
                let time = Int((ProcessInfo.processInfo.systemUptime - began) * 1000)
                let size = view.bounds.size, scale = Double(env["DS_SCALE"] ?? "") ?? 2
                guard let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                picture.size = size
                view.cacheDisplay(in: view.bounds, to: picture)
                nonisolated(unsafe) let done = picture
                DispatchQueue.global(qos: .userInitiated).async {
                    try? done.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(String(format: "%06d", time)).png"))
                }
            }
        }
    }
}
#endif
