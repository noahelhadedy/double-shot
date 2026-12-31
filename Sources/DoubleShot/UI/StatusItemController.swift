import AppKit

/// The cup in the menu bar. Click: awake until you click again. Right click: the panel.
@MainActor
final class StatusItemController: NSObject {
    private let engine: AwakeEngine
    private let panel: PanelController
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(engine: AwakeEngine, screen: BuiltInScreen, openSettings: @escaping (SettingsTab) -> Void) {
        self.engine = engine
        panel = PanelController(engine: engine, screen: screen, openSettings: openSettings)
        super.init()
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        refresh()
    }

    /// What the button shows now. refresh() runs every 5 seconds and on every agent update, so it
    /// touches the button only when something changed. No toolTip on the cup at all: macOS shows a
    /// status item tooltip wherever the cursor is when it changes, and it stays stuck mid screen even
    /// when set only on change. The status lives in the panel and the VoiceOver label.
    private var shown: (awake: Bool, line: String)?

    func refresh() {
        guard let button = statusItem.button else { return }
        let awake = engine.isAwake, words = StatusWords(engine: engine)
        let line = "\(words.title), \(words.detail)"
        if shown?.awake != awake || button.image == nil {
            button.image = CupIcon.image(awake: awake)
        }
        guard shown?.line != line || shown?.awake != awake else { return }
        shown = (awake, line)
        button.image?.accessibilityDescription = line
        button.setAccessibilityLabel("Double Shot, \(line)")
    }

    /// Opens the panel (doubleshot://panel, end of the welcome).
    func showPanel() {
        guard let button = statusItem.button else { return }
        panel.show(below: button)
    }

    @objc private func clicked() {
        guard let button = statusItem.button else { return }
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isRightClick {
            panel.toggle(below: button)
        } else {
            engine.toggle()
        }
    }
}
