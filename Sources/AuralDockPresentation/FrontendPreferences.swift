import Foundation
import Observation

public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
    case general
    case devices
    case profiles
    case mixer
    case effects
    case automation
    case notch
    case diagnostics
    case privacy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: "General"
        case .devices: "Devices"
        case .profiles: "Profiles"
        case .mixer: "Mixer"
        case .effects: "Effects"
        case .automation: "Automation"
        case .notch: "Notch"
        case .diagnostics: "Diagnostics"
        case .privacy: "Privacy"
        }
    }

    public var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .devices: "hifispeaker.2"
        case .profiles: "person.2.crop.square.stack"
        case .mixer: "slider.vertical.3"
        case .effects: "waveform.path.ecg"
        case .automation: "bolt.badge.clock"
        case .notch: "macbook"
        case .diagnostics: "stethoscope"
        case .privacy: "hand.raised"
        }
    }
}

public enum PanelTab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case devices
    case mixer
    case profiles
    case diagnostics

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: "Overview"
        case .devices: "Devices"
        case .mixer: "Mixer"
        case .profiles: "Profiles"
        case .diagnostics: "Diagnostics"
        }
    }

    public var symbolName: String {
        switch self {
        case .overview: "waveform.circle"
        case .devices: "speaker.wave.2"
        case .mixer: "slider.horizontal.3"
        case .profiles: "square.stack"
        case .diagnostics: "stethoscope"
        }
    }
}

public enum PauseDurationPreset: String, CaseIterable, Identifiable, Sendable {
    case fifteenMinutes
    case fortyFiveMinutes
    case twoHours

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fifteenMinutes: "15 minutes"
        case .fortyFiveMinutes: "45 minutes (call)"
        case .twoHours: "2 hours"
        }
    }

    public var interval: TimeInterval {
        switch self {
        case .fifteenMinutes: 15 * 60
        case .fortyFiveMinutes: 45 * 60
        case .twoHours: 2 * 60 * 60
        }
    }
}

public enum ShortcutAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case togglePanel
    case runPreflight
    case emergencyBypass
    case toggleMeetingMode
    case toggleInputGuard
    case appVolumeUp, appVolumeDown, appMute
    case muteConnectedMicrophones

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .togglePanel: "Open AuralDock panel"
        case .runPreflight: "Run Call Ready check"
        case .emergencyBypass: "Emergency bypass"
        case .toggleMeetingMode: "Toggle Meeting Mix"
        case .toggleInputGuard: "Toggle Input Guard"
        case .appVolumeUp: "App Volume Up"
        case .appVolumeDown: "App Volume Down"
        case .appMute: "Mute or Unmute App"
        case .muteConnectedMicrophones: "Mute connected microphones"
        }
    }
}

public struct ShortcutBinding: Codable, Equatable, Sendable {
    public var key: String
    public var command: Bool
    public var option: Bool
    public var shift: Bool
    public var control: Bool

    public init(key: String, command: Bool = true, option: Bool = true, shift: Bool = false, control: Bool = false) {
        self.key = key.uppercased()
        self.command = command
        self.option = option
        self.shift = shift
        self.control = control
    }

    public var displayLabel: String {
        var prefix = ""
        if control { prefix += "⌃" }
        if option { prefix += "⌥" }
        if shift { prefix += "⇧" }
        if command { prefix += "⌘" }
        return prefix + key.uppercased()
    }

    public var isValid: Bool {
        !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (command || option || control)
    }

    public static let defaults: [ShortcutAction: ShortcutBinding] = [
        .togglePanel: ShortcutBinding(key: "A", command: true, option: true),
        .runPreflight: ShortcutBinding(key: "R", command: true, option: true),
        .emergencyBypass: ShortcutBinding(key: "B", command: true, option: true, shift: true),
        .toggleMeetingMode: ShortcutBinding(key: "M", command: true, option: true),
        .toggleInputGuard: ShortcutBinding(key: "G", command: true, option: true),
        .appVolumeUp: ShortcutBinding(key: "9", command: true, option: true),
        .appVolumeDown: ShortcutBinding(key: "8", command: true, option: true),
        .appMute: ShortcutBinding(key: "0", command: true, option: true),
        .muteConnectedMicrophones: ShortcutBinding(key: "M", command: true, option: true, shift: true),
    ]
}

