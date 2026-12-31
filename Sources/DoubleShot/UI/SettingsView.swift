import SwiftUI

enum SettingsTab: String, CaseIterable {
    case general, lid, agents, screen, about

    var title: String {
        switch self {
        case .general: "General"
        case .lid: "Lid Closed"
        case .agents: "AI Agents"
        case .screen: "Screen"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .lid: "laptopcomputer"
        case .agents: "terminal"
        case .screen: "sun.max"
        case .about: "info.circle"
        }
    }
}

enum Links {
    static let website = URL(string: "https://noahelhadedy.com")!
    static let repository = URL(string: "https://github.com/noahelhadedy/double-shot")!
}

private let formWidth: CGFloat = 460

/// The small gray text under a section. One sentence, two at most.
private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    /// Every tab: grouped form, one width, as tall as it needs, the app's accent.
    func settingsForm() -> some View {
        formStyle(.grouped)
            .frame(width: formWidth)
            .fixedSize()
            .toggleStyle(AccentSwitch(size: .small))
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @Bindable var prefs = Preferences.shared
    @State private var startAtLogin = LoginItem.isEnabled
    @State private var loginMessage: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { startAtLogin },
                    set: { enabled in
                        loginMessage = LoginItem.set(enabled)
                        startAtLogin = LoginItem.isEnabled
                    }
                ))
                Toggle("Turn on when it opens", isOn: $prefs.turnOnAtLaunch)
                Toggle("Tell me about new versions", isOn: $prefs.checkForUpdates)
            } footer: {
                if let loginMessage {
                    HStack {
                        Text(loginMessage).foregroundStyle(.secondary)
                        if LoginItem.needsApproval {
                            Button("Open Login Items") { LoginItem.openSystemSettings() }
                                .controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section {
                Toggle("Keep the display on too", isOn: $prefs.keepDisplayOn)
            }
            Section {
                Picker("Turn off on low battery", selection: Binding(
                    get: { prefs.batteryGuard ? prefs.batteryGuardPercent : 0 },
                    set: { percent in
                        prefs.batteryGuard = percent > 0
                        if percent > 0 { prefs.batteryGuardPercent = percent }
                    }
                )) {
                    Text("Never").tag(0)
                    Divider()
                    ForEach([10, 15, 20, 30, 50], id: \.self) { percent in
                        Text("At \(percent)%").tag(percent)
                    }
                }
                Toggle("Turn off when the Mac gets hot", isOn: $prefs.heatGuard)
            } footer: {
                Note("With the lid closed it lets go sooner, since a Mac in a bag can't cool down.")
            }
            Section {
                DisclosureGroup("Links for Shortcuts and scripts") {
                    LabeledContent("Turn on") { Text("doubleshot://on?minutes=30").textSelection(.enabled) }
                    LabeledContent("Turn off") { Text("doubleshot://off").textSelection(.enabled) }
                    LabeledContent("Switch") { Text("doubleshot://toggle").textSelection(.enabled) }
                    LabeledContent("Open the panel") { Text("doubleshot://panel").textSelection(.enabled) }
                }
            }
        }
        .settingsForm()
        .onAppear {
            startAtLogin = LoginItem.isEnabled
            loginMessage = LoginItem.needsApproval ? "Waiting for your OK in System Settings." : nil
        }
    }
}

// MARK: - Lid closed

struct LidSettingsView: View {
    @Bindable var prefs = Preferences.shared
    let engine: AwakeEngine
    @State private var isWorking = false
    @State private var message: String?

    var body: some View {
        Form {
            if !SystemState.hasLid {
                Section {
                    Text("This Mac has no lid, so there is nothing to set up here.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    if engine.isLidSetUp {
                        LabeledContent {
                            Button("Remove…") { change { LidHold.uninstall() } }
                                .disabled(isWorking)
                        } label: {
                            Text("Permission given")
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("To keep going with the lid closed, Double Shot needs your password once.")
                            Text("It adds one rule in /etc/sudoers.d to switch sleep and Low Power Mode. Nothing else.")
                                .foregroundStyle(.secondary)
                            HStack {
                                Button("Allow…") { change { LidHold.install() } }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(isWorking)
                                if isWorking { ProgressView().controlSize(.small) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    if let message {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    // Shown off until it's set up, so it never looks on while it can't work
                    Toggle("Keep working with the lid closed", isOn: engine.isLidSetUp ? $prefs.lidClosed : .constant(false))
                    Toggle("Use Low Power Mode while closed", isOn: $prefs.lowPowerWhileClosed)
                } footer: {
                    Note("The display goes dark, and your Mac sleeps once the work is done. To sleep sooner, use Sleep Now in the panel.")
                }
                .disabled(!engine.isLidSetUp)
            }
        }
        .settingsForm()
    }

    private func change(_ action: @escaping () -> LidHold.SetupResult) {
        isWorking = true
        message = nil
        Task { @MainActor in
            // Let the spinner show before the password dialog takes over
            try? await Task.sleep(for: .milliseconds(50))
            switch action() {
            case .done, .cancelled: break
            case .failed(let reason): message = reason
            }
            engine.refreshLidSetup()
            isWorking = false
        }
    }
}

// MARK: - Agents

struct AgentSettingsView: View {
    @Bindable var prefs = Preferences.shared
    let engine: AwakeEngine
    @State private var newAgent = ""

    private func addAgent() {
        guard let kind = AgentKind.custom(newAgent) else { return }
        if !prefs.customAgents.contains(kind.name) { prefs.customAgents.append(kind.name) }
        newAgent = ""
    }

    var body: some View {
        Form {
            Section {
                Toggle("Stay awake while AI agents work", isOn: $prefs.agentMode)
                Picker("Let go once they're quiet for", selection: $prefs.agentGraceMinutes) {
                    ForEach([1, 2, 3, 5, 10], id: \.self) { minutes in
                        Text("\(minutes) min").tag(minutes)
                    }
                }
                .disabled(!prefs.agentMode)
            } footer: {
                Note("Counts agents that are working, not ones that are just open. Works with \(AgentKind.all.map(\.name).formatted()).")
            }

            Section("Right now") {
                if !prefs.agentMode {
                    Text("Turned off").foregroundStyle(.secondary)
                } else if engine.agents.running.isEmpty {
                    Text("No agents running").foregroundStyle(.secondary)
                } else {
                    ForEach(engine.agents.running) { agent in
                        LabeledContent {
                            Text(agent.kind.countsUntilExit ? "Running" : agent.backgroundRuns > 0 ? "Background run" : (agent.isWorking ? "Working" : "Idle"))
                                .foregroundStyle(agent.isWorking ? .primary : .secondary)
                        } label: {
                            Text(agent.sessions > 1 ? "\(agent.kind.name) (\(agent.sessions) sessions)" : agent.kind.name)
                        }
                    }
                }
            }

            Section {
                ForEach(prefs.customAgents, id: \.self) { name in
                    LabeledContent(name) {
                        Button("Remove") { prefs.customAgents.removeAll { $0 == name } }
                    }
                }
                HStack {
                    TextField("Your own agents", text: $newAgent, prompt: Text("my_agent.py"))
                        .labelsHidden()
                        .onSubmit(addAgent)
                    Button("Add", action: addAgent)
                        .disabled(AgentKind.custom(newAgent) == nil)
                }
            } header: {
                Text("Your own agents")
            } footer: {
                Note("Type a script or command name. Your Mac stays awake until it ends.")
            }
            .disabled(!prefs.agentMode)
        }
        .settingsForm()
    }
}

// MARK: - Screen

struct ScreenSettingsView: View {
    @Bindable var prefs = Preferences.shared

    var body: some View {
        Form {
            if BuiltInScreen.supportsExtraBrightness {
                Section {
                    Toggle("Extra brightness", isOn: $prefs.extraBrightness)
                    LabeledContent("Brightness") {
                        HStack {
                            Slider(value: Binding(
                                get: { Double(prefs.extraBrightnessLevel) },
                                set: { prefs.extraBrightnessLevel = Int($0.rounded()) }
                            ), in: Double(Preferences.brightnessRange.lowerBound)...Double(Preferences.brightnessRange.upperBound), step: 10)
                            Text("\(prefs.extraBrightnessLevel)%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                    }
                    .disabled(!prefs.extraBrightness)
                    if !BrightnessKeys.hasPermission {
                        LabeledContent("Brightness keys") {
                            Button("Allow…") { BrightnessKeys.askPermission() }
                        }
                    }
                } footer: {
                    Note("Goes past 100% using the screen's HDR range. Pauses when the Mac is hot or the battery is low.")
                }
            }
            Section {
                Toggle("Mac screen off with a monitor", isOn: $prefs.screenOffWithMonitor)
            } footer: {
                Note("Comes back on its own when you unplug the monitor or quit.")
            }
        }
        .settingsForm()
    }
}

// MARK: - About

struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
            Text("Double Shot")
                .font(.title.weight(.semibold))
                .padding(.top, 8)
            Text("Version \(version)")
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Text("Made by Noah Elhadedy")
                .font(.title3.weight(.medium))
                .padding(.top, 20)
            HStack(spacing: 8) {
                Button("noahelhadedy.com") { NSWorkspace.shared.open(Links.website) }
                Button("GitHub") { NSWorkspace.shared.open(Links.repository) }
                Button("Show Welcome") { (NSApp.delegate as? AppDelegate)?.showWelcome() }
            }
            .controlSize(.large)
            .padding(.top, 12)
            Text("Free and open source, MIT License.\nCup icon from KeepingYouAwake by Marcel Dierkes.")
                .multilineTextAlignment(.center)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 24)
        }
        .padding(EdgeInsets(top: 20, leading: 28, bottom: 28, trailing: 28))
        .frame(width: formWidth)
        .fixedSize()
    }
}
