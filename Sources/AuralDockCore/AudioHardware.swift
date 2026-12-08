import Foundation

/// Hardware calls and user commands are serialized on the main actor. Audio callbacks run separately.
@MainActor
public protocol AudioHardware: AnyObject {
    func inventory() throws -> Inventory
    func setDefault(_ uid: String, for direction: Direction) throws
    func processes() throws -> [AudioProcess]
    func outputControls(_ uid: String) throws -> OutputControls
    func setOutputVolume(_ value: Double, on uid: String) throws -> OutputControls
    func setOutputBalance(_ value: Double, on uid: String) throws -> OutputControls
    func setOutputMute(_ muted: Bool, on uid: String) throws -> OutputControls
    func exclusiveOwnerPID(_ uid: String, direction: Direction) -> Int32?
    func inspectDevice(_ uid: String, direction: Direction) throws -> DeviceInspection
    func setSampleRate(_ rate: Double, on uid: String, direction: Direction) throws -> DeviceInspection
    func setInputGain(_ gain: Double, on uid: String) throws -> DeviceInspection
    func alertVolume() -> Double?
    func setAlertVolume(_ value: Double) throws -> Double
    /// Returns a hardware mute observation when the endpoint exposes one.
    func inputIsMuted(_ uid: String) -> Bool?
    func canSetInputMute(_ uid: String) -> Bool
    func setInputMute(_ muted: Bool, on uid: String) throws
    var microphonePermission: MicrophonePermission { get }
    func testMicrophone(_ uid: String) async throws -> Double
    var microphoneNoiseStatus: MicrophoneNoiseStatus? { get }
    func startMicrophoneNoise(source: String, destination: String, strength: Double) async throws
    func stopMicrophoneNoise() throws
    func pollMicrophoneNoise()
    func setMicrophoneNoiseStrength(_ strength: Double) throws
    func playTestTone(_ uid: String) async throws
}

public extension AudioHardware {
    func processes() throws -> [AudioProcess] { throw BackendError.unsupported }
    func outputControls(_ uid: String) throws -> OutputControls { throw BackendError.unsupported }
    func setOutputVolume(_ value: Double, on uid: String) throws -> OutputControls {
        throw BackendError.unsupported
    }
    func setOutputBalance(_ value: Double, on uid: String) throws -> OutputControls {
        throw BackendError.unsupported
    }
    func setOutputMute(_ muted: Bool, on uid: String) throws -> OutputControls {
        throw BackendError.unsupported
    }
    var microphonePermission: MicrophonePermission { .unavailable }
    func exclusiveOwnerPID(_ uid: String, direction: Direction) -> Int32? { nil }
    func inspectDevice(_ uid: String, direction: Direction) throws -> DeviceInspection { throw BackendError.unsupported }
    func setSampleRate(_ rate: Double, on uid: String, direction: Direction) throws -> DeviceInspection {
        throw BackendError.unsupported
    }
    func setInputGain(_ gain: Double, on uid: String) throws -> DeviceInspection { throw BackendError.unsupported }
    func alertVolume() -> Double? { nil }
    func setAlertVolume(_ value: Double) throws -> Double { throw BackendError.unsupported }
    func inputIsMuted(_ uid: String) -> Bool? { nil }
    func canSetInputMute(_ uid: String) -> Bool { false }
    func setInputMute(_ muted: Bool, on uid: String) throws { throw BackendError.unsupported }
    func testMicrophone(_ uid: String) async throws -> Double { throw BackendError.unsupported }
    var microphoneNoiseStatus: MicrophoneNoiseStatus? { nil }
    func startMicrophoneNoise(source: String, destination: String, strength: Double) async throws { throw BackendError.unsupported }
    func stopMicrophoneNoise() throws {}
    func pollMicrophoneNoise() {}
    func setMicrophoneNoiseStrength(_ strength: Double) throws { throw BackendError.unsupported }
    func playTestTone(_ uid: String) async throws { throw BackendError.unsupported }
}

public struct DeviceInspection: Equatable, Sendable {
    public let sampleRate: Double?
    public let supportedRates: [Double]
    public let canSetSampleRate: Bool
    public let hogPID: Int32?
    public let inputGain: Double?
    public let canSetInputGain: Bool

    public init(sampleRate: Double?, supportedRates: [Double], canSetSampleRate: Bool,
                hogPID: Int32?, inputGain: Double?, canSetInputGain: Bool) {
        self.sampleRate = sampleRate
        self.supportedRates = supportedRates
        self.canSetSampleRate = canSetSampleRate
        self.hogPID = hogPID
        self.inputGain = inputGain
        self.canSetInputGain = canSetInputGain
    }
}

public struct MixerRequest: Equatable, Sendable {
    public let bundleID: String
    public let processes: [AudioProcess]
    public let outputUID: String
    public let additionalOutputUIDs: [String]
    public let gain: Double
    public let equalizer: Equalizer
    public var voiceClarity: VoiceClarity = .off
    public var normalization: VolumeNormalization = .off
    public var spatial: SpatialSimulation = .off
    public var bassEnhancement: BassEnhancement = .off
    public var stereoBalance: StereoBalance = .center
    public var monoAudio: MonoAudio = .off
    public var listeningLimit: ListeningLimit = .off
    public var audioDelay: AudioDelay = .off
    public var experimentalMixedRates = false
}

public enum MixerHealth: String, Sendable {
    case waitingForAudio, rendering, paused, failed
}

@MainActor
public protocol AudioMixer: AnyObject {
    func apply(_ request: MixerRequest) throws
    func suspend(_ bundleID: String)
    func release(_ bundleID: String) throws
    func releaseAll() throws
    func health(_ bundleID: String) -> MixerHealth?
    func playbackPeak(_ bundleID: String) -> Double?
    func listeningMeter(_ bundleID: String) -> ListeningMeterSample?
    func engineHealth(_ bundleID: String) -> EngineHealthSample?
    func clearEngineHealth(_ bundleID: String)
    var recordingStatus: PlaybackRecordingStatus? { get }
    func startRecording(_ bundleID: String) throws
    func stopRecording()
    func deleteRecording(_ url: URL) throws
}

public extension AudioMixer {
    func playbackPeak(_ bundleID: String) -> Double? { nil }
    func listeningMeter(_ bundleID: String) -> ListeningMeterSample? { nil }
    func engineHealth(_ bundleID: String) -> EngineHealthSample? { nil }
    func clearEngineHealth(_ bundleID: String) {}
    var recordingStatus: PlaybackRecordingStatus? { nil }
    func startRecording(_ bundleID: String) throws { throw BackendError.unsupported }
    func stopRecording() {}
    func deleteRecording(_ url: URL) throws { throw BackendError.unsupported }
}