public enum VolumeStep: String, CaseIterable, Codable, Sendable {
    case coarse, normal, fine, extraFine

    public var amount: Double {
        switch self {
        case .coarse: 0.125
        case .normal: 0.0625
        case .fine: 0.025
        case .extraFine: 0.01
        }
    }

    public var title: String { self == .extraFine ? "Extra-Fine" : rawValue.capitalized }
}

public enum AppearanceChoice: String, CaseIterable, Codable, Sendable {
    case system, light, dark
}

public enum PopupDensity: String, CaseIterable, Codable, Sendable {
    case compact, comfortable, spacious
}

public enum StatusIconChoice: String, CaseIterable, Codable, Sendable {
    case automatic, speaker, waveform, equalizer
}

public enum VolumeHUDStyle: String, CaseIterable, Codable, Sendable {
    case tahoe, classic
}

public struct FrontendPreferences: Codable, Equatable, Sendable {
    public var notchEnabled: Bool = true
    // Optional keys preserve previously stored preference files.
    public var smartNotchMediaEnabled: Bool?
    public var smartNotchOnlineArtwork: Bool?
    public var airPodsBatteryEnabled: Bool?
    public var airPodsLowBatteryWarnings: Bool?
    public var notchHoverToExpand: Bool = false
    public var notchAutoHideWhenIdle: Bool = false
    public var transientHUDEnabled: Bool = true
    public var quietNotifications: Bool = false
    public var showDockIconWithSettings: Bool = false
    public var cameraPreviewOptIn: Bool = false
    public var ignoredBundleIDs: Set<String> = []
    public var extraMeetingBundleIDs: Set<String> = []
    public var automaticMeetingDetection: Bool?
    public var microphoneActivityIndicator: Bool?
    public var microphoneActivityWarnings: Bool?
    public var shortcutBindings: [ShortcutAction: ShortcutBinding] = ShortcutBinding.defaults
    public var allowAudioControlLinks: Bool?
    public var raycastIntegrationEnabled: Bool?
    public var mcpIntegrationEnabled: Bool?
    public var mcpAllowChanges: Bool?
    public var audioUsageEnabled: Bool?
    public var audioUsageRetentionDays: Int?
    public var automaticUpdateChecks: Bool?
    public var updateChannel: UpdateChannel?
    public var volumeStep: VolumeStep?
    public var appearance: AppearanceChoice?
    public var popupDensity: PopupDensity?
    public var statusIcon: StatusIconChoice?
    public var volumeHUDStyle: VolumeHUDStyle?
    public var handleMediaKeys: Bool?
    public var hiddenDevices: Set<String>?
    public var onboardingDismissed: Bool = false
    public var compactInCallMode: Bool = true

    public init() {}

    public func shortcutConflicts() -> Set<ShortcutAction> {
        var bySignature: [String: [ShortcutAction]] = [:]
        for action in ShortcutAction.allCases {
            guard let binding = shortcutBindings[action], binding.isValid else { continue }
            bySignature[binding.displayLabel, default: []].append(action)
        }
        return Set(bySignature.values.filter { $0.count > 1 }.flatMap { $0 })
    }

}

@MainActor
@Observable
public final class PreferencesStore {
    private let file: URL?
    public private(set) var preferences: FrontendPreferences

    public init(file: URL? = nil) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file),
           let decoded = try? JSONDecoder().decode(FrontendPreferences.self, from: data) {
            self.preferences = decoded
        } else {
            self.preferences = FrontendPreferences()
        }
    }

    public func update(_ transform: (inout FrontendPreferences) -> Void) throws {
        var next = preferences
        transform(&next)
        if let file {
            let folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(next).write(to: file, options: .atomic)
        }
        preferences = next
    }
}
