import Foundation

public enum Direction: String, Codable, CaseIterable, Sendable {
    case input, output
}

public enum Transport: String, Codable, Sendable {
    case builtIn, bluetooth, usb, wired, display, virtual, network, unknown
}

public struct Endpoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let transport: Transport
    public let inputChannels: Int
    public let outputChannels: Int
    public let isAlive: Bool

    public init(id: String, name: String, transport: Transport, inputChannels: Int,
                outputChannels: Int, isAlive: Bool = true) {
        self.id = id
        self.name = name
        self.transport = transport
        self.inputChannels = inputChannels
        self.outputChannels = outputChannels
        self.isAlive = isAlive
    }

    public func supports(_ direction: Direction) -> Bool {
        isAlive && (direction == .input ? inputChannels : outputChannels) > 0
    }
}

public struct Routes: Equatable, Sendable {
    public var input: String?
    public var output: String?

    public init(input: String? = nil, output: String? = nil) {
        self.input = input
        self.output = output
    }

    public subscript(direction: Direction) -> String? {
        direction == .input ? input : output
    }
}

public struct Inventory: Equatable, Sendable {
    public let devices: [Endpoint]
    public let routes: Routes

    public init(devices: [Endpoint], routes: Routes) {
        self.devices = devices
        self.routes = routes
    }

    public func endpoint(_ uid: String?, for direction: Direction) -> Endpoint? {
        devices.first { $0.id == uid && $0.supports(direction) }
    }
}

public struct AudioProcess: Identifiable, Equatable, Sendable {
    public let id: UInt32
    public let pid: Int32
    public let bundleID: String?
    public let isPlaying: Bool

    public init(id: UInt32, pid: Int32, bundleID: String?, isPlaying: Bool) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.isPlaying = isPlaying
    }
}

public struct Fallback: Codable, Equatable, Sendable {
    public let uid: String
    /// The user confirmed that this particular output is safe for private audio.
    public let approvedForPrivateAudio: Bool

    public init(uid: String, approvedForPrivateAudio: Bool = false) {
        self.uid = uid
        self.approvedForPrivateAudio = approvedForPrivateAudio
    }
}

public struct AppMix: Codable, Equatable, Sendable {
    public var gain: Double = 1
    public var muted = false
    public var outputUID: String?

    public init(gain: Double = 1, muted: Bool = false, outputUID: String? = nil) {
        self.gain = gain
        self.muted = muted
        self.outputUID = outputUID
    }

    public func effectiveGain(ceiling: Double, meetingLevel: Double?) -> Double {
        muted ? 0 : min(unitGain(gain), unitGain(ceiling), unitGain(meetingLevel ?? 1))
    }
}

public struct Equalizer: Codable, Equatable, Sendable {
    public var bandGains: [Double]
    public var bypassed: Bool

    public init(bandGains: [Double] = [0, 0, 0, 0, 0], bypassed: Bool = true) {
        self.bandGains = bandGains
        self.bypassed = bypassed
    }

    public static let bass = Equalizer(bandGains: [3, 2, 0, 0, 0], bypassed: false)
    public static let treble = Equalizer(bandGains: [0, 0, 0, 2, 3], bypassed: false)

    public var isValid: Bool {
        bandGains.count == 5 && bandGains.allSatisfy { $0.isFinite && (-12...12).contains($0) }
    }
}

public struct Profile: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var inputUID: String?
    public var outputUID: String?
    public var guardInput = false
    public var inputFallbacks: [Fallback] = []
    public var outputFallbacks: [Fallback] = []
    public var appMixes: [String: AppMix] = [:]
    public var equalizers: [String: Equalizer] = [:]
    public var meetingLevels: [String: Double] = [:]
    public var managedGainCeiling: Double = 1

    public init(id: String = UUID().uuidString, name: String) {
        self.id = id
        self.name = name
    }

    public static let templates = ["Work", "Music", "Focus", "Gaming", "Travel"].map {
        Profile(id: $0.lowercased(), name: $0)
    }

    public var isValid: Bool {
        !id.isEmpty && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (!guardInput || inputUID?.isEmpty == false) &&
        [inputUID, outputUID].compactMap { $0 }.allSatisfy { !$0.isEmpty } &&
        (inputFallbacks + outputFallbacks).allSatisfy { !$0.uid.isEmpty } &&
        (0...1).contains(managedGainCeiling) &&
        appMixes.allSatisfy { !$0.key.isEmpty && (0...1).contains($0.value.gain) &&
            $0.value.outputUID?.isEmpty != true } &&
        meetingLevels.allSatisfy { !$0.key.isEmpty && (0...1).contains($0.value) } &&
        equalizers.allSatisfy { !$0.key.isEmpty && $0.value.isValid }
    }
}

func unitGain(_ value: Double) -> Double {
    value.isFinite ? min(1, max(0, value)) : 0
}

public enum BackendError: Error, Equatable, Sendable {
    case deviceUnavailable, verificationFailed, staleObservation, unsupported, invalidSettings
    case privacyApprovalRequired, hardware(Int32), permissionDenied, testInProgress
    case cleanupFailed, mixerDisabled, processUnavailable
}

public enum MicrophonePermission: String, Sendable {
    case undetermined, denied, authorized, unavailable
}

public enum CheckState: String, Sendable {
    case verified, attention, inferred, paused, unknown
}

public struct Preflight: Sendable {
    public let inputAvailable: Bool?
    public let outputAvailable: Bool?
    public let microphonePermission: MicrophonePermission
    public let bluetoothQualityRisk: Bool?
    public let suggestedInput: Endpoint?
}

public struct OutputControls: Equatable, Sendable {
    public let volume: Double?
    public let balance: Double?
    public let muted: Bool?
    public let canSetVolume: Bool
    public let canSetBalance: Bool
    public let canSetMute: Bool

    public init(volume: Double? = nil, balance: Double? = nil, muted: Bool? = nil,
                canSetVolume: Bool = false, canSetBalance: Bool = false, canSetMute: Bool = false) {
        self.volume = volume
        self.balance = balance
        self.muted = muted
        self.canSetVolume = canSetVolume
        self.canSetBalance = canSetBalance
        self.canSetMute = canSetMute
    }
}
