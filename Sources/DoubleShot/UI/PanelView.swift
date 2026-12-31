import SwiftUI

/// What the right click on the cup opens: the two glasses that turn it on and off, how long,
/// extra brightness, and three round switches.
struct PanelView: View {
    let engine: AwakeEngine
    /// Why extra brightness is waiting (hot, low battery), nil when it isn't.
    let brightnessPause: () -> String?
    let openSettings: (SettingsTab) -> Void
    let close: () -> Void

    var body: some View {
        // Ticks once a second, and only while the panel is open
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 0) {
                // The tick can be a second old when a press redraws this, and 2 hr would read 2 hr 1 min
                status(now: max(context.date, Date()))
                DurationRow(engine: engine)
                    .padding(.top, 16)
                if BuiltInScreen.supportsExtraBrightness {
                    BrightnessBar(pause: brightnessPause())
                        .padding(.top, 14)
                }
                switches
                    .padding(.top, 18)
            }
        }
        .padding(20)
        .frame(width: 300)
        .overlay(alignment: .topTrailing) { gear.padding(14) }
    }

    @ViewBuilder
    private func status(now: Date) -> some View {
        let words = StatusWords(engine: engine, now: now)
        Button { engine.toggle() } label: {
            Glasses(level: level(now: now))
        }
        .buttonStyle(GlassesPress())
        .padding(.top, 2)
        .accessibilityLabel("Keep the Mac awake")
        .accessibilityValue(engine.isAwake ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        VStack(spacing: 1) {
            Text(words.title)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            Text(words.detail)
                .foregroundStyle(Theme.soft)
        }
        .lineLimit(1)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }

    /// Full until it's turned off by hand; with a duration the coffee goes down with the time left.
    private func level(now: Date) -> Double {
        guard engine.isAwake else { return 0 }
        guard engine.isManualOn, let end = engine.manualEnd, engine.manualMinutes > 0 else { return 1 }
        let left = end.timeIntervalSince(now) / Double(engine.manualMinutes * 60)
        // In small steps, so it isn't animating all the time. Never looks empty while it's still on.
        return min(max((left * 120).rounded() / 120, 0.12), 1)
    }

    private var switches: some View {
        @Bindable var prefs = engine.prefs
        return HStack(alignment: .top, spacing: 0) {
            if SystemState.hasLid {
                Toggle(isOn: $prefs.screenOffWithMonitor) { Label("Screen off", systemImage: "display") }
                    .help("Turns the Mac's own screen off while a monitor is plugged in")
                Toggle(isOn: Binding(
                    get: { engine.isLidSetUp && prefs.lidClosed },
                    set: { engine.isLidSetUp ? prefs.lidClosed = $0 : openSettings(.lid) }
                )) { Label("Lid closed", systemImage: "laptopcomputer") }
                    .help("Stays awake with the lid closed")
            }
            Toggle(isOn: $prefs.agentMode) { Label("AI agents", systemImage: "terminal") }
                .help("Stays awake while your AI agents work")
        }
        .toggleStyle(RoundSwitch())
    }

    private var gear: some View {
        Menu {
            if let version = engine.updates.newVersion {
                Button("Get Version \(version)…") { close(); NSWorkspace.shared.open(engine.updates.releasePage) }
            }
            // Apple menu > Sleep does nothing while the lid hold is on
            if engine.isLidHeld { Button("Sleep Now") { close(); engine.sleepNow() } }
            Button("Settings…") { openSettings(.general) }
            Divider()
            Button("Quit Double Shot") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .foregroundStyle(Theme.soft)
        .fixedSize()
        .accessibilityLabel("Settings and more")
    }
}

// MARK: - The glasses

/// Two glasses of espresso, drawn from pictures of every level between empty and full
/// (scripts/icon/glasses.py makes them).
struct Glasses: View {
    static let size = CGSize(width: 138, height: 112)
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Pour(level: level)
            .frame(width: Self.size.width, height: Self.size.height)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.9), value: level)
    }

    private struct Pour: View, @preconcurrency Animatable {
        var level: Double
        @Environment(\.colorScheme) private var scheme

        var animatableData: Double {
            get { level }
            set { level = newValue }
        }

        var body: some View {
            let frames = Self.frames
            let place = min(max(level, 0), 1) * Double(max(frames.count - 1, 0))
            ZStack {
                if let shadow = Self.shadow {
                    Image(nsImage: shadow).resizable().opacity(scheme == .dark ? 0.7 : 1)
                }
                if !frames.isEmpty {
                    Image(nsImage: frames[Int(place)]).resizable()
                    // The next picture fades in over this one, so the coffee moves without steps
                    if place > floor(place) {
                        Image(nsImage: frames[Int(place) + 1]).resizable().opacity(place - floor(place))
                    }
                }
            }
        }

        private static let shadow = Bundle.main.image(forResource: "GlassesShadow")
        private static let frames = (0...40).compactMap { Bundle.main.image(forResource: String(format: "Glasses%02d", $0)) }
    }
}

