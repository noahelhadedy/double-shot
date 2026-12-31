import SwiftUI

/// First run, on one screen: what it is, three choices, and go.
struct WelcomeView: View {
    let engine: AwakeEngine
    /// Called when the person is done, to show them the panel.
    let finish: () -> Void
    @Bindable private var prefs = Preferences.shared
    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var message: String?
    @State private var isWorking = false

    init(engine: AwakeEngine, finish: @escaping () -> Void) {
        self.engine = engine
        self.finish = finish
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
                .accessibilityHidden(true)
            Text("Double Shot")
                .font(.largeTitle.weight(.semibold))
                .padding(.top, 8)
            Text("Click the cup in the menu bar to keep your Mac awake.\nRight click it for everything else.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)

            VStack(spacing: 16) {
                PanelRow("Open at login", symbol: "power", isOn: Binding(
                    get: { opensAtLogin },
                    set: { enabled in
                        message = LoginItem.set(enabled)
                        opensAtLogin = LoginItem.isEnabled
                    }
                ))
                PanelRow("Stay awake while AI agents work", symbol: "terminal", isOn: $prefs.agentMode)
                if SystemState.hasLid {
                    if engine.isLidSetUp {
                        PanelRow("Keep going with the lid closed", symbol: "laptopcomputer", isOn: $prefs.lidClosed)
                    } else {
                        PanelRow("Keep going with the lid closed", symbol: "laptopcomputer") {
                            Button("Allow…", action: allowLid)
                                .disabled(isWorking)
                                .help("Asks for your password once, to switch sleep and Low Power Mode. Nothing else.")
                        }
                    }
                }
            }
            .padding(.top, 32)

            if let message {
                HStack {
                    Text(message).foregroundStyle(.secondary)
                    if LoginItem.needsApproval {
                        Button("Open Login Items") { LoginItem.openSystemSettings() }
                    }
                }
                .padding(.top, 16)
            }

            Button(action: finish) {
                Text("Start").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 32)
        }
        .padding(EdgeInsets(top: 12, leading: 40, bottom: 32, trailing: 40))
        .frame(width: 420)
        .fixedSize()
        #if DEBUG
        .modifier(Preview.Front())
        #endif
    }

    private func allowLid() {
        isWorking = true
        message = nil
        Task { @MainActor in
            // Let the button go gray before the password dialog takes over
            try? await Task.sleep(for: .milliseconds(50))
            switch LidHold.install() {
            case .done: prefs.lidClosed = true
            case .cancelled: break
            case .failed(let reason): message = reason
            }
            engine.refreshLidSetup()
            isWorking = false
        }
    }
}
