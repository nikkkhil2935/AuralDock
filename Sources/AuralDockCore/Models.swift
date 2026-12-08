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
    /// HAL input stream activity, not proof of microphone content or a call.
    public let isRunningInput: Bool?

    public init(id: UInt32, pid: Int32, bundleID: String?, isPlaying: Bool, isRunningInput: Bool? = nil) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.isPlaying = isPlaying
        self.isRunningInput = isRunningInput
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

public enum VoiceClarityMode: UInt32, Codable, CaseIterable, Sendable {
    case off = 0, speech = 1, dialogue = 2, noisyAudio = 3

    public var title: String {
        switch self {
        case .off: "Off"
        case .speech: "Speech"
        case .dialogue: "Movie Dialogue"
        case .noisyAudio: "Noisy Audio"
        }
    }
}

public struct VoiceClarity: Codable, Equatable, Sendable {
    public var mode: VoiceClarityMode
    public var strength: Double

    public init(mode: VoiceClarityMode = .off, strength: Double = 0.65) {
        self.mode = mode
        self.strength = strength
    }

    public var isValid: Bool { strength.isFinite && (0...1).contains(strength) }
    public static let off = VoiceClarity()
}

public struct VolumeNormalization: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var targetDBFS: Double
    public init(enabled: Bool = false, targetDBFS: Double = -20) {
        self.enabled = enabled
        self.targetDBFS = targetDBFS
    }
    public var isValid: Bool { targetDBFS.isFinite && (-30 ... -12).contains(targetDBFS) }
    public static let off = VolumeNormalization()
}

public struct AppMix: Codable, Equatable, Sendable {
    public var gain: Double = 1
    public var muted = false
    public var outputUID: String?
    public var additionalOutputUIDs: [String]?
    public var boost: GainBoost?
    public var equalizer: Equalizer?
    public var loudnessCompensation: Bool?
    public var voiceClarity: VoiceClarity?
    public var normalization: VolumeNormalization?
    public var spatial: SpatialSimulation?
    public var bassEnhancement: BassEnhancement?
    public var stereoBalance: StereoBalance?
    public var monoAudio: MonoAudio?
    public var listeningLimit: ListeningLimit?
    public var audioDelay: AudioDelay?
    public var audioUnitChain: AudioUnitChain?
    public var experimentalMixedRates: Bool?

    public init(gain: Double = 1, muted: Bool = false, outputUID: String? = nil,
                additionalOutputUIDs: [String]? = nil, boost: GainBoost? = nil, equalizer: Equalizer? = nil,
                loudnessCompensation: Bool? = nil, voiceClarity: VoiceClarity? = nil, normalization: VolumeNormalization? = nil, spatial: SpatialSimulation? = nil, bassEnhancement: BassEnhancement? = nil, stereoBalance: StereoBalance? = nil, monoAudio: MonoAudio? = nil, listeningLimit: ListeningLimit? = nil, audioDelay: AudioDelay? = nil, audioUnitChain: AudioUnitChain? = nil, experimentalMixedRates: Bool? = nil) {
        self.gain = gain
        self.muted = muted
        self.outputUID = outputUID
        self.additionalOutputUIDs = additionalOutputUIDs
        self.boost = boost
        self.equalizer = equalizer
        self.loudnessCompensation = loudnessCompensation
        self.voiceClarity = voiceClarity
        self.normalization = normalization
        self.spatial = spatial
        self.bassEnhancement = bassEnhancement
        self.stereoBalance = stereoBalance
        self.monoAudio = monoAudio
        self.listeningLimit = listeningLimit
        self.audioDelay = audioDelay
        self.audioUnitChain = audioUnitChain
        self.experimentalMixedRates = experimentalMixedRates
    }

    public func effectiveGain(ceiling: Double, meetingLevel: Double?) -> Double {
        guard !muted else { return 0 }
        let boosted = min(unitGain(gain), unitGain(ceiling)) * Double((boost ?? .normal).rawValue)
        return meetingLevel.map { min(boosted, unitGain($0)) } ?? boosted
    }
}

public enum GainBoost: Int, Codable, CaseIterable, Sendable {
    case normal = 1, double = 2, triple = 3, quadruple = 4
}

public struct EQFilter: Codable, Equatable, Sendable {
    public enum Kind: Int32, Codable, CaseIterable, Sendable {
        case peak, lowShelf, highShelf
        public var title: String {
            switch self { case .peak: "Peak"; case .lowShelf: "Low shelf"; case .highShelf: "High shelf" }
        }
    }

    public let kind: Kind
    public let frequency: Double
    public let gain: Double
    public let quality: Double

    public init(kind: Kind, frequency: Double, gain: Double, quality: Double) {
        self.kind = kind
        self.frequency = frequency
        self.gain = gain
        self.quality = quality
    }

    public var isValid: Bool {
        (10...24_000).contains(frequency) && (-24...24).contains(gain) && (0.1...18).contains(quality)
    }
}

