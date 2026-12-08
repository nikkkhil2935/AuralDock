import Foundation
import AuralDockCore
import AuralDockPresentation

@MainActor
public final class FixtureAudioHardware: AudioHardware {
    public var devices: [Endpoint]
    public var routes: Routes
    public var audioProcesses: [AudioProcess]
    public var controlsByUID: [String: OutputControls]
    public var mutedInputs: Set<String> = []
    public var microphonePermission: MicrophonePermission = .authorized
    public var simulatedMicPeak: Double = 0.42
    public var simulatedAlertVolume: Double = 0.75
    public var failInventory: Bool = false
    public var failDefaultWrite: Bool = false

    public init(
        devices: [Endpoint] = [
            Endpoint(id: "built-in-mic", name: "MacBook Pro Microphone", transport: .builtIn, inputChannels: 1, outputChannels: 0),
            Endpoint(id: "usb-desk-mic", name: "Shure MV7 USB", transport: .usb, inputChannels: 1, outputChannels: 0),
            Endpoint(id: "airpods-pro", name: "AirPods Pro", transport: .bluetooth, inputChannels: 1, outputChannels: 2),
            Endpoint(id: "built-in-spk", name: "MacBook Pro Speakers", transport: .builtIn, inputChannels: 0, outputChannels: 2),
            Endpoint(id: "wired-cans", name: "Studio Monitor Headphones", transport: .wired, inputChannels: 0, outputChannels: 2),
            Endpoint(id: "hdmi-display", name: "Studio Display Audio", transport: .display, inputChannels: 0, outputChannels: 2),
        ],
        routes: Routes = Routes(input: "usb-desk-mic", output: "airpods-pro"),
        audioProcesses: [AudioProcess] = [
            AudioProcess(id: 101, pid: 412, bundleID: "us.zoom.xos", isPlaying: true),
            AudioProcess(id: 102, pid: 518, bundleID: "com.spotify.client", isPlaying: true),
            AudioProcess(id: 103, pid: 630, bundleID: "com.google.Chrome", isPlaying: true),
            AudioProcess(id: 104, pid: 631, bundleID: "com.google.Chrome", isPlaying: false),
            AudioProcess(id: 105, pid: 888, bundleID: nil, isPlaying: true),
        ],
        controlsByUID: [String: OutputControls] = [
            "airpods-pro": OutputControls(volume: 0.72, balance: 0.5, muted: false, canSetVolume: true, canSetBalance: false, canSetMute: true),
            "built-in-spk": OutputControls(volume: 0.55, balance: 0.5, muted: false, canSetVolume: true, canSetBalance: true, canSetMute: true),
            "wired-cans": OutputControls(volume: 0.65, balance: 0.5, muted: false, canSetVolume: true, canSetBalance: true, canSetMute: true),
            "hdmi-display": OutputControls(volume: nil, balance: nil, muted: nil, canSetVolume: false, canSetBalance: false, canSetMute: false),
        ]
    ) {
        self.devices = devices
        self.routes = routes
        self.audioProcesses = audioProcesses
        self.controlsByUID = controlsByUID
    }

    public func inventory() throws -> Inventory {
        if failInventory { throw BackendError.verificationFailed }
        return Inventory(devices: devices, routes: routes)
    }

    public func setDefault(_ uid: String, for direction: Direction) throws {
        if failDefaultWrite { throw BackendError.hardware(-50) }
        guard devices.contains(where: { $0.id == uid && $0.supports(direction) }) else {
            throw BackendError.deviceUnavailable
        }
        if direction == .input {
            routes.input = uid
        } else {
            routes.output = uid
        }
    }

    public func processes() throws -> [AudioProcess] {
        audioProcesses
    }

    public func outputControls(_ uid: String) throws -> OutputControls {
        guard devices.contains(where: { $0.id == uid && $0.supports(.output) }) else {
            throw BackendError.deviceUnavailable
        }
        return controlsByUID[uid] ?? OutputControls()
    }

    public func setOutputVolume(_ value: Double, on uid: String) throws -> OutputControls {
        let current = try outputControls(uid)
        guard current.canSetVolume else { throw BackendError.unsupported }
        let updated = OutputControls(
            volume: value,
            balance: current.balance,
            muted: current.muted,
            canSetVolume: current.canSetVolume,
            canSetBalance: current.canSetBalance,
            canSetMute: current.canSetMute
        )
        controlsByUID[uid] = updated
        return updated
    }

