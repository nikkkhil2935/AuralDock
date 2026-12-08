#if os(macOS)
import CoreAudio
import Foundation
import AuralDockCore
import AudioDSP

/// Owns both callback registrations. Never free C context while either callback may run.
@MainActor
final class MicrophoneNoiseSession {
    private let sourceUID: String
    private let destinationUID: String
    private let sourceDevice: AudioObjectID
    private let destinationDevice: AudioObjectID
    private let sourceFormat: AudioStreamBasicDescription
    private let destinationFormat: AudioStreamBasicDescription
    private var bridge: OpaquePointer?
    private var inputToken: AudioDeviceIOProcID?
    private var outputToken: AudioDeviceIOProcID?
    private var inputStarted = false
    private var outputStarted = false
    private var running = false
    private var detail: String?
    private var lastProgress = ContinuousClock.now
    private var lastInputFrames: UInt64 = 0
    private var lastOutputFrames: UInt64 = 0

    init(hal: CoreAudioHAL, source: String, destination: String, strength: Double) throws {
        let inventory = try hal.inventory()
        guard let mic = inventory.endpoint(source, for: .input),
              let loop = inventory.endpoint(destination, for: .output),
              MicrophoneNoisePolicy.allows(source: mic, destination: loop, routes: inventory.routes),
              hal.inputIsMuted(source) != true else { throw BackendError.privacyApprovalRequired }
        let input = try hal.resolve(source, for: .input)
        let output = try hal.resolve(destination, for: .output)
        // Aggregate endpoints are not suitable: they may contain physical speakers.
        guard try HAL.read(output, HAL.address(kAudioDevicePropertyTransportType), initial: UInt32(0)) ==
            kAudioDeviceTransportTypeVirtual else { throw BackendError.unsupported }
        let sf = try Self.format(input, scope: kAudioObjectPropertyScopeInput)
        let df = try Self.format(output, scope: kAudioObjectPropertyScopeOutput)
        guard [1,2].contains(sf.mChannelsPerFrame), df.mChannelsPerFrame == 2,
              sf.mSampleRate == df.mSampleRate,
              let handle = ad_mic_bridge_create(sf.mSampleRate, sf.mChannelsPerFrame) else { throw BackendError.unsupported }
        guard ad_mic_bridge_strength(handle, Float(strength)) else {
            ad_mic_bridge_destroy(handle)
            throw BackendError.invalidSettings
        }
        sourceUID = source; destinationUID = destination
        sourceDevice = input; destinationDevice = output
        sourceFormat = sf; destinationFormat = df; bridge = handle
    }

    private static func format(_ id: AudioObjectID, scope: AudioObjectPropertyScope) throws -> AudioStreamBasicDescription {
        let streams = try HAL.streams(id, scope)
        guard streams.count == 1, let stream = streams.first else { throw BackendError.unsupported }
        return try HAL.floatFormat(stream, kAudioStreamPropertyVirtualFormat)
    }

    func start() throws {
        guard let bridge else { throw BackendError.unsupported }
        try HAL.check(ad_mic_bridge_install_input(sourceDevice, bridge, &inputToken))
        guard let inputToken else { throw BackendError.verificationFailed }
        try HAL.check(ad_mic_bridge_install_output(destinationDevice, bridge, &outputToken))
        guard let outputToken else { throw BackendError.verificationFailed }
        let sourceOutputs = try HAL.streams(sourceDevice, kAudioObjectPropertyScopeOutput)
        let destinationInputs = try HAL.streams(destinationDevice, kAudioObjectPropertyScopeInput)
        if !sourceOutputs.isEmpty {
            try HAL.check(ad_io_disable_streams(sourceDevice, inputToken, kAudioObjectPropertyScopeOutput, UInt32(sourceOutputs.count)))
        }
        if !destinationInputs.isEmpty {
            try HAL.check(ad_io_disable_streams(destinationDevice, outputToken, kAudioObjectPropertyScopeInput, UInt32(destinationInputs.count)))
        }
        try HAL.check(AudioDeviceStart(destinationDevice, outputToken)); outputStarted = true
        try HAL.check(AudioDeviceStart(sourceDevice, inputToken)); inputStarted = true
        lastProgress = .now
        running = true
        ad_mic_bridge_enable(bridge, true)
    }

    var needsCleanup: Bool { !running }
    var status: MicrophoneNoiseStatus {
        let state: MicrophoneNoiseStatus.State = running ? .active : bridge != nil ? .cleanupPending : detail != nil ? .failed : .stopped
        return MicrophoneNoiseStatus(state: state, sourceUID: sourceUID, destinationUID: destinationUID,
                                     rawPeak: running ? bridge.map { Double(ad_mic_bridge_raw_peak($0)) } ?? 0 : 0,
                                     cleanPeak: running ? bridge.map { Double(ad_mic_bridge_clean_peak($0)) } ?? 0 : 0,
                                     detail: detail)
    }

    func verify(hal: CoreAudioHAL) -> Bool {
        guard running, let bridge, !ad_mic_bridge_failed(bridge), hal.microphonePermission == .authorized,
              hal.inputIsMuted(sourceUID) != true,
              let inventory = try? hal.inventory(),
              let mic = inventory.endpoint(sourceUID, for: .input),
              let loop = inventory.endpoint(destinationUID, for: .output),
              MicrophoneNoisePolicy.allows(source: mic, destination: loop, routes: inventory.routes),
              (try? hal.resolve(sourceUID, for: .input)) == sourceDevice,
              (try? hal.resolve(destinationUID, for: .output)) == destinationDevice,
              let input = try? Self.format(sourceDevice, scope: kAudioObjectPropertyScopeInput),
              let output = try? Self.format(destinationDevice, scope: kAudioObjectPropertyScopeOutput),
              input.mSampleRate == sourceFormat.mSampleRate, output.mSampleRate == destinationFormat.mSampleRate,
              input.mChannelsPerFrame == sourceFormat.mChannelsPerFrame,
              output.mChannelsPerFrame == destinationFormat.mChannelsPerFrame else { return false }
        let inFrames = ad_mic_bridge_input_frames(bridge)
        let outFrames = ad_mic_bridge_output_frames(bridge)
        if inFrames > lastInputFrames && outFrames > lastOutputFrames {
            lastInputFrames = inFrames; lastOutputFrames = outFrames; lastProgress = .now
        }
        return lastProgress.duration(to: .now) < .seconds(2)
    }

    func setStrength(_ value: Double) throws {
        guard running, let bridge, (0...1).contains(value),
              ad_mic_bridge_strength(bridge, Float(value)) else { throw BackendError.unsupported }
    }

    func disable(detail: String? = nil) {
        if let bridge { ad_mic_bridge_enable(bridge, false) }
        running = false
        if let detail { self.detail = detail }
    }

    func close() throws {
        disable()
        if let token = inputToken {
            if inputStarted, AudioDeviceStop(sourceDevice, token) == noErr { inputStarted = false }
            if AudioDeviceDestroyIOProcID(sourceDevice, token) == noErr { inputToken = nil; inputStarted = false }
        }
        if let token = outputToken {
            if outputStarted, AudioDeviceStop(destinationDevice, token) == noErr { outputStarted = false }
            if AudioDeviceDestroyIOProcID(destinationDevice, token) == noErr { outputToken = nil; outputStarted = false }
        }
        guard inputToken == nil, outputToken == nil else { throw BackendError.cleanupFailed }
        if let bridge { ad_mic_bridge_destroy(bridge); self.bridge = nil }
    }
}
#endif