private struct GlassesPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Controls

private struct DurationRow: View {
    let engine: AwakeEngine
    private static let durations: [(minutes: Int, label: String, spoken: String)] = [
        (30, "30m", "30 minutes"), (60, "1h", "1 hour"), (120, "2h", "2 hours"), (300, "5h", "5 hours"), (0, "", "Until I turn it off"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.durations, id: \.minutes) { duration in
                let isPicked = engine.isManualOn && engine.manualMinutes == duration.minutes
                Button { engine.turnOn(minutes: duration.minutes) } label: {
                    Group {
                        if duration.minutes == 0 { Image(systemName: "infinity") } else { Text(duration.label) }
                    }
                    .fontWeight(.medium)
                    .foregroundStyle(isPicked ? Theme.ink : Theme.soft)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background { if isPicked { Capsule().fill(Theme.quiet) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(duration.spoken)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stay awake for")
    }
}

/// Drag it anywhere. All the way left is the normal screen, so it needs no switch.
private struct BrightnessBar: View {
    let pause: String?
    @Bindable private var prefs = Preferences.shared
    private static let range = Preferences.brightnessRange
    /// This close to normal counts as off.
    private static let offBelow = range.lowerBound + 3

    init(pause: String?) { self.pause = pause }

    private var level: Int { prefs.extraBrightness ? prefs.extraBrightnessLevel : Self.range.lowerBound }

    var body: some View {
        GeometryReader { area in
            let share = Double(level - Self.range.lowerBound) / Double(Self.range.count - 1)
            ZStack(alignment: .leading) {
                Theme.track
                Theme.trackFill.frame(width: area.size.width * share)
                HStack(spacing: 10) {
                    Image(systemName: "sun.max.fill").font(.system(size: 15))
                    // The reason is a sentence, so it takes the whole bar
                    Text(prefs.extraBrightness ? pause ?? "Extra brightness" : "Extra brightness").fontWeight(.medium)
                    Spacer(minLength: 4)
                    if pause == nil || !prefs.extraBrightness {
                        Text(value).monospacedDigit().foregroundStyle(Theme.soft)
                    }
                }
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.leading, 16)
                .padding(.trailing, 18)
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { set(share: $0.location.x / area.size.width) }
                .onEnded { _ in if level < Self.offBelow { turnOff() } })
        }
        .frame(height: 48)
        .accessibilityElement()
        .accessibilityLabel("Extra brightness")
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            let next = level + (direction == .increment ? 10 : -10)
            if next < Self.offBelow { turnOff() } else { set(level: next) }
        }
    }

    private var value: String {
        guard prefs.extraBrightness else { return "Off" }
        return pause ?? (level < Self.offBelow ? "Off" : "\(level)%")
    }

    private func set(share: Double) {
        set(level: Self.range.lowerBound + Int((share * Double(Self.range.count - 1)).rounded()))
    }

    /// Turns it on by itself, but not for a stray click at the left end.
    private func set(level new: Int) {
        let new = min(max(new, Self.range.lowerBound), Self.range.upperBound)
        guard prefs.extraBrightness || new >= Self.offBelow else { return }
        if prefs.extraBrightnessLevel != new { prefs.extraBrightnessLevel = new }
        if !prefs.extraBrightness { prefs.extraBrightness = true }
    }

    /// Only when the drag ends: turning it off puts the old backlight level back.
    private func turnOff() {
        if prefs.extraBrightness { prefs.extraBrightness = false }
    }
}

/// A round button with its name under it: dark when on, light gray when off.
private struct RoundSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label.labelStyle(Stacked(isOn: configuration.isOn))
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    private struct Stacked: LabelStyle {
        let isOn: Bool

        func makeBody(configuration: Configuration) -> some View {
            VStack(spacing: 6) {
                configuration.icon
                    .font(.system(size: 16))
                    .foregroundStyle(isOn ? Theme.onInk : Theme.soft)
                    .frame(width: 44, height: 44)
                    .background(isOn ? Theme.ink : Theme.quiet, in: Circle())
                configuration.title
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.soft)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: isOn)
        }
    }
}