public struct Equalizer: Codable, Equatable, Sendable {
    public static let frequencies: [Double] = [31.5, 63, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    private static let legacyFrequencies: [Double] = [80, 250, 1_000, 4_000, 12_000]
    public var bandGains: [Double]
    public var bypassed: Bool
    public var correction: [EQFilter]?
    public var preamp: Double?
    /// When enabled, replaces the graphic layer; headphone correction stays independent.
    public var parametricBands: [ParametricBand]?
    public var parametricEnabled: Bool?

    public init(bandGains: [Double] = Array(repeating: 0, count: 10), bypassed: Bool = true,
                correction: [EQFilter]? = nil, preamp: Double? = nil,
                parametricBands: [ParametricBand]? = nil, parametricEnabled: Bool? = nil) {
        self.bandGains = bandGains
        self.bypassed = bypassed
        self.correction = correction
        self.preamp = preamp
        self.parametricBands = parametricBands
        self.parametricEnabled = parametricEnabled
    }

    public static let bass = Equalizer(bandGains: [3, 2, 0, 0, 0], bypassed: false)
    public static let treble = Equalizer(bandGains: [0, 0, 0, 2, 3], bypassed: false)

    public var isValid: Bool {
        [5, 10].contains(bandGains.count) && bandGains.allSatisfy { (-12...12).contains($0) } &&
            (correction?.count ?? 0) <= 16 && (correction?.allSatisfy(\.isValid) ?? true) &&
            (-40...12).contains(preamp ?? 0) &&
            (parametricBands.map { $0.count == 31 && Set($0.map(\.id)).count == 31 && $0.allSatisfy(\.isValid) } ?? (parametricEnabled != true))
    }

    public var filters: [EQFilter] {
        let centers = bandGains.count == 5 ? Self.legacyFrequencies : Self.frequencies
        let graphic = zip(centers, bandGains).compactMap { frequency, gain in
            gain == 0 ? nil : EQFilter(kind: .peak, frequency: frequency, gain: gain,
                                      quality: bandGains.count == 5 ? 1.1 : 1.4)
        }
        let custom = (parametricBands ?? []).filter(\.enabled).map(\.filter)
        return (parametricEnabled == true ? custom : graphic) + (correction ?? [])
    }

    /// Conservative gain allowance used by the native engine and response preview.
    public var effectivePreamp: Double {
        preamp ?? -min(60, filters.reduce(0) { $0 + max(0, $1.gain) })
    }

    public var graphicGains: [Double] {
        if bandGains.count == Self.frequencies.count { return bandGains }
        guard bandGains.count == Self.legacyFrequencies.count else { return Array(repeating: 0, count: 10) }
        return Self.frequencies.map { frequency in
            guard let upper = Self.legacyFrequencies.firstIndex(where: { $0 >= frequency }) else {
                return bandGains[4]
            }
            guard upper > 0 else { return bandGains[0] }
            let lower = upper - 1
            let position = log(frequency / Self.legacyFrequencies[lower]) /
                log(Self.legacyFrequencies[upper] / Self.legacyFrequencies[lower])
            return bandGains[lower] + (bandGains[upper] - bandGains[lower]) * position
        }
    }

    func compensatingLoudness(at scalar: Double) -> Equalizer {
        guard scalar.isFinite, scalar > 0, scalar < 1 else { return self }
        // Approximate the 40-to-80 phon contour differences at 100 Hz and 10 kHz.
        // A volume scalar cannot measure the listening SPL, so the estimate is capped.
        let amount = min(1, (-20 * log10(scalar) / 40 * 20).rounded() / 20)
        guard amount > 0 else { return self }
        var result = bypassed ? Equalizer(bypassed: false) : self
        let bass = EQFilter(kind: .lowShelf, frequency: 150, gain: 11.7 * amount, quality: 0.707)
        let treble = EQFilter(kind: .highShelf, frequency: 5_000, gain: 2.5 * amount, quality: 0.707)
        result.correction = (result.correction ?? []) + [bass, treble]
        if let preamp = result.preamp { result.preamp = max(-60, preamp - bass.gain - treble.gain) }
        return result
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
    public var duckingRules: [AudioDuckingRule]?
    public var managedGainCeiling: Double = 1
    public var automaticallyPreferOutputs: Bool?
    public var softwareOutputLevels: [String: Double]?
    public var softwareMutedOutputs: Set<String>?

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
            $0.value.outputUID?.isEmpty != true && ($0.value.equalizer?.isValid ?? true) && ($0.value.voiceClarity?.isValid ?? true) && ($0.value.normalization?.isValid ?? true) && ($0.value.spatial?.isValid ?? true) && ($0.value.bassEnhancement?.isValid ?? true) && ($0.value.stereoBalance?.isValid ?? true) && ($0.value.monoAudio?.isValid ?? true) && ($0.value.listeningLimit?.isValid ?? true) && ($0.value.audioDelay?.isValid ?? true) && ($0.value.audioUnitChain?.isValid ?? true) &&
            ($0.value.additionalOutputUIDs?.count ?? 0) <= 3 &&
            Set($0.value.additionalOutputUIDs ?? []).count == ($0.value.additionalOutputUIDs?.count ?? 0) &&
            ($0.value.additionalOutputUIDs?.allSatisfy { !$0.isEmpty } ?? true) } &&
        (duckingRules?.count ?? 0) <= 64 &&
        Set((duckingRules ?? []).map(\.id)).count == (duckingRules?.count ?? 0) &&
        (duckingRules?.allSatisfy(\.isValid) ?? true) &&
        meetingLevels.allSatisfy { !$0.key.isEmpty && (0...1).contains($0.value) } &&
        (softwareOutputLevels?.allSatisfy { !$0.key.isEmpty && (0...1).contains($0.value) } ?? true) &&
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
    public let usesManagedVolume: Bool

    public init(volume: Double? = nil, balance: Double? = nil, muted: Bool? = nil,
                canSetVolume: Bool = false, canSetBalance: Bool = false, canSetMute: Bool = false,
                usesManagedVolume: Bool = false) {
        self.volume = volume
        self.balance = balance
        self.muted = muted
        self.canSetVolume = canSetVolume
        self.canSetBalance = canSetBalance
        self.canSetMute = canSetMute
        self.usesManagedVolume = usesManagedVolume
    }
}
