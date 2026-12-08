import Foundation
import AuralDockCore

public struct EQPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let equalizer: Equalizer

    public init(id: String, name: String, equalizer: Equalizer) {
        self.id = id
        self.name = name
        self.equalizer = equalizer
    }

    public static let bandFrequenciesHz: [Int] = [80, 250, 1000, 4000, 12000]
    public static let bandLabels: [String] = ["80 Hz", "250 Hz", "1 kHz", "4 kHz", "12 kHz"]

    public static let builtIn: [EQPreset] = [
        EQPreset(id: "flat", name: "Flat (Bypass)", equalizer: Equalizer(bandGains: [0, 0, 0, 0, 0], bypassed: true)),
        EQPreset(id: "bass", name: "Bass Boost", equalizer: .bass),
        EQPreset(id: "treble", name: "Treble Boost", equalizer: .treble),
        EQPreset(id: "vocal", name: "Vocal Clarity", equalizer: Equalizer(bandGains: [-2, 0, 3, 2, 1], bypassed: false)),
        EQPreset(id: "podcast", name: "Podcast & Speech", equalizer: Equalizer(bandGains: [-3, 1, 3, 2, 0], bypassed: false)),
        EQPreset(id: "warm", name: "Warm Acoustic", equalizer: Equalizer(bandGains: [2, 1, 0, -1, -2], bypassed: false)),
    ]

    public static func matchingPreset(for equalizer: Equalizer) -> EQPreset? {
        if equalizer.bypassed {
            return builtIn.first { $0.id == "flat" }
        }
        return builtIn.first { !$0.equalizer.bypassed && $0.equalizer.bandGains == equalizer.bandGains }
    }
}

public enum AudioAppCategory: String, Sendable {
    case meeting
    case media
    case browser
    case other

    public var label: String {
        switch self {
        case .meeting: "Meeting"
        case .media: "Media"
        case .browser: "Browser"
        case .other: "App"
        }
    }
}

public enum AudioAppCatalog {
    public static let knownMeetingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.apple.FaceTime",
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.cisco.webexmeetingsapp",
        "net.whatsapp.WhatsApp",
    ]

    public static let knownBrowserBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "org.mozilla.firefox",
        "com.brave.Browser",
        "com.microsoft.edgemac",
    ]

    public static let knownMediaBundleIDs: Set<String> = [
        "com.spotify.client",
        "com.apple.Music",
        "com.apple.TV",
        "com.apple.podcasts",
        "org.videolan.vlc",
        "com.colliderli.iina",
    ]

    public static func categorize(bundleID: String?, extraMeetingIDs: Set<String> = []) -> AudioAppCategory {
        guard let bundleID else { return .other }
        if knownMeetingBundleIDs.contains(bundleID) || extraMeetingIDs.contains(bundleID) {
            return .meeting
        }
        if knownMediaBundleIDs.contains(bundleID) {
            return .media
        }
        if knownBrowserBundleIDs.contains(bundleID) {
            return .browser
        }
        return .other
    }

    public static func displayName(for bundleID: String?) -> String {
        guard let bundleID, !bundleID.isEmpty else { return "Unidentified audio process" }
        switch bundleID {
        case "us.zoom.xos": return "Zoom"
        case "com.microsoft.teams", "com.microsoft.teams2": return "Microsoft Teams"
        case "com.apple.FaceTime": return "FaceTime"
        case "com.tinyspeck.slackmacgap": return "Slack"
        case "com.hnc.Discord": return "Discord"
        case "com.cisco.webexmeetingsapp": return "Webex"
        case "net.whatsapp.WhatsApp": return "WhatsApp"
        case "com.spotify.client": return "Spotify"
        case "com.apple.Music": return "Apple Music"
        case "com.apple.Safari": return "Safari"
        case "com.google.Chrome": return "Google Chrome"
        case "company.thebrowser.Browser": return "Arc"
        case "org.mozilla.firefox": return "Firefox"
        case "com.brave.Browser": return "Brave"
        default:
            let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            return last.prefix(1).uppercased() + last.dropFirst()
        }
    }
}

