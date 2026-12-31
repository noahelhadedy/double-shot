import AppKit
import SwiftUI

/// The panel's own surface. The window's shadow would follow the clear corners badly, so the shadow
/// is ours, in a clear margin around it.
private struct PanelSurface: ViewModifier {
    static let margin: CGFloat = 44
    private let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(Theme.panel)
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                    .shadow(color: .black.opacity(0.18), radius: 18, y: 12)
            }
            .overlay { shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5).allowsHitTesting(false) }
            .padding(Self.margin)
    }
}

/// A borderless panel that drops down from the menu bar, closes on any outside click or Esc.
@MainActor
final class PanelController {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private let panel: Panel
    private let engine: AwakeEngine
    private let screen: BuiltInScreen
    private let openSettings: (SettingsTab) -> Void
    private var outsideClickMonitor: Any?
    private var insideClickMonitor: Any?
    private var escMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private weak var button: NSStatusBarButton?
    private var anchor: NSRect = .zero
    private var resizeObserver: NSObjectProtocol?

    var isShown: Bool { panel.isVisible }

    init(engine: AwakeEngine, screen: BuiltInScreen, openSettings: @escaping (SettingsTab) -> Void) {
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .utilityWindow

        self.engine = engine
        self.screen = screen
        self.openSettings = openSettings

        // Content grows and shrinks (agents come and go): keep the top edge under the menu bar
        resizeObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeUnderAnchor() }
        }
    }

    func toggle(below button: NSStatusBarButton) {
        isShown ? close() : show(below: button)
    }

    func show(below button: NSStatusBarButton) {
        guard !isShown, let buttonWindow = button.window else { return }
        self.button = button
        anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        // The content only exists while the panel is open, so its animations never run in the background
        putContent()
        placeUnderAnchor()
        button.highlight(true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        dropFocus()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        // Clicks in our own windows (Settings, Welcome) close it too, except the cup that toggles it
        insideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window !== self.panel, event.window !== self.button?.window else { return }
                self.close()
            }
            return event
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.close() }
            return nil
        }
    }

    func close() {
        guard isShown else { return }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let insideClickMonitor { NSEvent.removeMonitor(insideClickMonitor) }
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        outsideClickMonitor = nil
        insideClickMonitor = nil
        escMonitor = nil
        spaceObserver = nil
        button?.highlight(false)
        panel.orderOut(nil)
        panel.contentViewController = nil
    }

    /// Sized before it's on screen, so it never opens at one size and jumps to another.
    private func putContent() {
        let content = makeContent()
        panel.contentViewController = content
        panel.setContentSize(content.view.fittingSize)
    }

    /// With keyboard navigation on, the first switch would open with a focus ring. Tab still starts it.
    private func dropFocus() {
        panel.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self] in self?.panel.makeFirstResponder(nil) }
    }

    private func makeContent() -> NSViewController {
        let root = PanelView(engine: engine,
                             brightnessPause: { [weak screen] in screen?.pauseReason },
                             openSettings: { [weak self] tab in
                                 self?.close()
                                 self?.openSettings(tab)
                             },
                             close: { [weak self] in self?.close() })
            .modifier(PanelSurface())
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = .preferredContentSize
        return hosting
    }

    private func placeUnderAnchor() {
        guard anchor != .zero else { return }
        let size = panel.frame.size
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        var x = anchor.midX - size.width / 2
        x = min(max(x, visible.minX + 8 - PanelSurface.margin), visible.maxX - size.width - 8 + PanelSurface.margin)
        let y = anchor.minY - size.height - 6 + PanelSurface.margin
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

#if DEBUG
extension PanelController {
    func showForPreview(at top: NSPoint) -> NSWindow {
        putContent()
        anchor = NSRect(x: top.x, y: top.y, width: 30, height: 24)
        placeUnderAnchor()
        panel.makeKeyAndOrderFront(nil)
        dropFocus()
        return panel
    }
}
#endif
