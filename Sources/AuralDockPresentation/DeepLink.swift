import Foundation

public enum DeepLinkCommand: Equatable, Sendable {
    case openPanel(tab: PanelTab?)
    case openSettings(section: SettingsSection?)
    case runPreflight
    case emergencyBypass
    case exitBypass
    case resumeGuard
    case pause(minutes: Int)
    case previewProfile(id: String)
    case setMeetingMode(Bool?)
    case setAppGain(bundleID: String, gain: Double)
    case setAppMute(bundleID: String, muted: Bool?)
    case setAppOutput(bundleID: String, uid: String?)

    var changesAudioState: Bool {
        switch self {
        case .openPanel, .openSettings, .runPreflight, .previewProfile: false
        case .emergencyBypass, .exitBypass, .resumeGuard, .pause, .setMeetingMode, .setAppGain, .setAppMute, .setAppOutput: true
        }
    }

    public static func parse(_ url: URL) -> DeepLinkCommand? {
        guard url.scheme?.lowercased() == "auraldock" else { return nil }
        var segments: [String] = []
        if let host = url.host, !host.isEmpty {
            segments.append(host.lowercased())
        }
        for component in url.pathComponents where component != "/" {
            segments.append(component)
        }
        guard let head = segments.first else { return .openPanel(tab: nil) }

        switch head {
        case "panel":
            let tab = segments.dropFirst().first.flatMap { PanelTab(rawValue: $0.lowercased()) }
            return .openPanel(tab: tab)
        case "settings":
            let section = segments.dropFirst().first.flatMap { SettingsSection(rawValue: $0.lowercased()) }
            return .openSettings(section: section)
        case "preflight":
            return .runPreflight
        case "bypass":
            if segments.dropFirst().first?.lowercased() == "exit" {
                return .exitBypass
            }
            return .emergencyBypass
        case "resume":
            return .resumeGuard
        case "pause":
            let minutes = segments.dropFirst().first.flatMap(Int.init).map { max(1, min(720, $0)) } ?? 15
            return .pause(minutes: minutes)
        case "profile":
            guard let id = segments.dropFirst().first, !id.isEmpty else { return nil }
            return .previewProfile(id: id.lowercased())
        case "meeting":
            switch segments.dropFirst().first?.lowercased() {
            case "on", "true", "1": return .setMeetingMode(true)
            case "off", "false", "0": return .setMeetingMode(false)
            case "toggle", nil: return .setMeetingMode(nil)
            default: return nil
            }
        case "mix":
            let rest = Array(segments.dropFirst())
            guard rest.count >= 2 else { return nil }
            let bundleID = rest[0]
            guard !bundleID.isEmpty else { return nil }
            let action = rest[1].lowercased()
            switch action {
            case "mute":
                return .setAppMute(bundleID: bundleID, muted: true)
            case "unmute":
                return .setAppMute(bundleID: bundleID, muted: false)
            case "toggle":
                return .setAppMute(bundleID: bundleID, muted: nil)
            case "route":
                guard rest.count == 3, !rest[2].isEmpty else { return nil }
                return .setAppOutput(bundleID: bundleID, uid: rest[2] == "system" ? nil : rest[2])
            default:
                guard let value = Double(action), value.isFinite else { return nil }
                let normalized = value > 1 ? min(1, max(0, value / 100.0)) : min(1, max(0, value))
                return .setAppGain(bundleID: bundleID, gain: normalized)
            }
        default:
            return nil
        }
    }
}
