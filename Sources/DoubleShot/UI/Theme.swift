import AppKit
import SwiftUI

/// The system switch in Apple's blue, whatever accent the Mac uses.
struct AccentSwitch: ToggleStyle {
    var size: ControlSize?

    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .modifier(OptionalSize(size: size))
    }

    private struct OptionalSize: ViewModifier {
        let size: ControlSize?
        func body(content: Content) -> some View {
            if let size { content.controlSize(size) } else { content }
        }
    }
}

/// One accent, Apple's own blue. Everything else is the system's own colors too.
enum Theme {
    static let accent = Color(nsColor: .systemBlue)

    // The panel: neutral grays only, the coffee is its one color
    static let panel = pair(light: gray(0.985), dark: gray(0.265))
    /// Behind what's picked, and round buttons that are off.
    static let quiet = pair(light: gray(0, 0.06), dark: gray(1, 0.1))
    static let track = pair(light: gray(0.927), dark: gray(0.33))
    static let trackFill = pair(light: gray(0.83), dark: gray(0.46))
    static let ink = pair(light: gray(0.115), dark: gray(0.965))
    static let onInk = pair(light: gray(1), dark: gray(0.115))
    static let soft = pair(light: gray(0, 0.6), dark: gray(1, 0.64))

    private static func gray(_ level: Double, _ alpha: Double = 1) -> NSColor { NSColor(srgbRed: level, green: level, blue: level, alpha: alpha) }

    private static func pair(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
}