    public func setOutputBalance(_ value: Double, on uid: String) throws -> OutputControls {
        let current = try outputControls(uid)
        guard current.canSetBalance else { throw BackendError.unsupported }
        let updated = OutputControls(
            volume: current.volume,
            balance: value,
            muted: current.muted,
            canSetVolume: current.canSetVolume,
            canSetBalance: current.canSetBalance,
            canSetMute: current.canSetMute
        )
        controlsByUID[uid] = updated
        return updated
    }

    public func setOutputMute(_ muted: Bool, on uid: String) throws -> OutputControls {
        let current = try outputControls(uid)
        guard current.canSetMute else { throw BackendError.unsupported }
        let updated = OutputControls(
            volume: current.volume,
            balance: current.balance,
            muted: muted,
            canSetVolume: current.canSetVolume,
            canSetBalance: current.canSetBalance,
            canSetMute: current.canSetMute
        )
        controlsByUID[uid] = updated
        return updated
    }

    public func inputIsMuted(_ uid: String) -> Bool? {
        mutedInputs.contains(uid)
    }

    public func alertVolume() -> Double? {
        simulatedAlertVolume
    }

    public func setAlertVolume(_ value: Double) throws -> Double {
        simulatedAlertVolume = min(1, max(0, value))
        return simulatedAlertVolume
    }

    public func testMicrophone(_ uid: String) async throws -> Double {
        guard devices.contains(where: { $0.id == uid && $0.supports(.input) }) else {
            throw BackendError.deviceUnavailable
        }
        guard microphonePermission == .authorized else {
            throw BackendError.permissionDenied
        }
        return simulatedMicPeak
    }

    public func playTestTone(_ uid: String) async throws {
        guard devices.contains(where: { $0.id == uid && $0.supports(.output) }) else {
            throw BackendError.deviceUnavailable
        }
    }
}

@MainActor
public final class FixtureAudioMixer: AudioMixer {
    public var requests: [String: MixerRequest] = [:]
    public var paused: Set<String> = []
    public var failApplyForBundle: String?
    public var failRelease: Bool = false

    public init() {}

    public func apply(_ request: MixerRequest) throws {
        if failApplyForBundle == request.bundleID {
            throw BackendError.verificationFailed
        }
        requests[request.bundleID] = request
        paused.remove(request.bundleID)
    }

    public func suspend(_ bundleID: String) {
        paused.insert(bundleID)
    }

    public func release(_ bundleID: String) throws {
        if failRelease { throw BackendError.cleanupFailed }
        requests.removeValue(forKey: bundleID)
        paused.remove(bundleID)
    }

    public func releaseAll() throws {
        if failRelease { throw BackendError.cleanupFailed }
        requests.removeAll()
        paused.removeAll()
    }

    public func health(_ bundleID: String) -> MixerHealth? {
        if paused.contains(bundleID) { return .paused }
        return requests[bundleID] == nil ? nil : .rendering
    }
}

@MainActor
public final class FixtureRuntimeDriver: AudioRuntimeDriving {
    public let backend: AudioBackend
    private var continuation: AsyncStream<BackendSnapshot>.Continuation?
    private var current: BackendSnapshot

    public init(
        hardware: FixtureAudioHardware = FixtureAudioHardware(),
        store: LocalStore? = nil,
        mixer: (any AudioMixer)? = FixtureAudioMixer()
    ) {
        let resolvedStore = store ?? (try! LocalStore())
        self.backend = AudioBackend(hardware: hardware, store: resolvedStore, mixer: mixer)
        self.current = backend.refresh()
    }

    public func updates() -> AsyncStream<BackendSnapshot> {
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: BackendSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        self.continuation = continuation
        continuation.yield(current)
        return stream
    }

    public func start() {
        refresh()
    }

    @discardableResult
    public func refresh() -> BackendSnapshot {
        current = backend.refresh()
        continuation?.yield(current)
        return current
    }

    public func shutdown() throws {
        try backend.emergencyBypass()
        continuation?.finish()
        continuation = nil
    }
}