public extension Transport {
    var displayName: String {
        switch self {
        case .builtIn: "Built-in"
        case .bluetooth: "Bluetooth"
        case .usb: "USB"
        case .wired: "Wired"
        case .display: "Display"
        case .virtual: "Virtual"
        case .network: "Network"
        case .unknown: "Unknown"
        }
    }

    func symbolName(for direction: Direction) -> String {
        switch self {
        case .builtIn: direction == .input ? "laptopcomputer" : "speaker.wave.2"
        case .bluetooth: "airpodspro"
        case .usb: "cable.connector"
        case .wired: "headphones"
        case .display: "display"
        case .virtual: "waveform.path"
        case .network: "airplayaudio"
        case .unknown: "questionmark.circle"
        }
    }
}

public enum DiagnosticsCopy {
    public static func title(for code: Incident.Code) -> String {
        switch code {
        case .inputChanged: "Input route changed"
        case .inputMissing: "Preferred microphone unavailable"
        case .outputMissing: "Output device disconnected"
        case .bluetoothQualityRisk: "Bluetooth call-mode risk"
        case .tapError: "Per-app mixer tap error"
        case .permissionDenied: "Audio permission denied"
        case .routeConflict: "Manual override or route conflict"
        }
    }

    public static func explanation(for code: Incident.Code) -> String {
        switch code {
        case .inputChanged:
            "The system default input changed away from your guarded microphone."
        case .inputMissing:
            "Your selected microphone is disconnected, muted at hardware, or unavailable."
        case .outputMissing:
            "The active output endpoint disappeared. AuralDock only switches to outputs approved for private audio."
        case .bluetoothQualityRisk:
            "Both input and output are on Bluetooth transports, which may force macOS into low-bandwidth headset call mode."
        case .tapError:
            "A per-app tap session failed or could not verify clean teardown. Playback was suspended or returned to macOS."
        case .permissionDenied:
            "Microphone or audio capture permission was denied in System Settings."
        case .routeConflict:
            "Route automation paused because macOS or another tool changed routes, or recovery retries reached their safety limit."
        }
    }

    public static func resultLabel(for result: Incident.Result) -> String {
        switch result {
        case .observed: "Observed"
        case .restored: "Restored"
        case .approvedFallback: "Approved fallback"
        case .held: "Held for safety"
        case .failed: "Failed"
        case .unknown: "Unknown"
        }
    }

    public static func message(for error: Error) -> String {
        guard let backendError = error as? BackendError else {
            return "The operation could not be completed. Check your device connections and try again."
        }
        switch backendError {
        case .deviceUnavailable:
            return "The selected audio device is currently disconnected or does not support this direction."
        case .verificationFailed:
            return "macOS did not confirm the requested audio setting change on read-back."
        case .staleObservation:
            return "Audio routes or settings changed while reviewing this action. Refresh and preview again."
        case .unsupported:
            return "This device or current mode does not support the requested hardware control or test."
        case .invalidSettings:
            return "The configuration is invalid. Ensure profile names are non-empty and guarded profiles have a preferred mic."
        case .privacyApprovalRequired:
            return "Private audio approval is required before routing to this output."
        case let .hardware(status):
            return "Core Audio reported a hardware error (status \(status)). Verify device connection."
        case .permissionDenied:
            return "Permission was denied. Open System Settings > Privacy & Security to grant access."
        case .testInProgress:
            return "Another microphone or speaker test is already running."
        case .cleanupFailed:
            return "AuralDock could not finish releasing a tap or private aggregate device. Retry bypass to clean up."
        case .mixerDisabled:
            return "Per-app process tap mixing is disabled until physical Apple silicon hardware validation passes."
        case .processUnavailable:
            return "That audio process is no longer active or lacks a verifiable bundle identifier."
        }
    }
}
