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
    /// Returns a hardware mute observation when the endpoint exposes one.
    func inputIsMuted(_ uid: String) -> Bool?
    var microphonePermission: MicrophonePermission { get }
    func testMicrophone(_ uid: String) async throws -> Double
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
    func inputIsMuted(_ uid: String) -> Bool? { nil }
    func testMicrophone(_ uid: String) async throws -> Double { throw BackendError.unsupported }
    func playTestTone(_ uid: String) async throws { throw BackendError.unsupported }
}

public struct MixerRequest: Equatable, Sendable {
    public let bundleID: String
    public let processes: [AudioProcess]
    public let outputUID: String
    public let gain: Double
    public let equalizer: Equalizer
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
}
