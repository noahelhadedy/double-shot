import Foundation

/// What the app says about itself, shared by the panel and the menu bar cup's VoiceOver label.
struct StatusWords: Equatable {
    var title: String
    var detail: String

    @MainActor
    init(engine: AwakeEngine, now: Date = Date()) {
        if engine.isManualOn {
            if let end = engine.manualEnd {
                title = Self.format(remaining: end.timeIntervalSince(now))
                detail = "Awake until \(end.formatted(date: .omitted, time: .shortened))"
            } else {
                title = "Awake"
                detail = "Until you turn it off"
            }
        } else if engine.isHeldForAgents {
            let working = engine.agents.running.filter(\.isWorking).map(\.kind.name)
            title = "Awake"
            detail = switch working.count {
            case 0: "Your agents are finishing up"
            case 1: "\(working[0]) is working"
            default: "\(working.count) agents are working"
            }
        } else {
            title = "Off"
            detail = switch engine.lastCutoff {
            case .heat: "Your Mac got too warm"
            case .battery: "Battery is low"
            case nil: engine.isAgentHoldSuppressed ? "Until your agents finish" : "Your Mac sleeps as usual"
            }
        }
    }

    static func format(remaining seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded(.up)), 1)
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }
}
