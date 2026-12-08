#if os(macOS)
import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation
import AuralDockCore
import AudioDSP

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw BackendError.hardware(status) }
    }

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func read<T: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress,
                                         initial: T) throws -> T {
        var address = address
        var value = initial
        let expected = UInt32(MemoryLayout<T>.size)
        var size = expected
        try check(withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0.baseAddress!)
        })
        guard size == expected else { throw BackendError.verificationFailed }
        return value
    }

    static func write<T: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress,
                                          value: T) throws {
        var address = address
        try check(withUnsafeBytes(of: value) {
            AudioObjectSetPropertyData(id, &address, 0, nil, UInt32($0.count), $0.baseAddress!)
        })
    }

    static func writable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var writable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &address, &writable) == noErr && writable.boolValue
    }

    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        try check(withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        })
        guard let value else { throw BackendError.verificationFailed }
        return value.takeRetainedValue() as String
    }

    static func aggregateComposition(_ id: AudioObjectID) throws -> [String: Any] {
        var property = address(kAudioAggregateDevicePropertyComposition)
        var value: Unmanaged<CFDictionary>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        try check(withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0)
        })
        guard size == UInt32(MemoryLayout.size(ofValue: value)), let value,
              let result = value.takeRetainedValue() as? [String: Any] else {
            throw BackendError.verificationFailed
        }
        return result
    }

    static func ids(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress) throws -> [AudioObjectID] {
        var address = property
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size))
        guard size % UInt32(MemoryLayout<AudioObjectID>.stride) == 0 else {
            throw BackendError.verificationFailed
        }
        guard size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
        try check(ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0.baseAddress!)
        })
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.stride))
    }

    static func channels(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) throws -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size))
        guard size >= MemoryLayout<AudioBufferList>.size else { return 0 }
        let pointer = UnsafeMutableRawPointer.allocate(byteCount: Int(size),
                                                        alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { pointer.deallocate() }
        try check(AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer))
        let buffers = UnsafeMutableAudioBufferListPointer(pointer.assumingMemoryBound(to: AudioBufferList.self))
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static func streams(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) throws -> [AudioObjectID] {
        try ids(id, address(kAudioDevicePropertyStreams, scope))
    }

    static func sampleRateRanges(_ id: AudioObjectID) throws -> [AudioValueRange] {
        var property = address(kAudioDevicePropertyAvailableNominalSampleRates)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size))
        let stride = UInt32(MemoryLayout<AudioValueRange>.stride)
        guard size.isMultiple(of: stride), size / stride <= 128 else { throw BackendError.verificationFailed }
        guard size > 0 else { return [] }
        var ranges = Array(repeating: AudioValueRange(mMinimum: 0, mMaximum: 0), count: Int(size / stride))
        try check(ranges.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0.baseAddress!)
        })
        return Array(ranges.prefix(Int(size / stride)))
    }

    static func floatFormat(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws
        -> AudioStreamBasicDescription {
        let format = try read(id, address(selector), initial: AudioStreamBasicDescription())
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0,
              format.mBitsPerChannel == 32, (1...32).contains(format.mChannelsPerFrame),
              format.mBytesPerFrame == format.mChannelsPerFrame * 4,
              (32_000...192_000).contains(format.mSampleRate) else { throw BackendError.unsupported }
        return format
    }

    static func defaultSelector(_ direction: Direction) -> AudioObjectPropertySelector {
        direction == .input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
    }

    static func transport(_ raw: UInt32) -> Transport {
        switch raw {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeUSB: .usb
        case kAudioDeviceTransportTypePCI, kAudioDeviceTransportTypeThunderbolt,
             kAudioDeviceTransportTypeFireWire: .wired
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .display
        case kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeVirtual: .virtual
        case kAudioDeviceTransportTypeAirPlay, kAudioDeviceTransportTypeAVB: .network
        default: .unknown
        }
    }
}

@MainActor
final class CoreAudioHAL: AudioHardware {
    private var retainedTests: [AudioIO] = []
    private var noiseSession: MicrophoneNoiseSession?
    private var noiseLastStatus: MicrophoneNoiseStatus?
    private var noiseGeneration = 0

    var microphoneNoiseStatus: MicrophoneNoiseStatus? { noiseSession?.status ?? noiseLastStatus }

    func startMicrophoneNoise(source: String, destination: String, strength: Double) async throws {
        guard noiseSession == nil, retainedTests.isEmpty, (0...1).contains(strength) else { throw BackendError.testInProgress }
        let generation = noiseGeneration
        if microphonePermission == .undetermined { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        try Task.checkCancellation()
        guard generation == noiseGeneration, noiseSession == nil else { throw CancellationError() }
        guard microphonePermission == .authorized else { throw BackendError.permissionDenied }
        let session = try MicrophoneNoiseSession(hal: self, source: source, destination: destination, strength: strength)
        noiseSession = session
        do { try session.start() }
        catch {
            session.disable(detail: "Could not start microphone audio bridge")
            do { try session.close(); noiseLastStatus = session.status; noiseSession = nil } catch { /* Retain callback context until teardown succeeds. */ }
            throw error
        }
    }

    func stopMicrophoneNoise() throws {
        noiseGeneration += 1
        guard let session = noiseSession else { return }
        session.disable()
        do {
            try session.close()
            noiseLastStatus = session.status
            noiseSession = nil
        } catch { throw BackendError.cleanupFailed }
    }

    func pollMicrophoneNoise() {
        guard let session = noiseSession else { return }
        if session.needsCleanup || !session.verify(hal: self) {
            session.disable(detail: session.needsCleanup ? nil : "Microphone, route, format or audio stream changed")
            do { try session.close(); noiseLastStatus = session.status; noiseSession = nil } catch {}
        }
    }

    func setMicrophoneNoiseStrength(_ strength: Double) throws {
        guard let noiseSession else { throw BackendError.unsupported }
        try noiseSession.setStrength(strength)
    }

    func inventory() throws -> Inventory {
        let devices = try indexedDevices()
        var routes = Routes()
        let input = try HAL.read(HAL.system, HAL.address(HAL.defaultSelector(.input)), initial: AudioObjectID(0))
        let output = try HAL.read(HAL.system, HAL.address(HAL.defaultSelector(.output)), initial: AudioObjectID(0))
        routes.input = devices.first { $0.id == input }?.endpoint.id
        routes.output = devices.first { $0.id == output }?.endpoint.id
        return Inventory(devices: devices.map(\.endpoint).sorted {
            $0.name == $1.name ? $0.id < $1.id : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }, routes: routes)
    }

    func resolve(_ uid: String, for direction: Direction) throws -> AudioObjectID {
        let scope = direction == .input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
        let ids = try HAL.ids(HAL.system, HAL.address(kAudioHardwarePropertyDevices))
        guard !uid.hasPrefix("com.auraldock.private."),
              let id = ids.first(where: { (try? HAL.string($0, kAudioDevicePropertyDeviceUID)) == uid }),
              (try? HAL.read(id, HAL.address(kAudioDevicePropertyDeviceIsAlive), initial: UInt32(0))) == 1,
              ((try? HAL.channels(id, scope)) ?? 0) > 0,
              try HAL.string(id, kAudioDevicePropertyDeviceUID) == uid else {
            throw BackendError.deviceUnavailable
        }
        return id
    }

    func setDefault(_ uid: String, for direction: Direction) throws {
        let id = try resolve(uid, for: direction)
        try HAL.write(HAL.system, HAL.address(HAL.defaultSelector(direction)), value: id)
    }

    private func indexedDevices() throws -> [(id: AudioObjectID, endpoint: Endpoint)] {
        try HAL.ids(HAL.system, HAL.address(kAudioHardwarePropertyDevices)).compactMap { id in
            guard let uid = try? HAL.string(id, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix("com.auraldock.private.") else { return nil }
            let name = (try? HAL.string(id, kAudioObjectPropertyName)) ?? "Unknown device"
            let transport = HAL.transport((try? HAL.read(id, HAL.address(kAudioDevicePropertyTransportType),
                                                         initial: UInt32(0))) ?? 0)
            let alive = (try? HAL.read(id, HAL.address(kAudioDevicePropertyDeviceIsAlive), initial: UInt32(0))) == 1
            let input = (try? HAL.channels(id, kAudioObjectPropertyScopeInput)) ?? 0
            let output = (try? HAL.channels(id, kAudioObjectPropertyScopeOutput)) ?? 0
            return (id, Endpoint(id: uid, name: name, transport: transport, inputChannels: input,
                                 outputChannels: output, isAlive: alive))
        }
    }

    func processes() throws -> [AudioProcess] {
        try HAL.ids(HAL.system, HAL.address(kAudioHardwarePropertyProcessObjectList)).compactMap { id in
            guard let pid = try? HAL.read(id, HAL.address(kAudioProcessPropertyPID), initial: Int32(0)),
                  pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
            let playing = (try? HAL.read(id, HAL.address(kAudioProcessPropertyIsRunningOutput), initial: UInt32(0))) == 1
            let input = (try? HAL.read(id, HAL.address(kAudioProcessPropertyIsRunningInput), initial: UInt32(0))).map { $0 != 0 }
            let bundle = try? HAL.string(id, kAudioProcessPropertyBundleID)
            return AudioProcess(id: id, pid: pid, bundleID: bundle?.isEmpty == false ? bundle : nil, isPlaying: playing, isRunningInput: input)
        }.sorted { $0.id < $1.id }
    }

    private let volume = HAL.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                     kAudioObjectPropertyScopeOutput)
    private let balance = HAL.address(kAudioHardwareServiceDeviceProperty_VirtualMainBalance,
                                      kAudioObjectPropertyScopeOutput)
    private let mute = HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
    private let nominalSampleRate = HAL.address(kAudioDevicePropertyNominalSampleRate)
    private let inputGain = HAL.address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput)

    func exclusiveOwnerPID(_ uid: String, direction: Direction) -> Int32? {
        guard let id = try? resolve(uid, for: direction) else { return nil }
        return try? HAL.read(id, HAL.address(kAudioDevicePropertyHogMode), initial: Int32(-1))
    }

    func inspectDevice(_ uid: String, direction: Direction) throws -> DeviceInspection {
        let id = try resolve(uid, for: direction)
        let current = try? HAL.read(id, nominalSampleRate, initial: Float64(0))
        let hog = try? HAL.read(id, HAL.address(kAudioDevicePropertyHogMode), initial: Int32(-1))
        let ranges = (try? HAL.sampleRateRanges(id)) ?? []
        let commonRates: [Double] = [8_000, 16_000, 24_000, 32_000, 44_100, 48_000, 88_200, 96_000, 176_400, 192_000]
        let candidates = commonRates + ranges.flatMap { [$0.mMinimum, $0.mMaximum] }
        let supported = Set(candidates.filter { candidate in
            candidate.isFinite && candidate > 0 && ranges.contains {
                $0.mMinimum <= candidate && candidate <= $0.mMaximum
            }
        })
        let locked = (hog ?? -1) > 0 && hog != ProcessInfo.processInfo.processIdentifier
        let gain = direction == .input ? (try? HAL.read(id, inputGain, initial: Float32(0))).map { Double($0) } : nil
        return DeviceInspection(sampleRate: current, supportedRates: supported.sorted(),
                                canSetSampleRate: !locked && HAL.writable(id, nominalSampleRate),
                                hogPID: locked ? hog : nil, inputGain: gain,
                                canSetInputGain: direction == .input && !locked && HAL.writable(id, inputGain))
    }

    func setSampleRate(_ rate: Double, on uid: String, direction: Direction) throws -> DeviceInspection {
        let inspected = try inspectDevice(uid, direction: direction)
        guard inspected.canSetSampleRate, inspected.supportedRates.contains(rate) else { throw BackendError.unsupported }
        try HAL.write(resolve(uid, for: direction), nominalSampleRate, value: rate)
        let after = try inspectDevice(uid, direction: direction)
        guard let observed = after.sampleRate, abs(observed - rate) < 0.5 else { throw BackendError.verificationFailed }
        return after
    }

    func setInputGain(_ gain: Double, on uid: String) throws -> DeviceInspection {
        let inspected = try inspectDevice(uid, direction: .input)
        guard inspected.canSetInputGain else { throw BackendError.unsupported }
        try HAL.write(resolve(uid, for: .input), inputGain, value: Float32(gain))
        let after = try inspectDevice(uid, direction: .input)
        guard let observed = after.inputGain, abs(observed - gain) <= 0.03 else {
            throw BackendError.verificationFailed
        }
        return after
    }

    func outputControls(_ uid: String) throws -> OutputControls {
        let id = try resolve(uid, for: .output)
        return OutputControls(volume: try? Double(HAL.read(id, volume, initial: Float32(0))),
                              balance: try? Double(HAL.read(id, balance, initial: Float32(0))),
                              muted: (try? HAL.read(id, mute, initial: UInt32(0))).map { $0 != 0 },
                              canSetVolume: HAL.writable(id, volume),
                              canSetBalance: HAL.writable(id, balance),
                              canSetMute: HAL.writable(id, mute))
    }

    func setOutputVolume(_ value: Double, on uid: String) throws -> OutputControls {
        let id = try resolve(uid, for: .output)
        try writeControl(Float32(value), at: volume, id: id)
        let after = try outputControls(uid)
        guard let verified = after.volume, abs(verified - value) <= 0.03 else {
            throw BackendError.verificationFailed
        }
        return after
    }

    func setOutputBalance(_ value: Double, on uid: String) throws -> OutputControls {
        let id = try resolve(uid, for: .output)
        try writeControl(Float32(value), at: balance, id: id)
        let after = try outputControls(uid)
        guard let verified = after.balance, abs(verified - value) <= 0.03 else {
            throw BackendError.verificationFailed
        }
        return after
    }

    func setOutputMute(_ muted: Bool, on uid: String) throws -> OutputControls {
        let id = try resolve(uid, for: .output)
        try writeControl(UInt32(muted ? 1 : 0), at: mute, id: id)
        let after = try outputControls(uid)
        guard after.muted == muted else { throw BackendError.verificationFailed }
        return after
    }

    func alertVolume() -> Double? {
        if let value = CFPreferencesCopyValue(
            "com.apple.sound.beep.volume" as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? NSNumber {
            return min(1, max(0, value.doubleValue))
        }
        guard let systemOutput = try? HAL.read(
            HAL.system,
            HAL.address(kAudioHardwarePropertyDefaultSystemOutputDevice),
            initial: AudioObjectID(0)
        ), systemOutput != 0 else { return nil }
        return try? Double(HAL.read(systemOutput, volume, initial: Float32(0)))
    }

    func setAlertVolume(_ value: Double) throws -> Double {
        let clamped = min(1, max(0, value))
        CFPreferencesSetValue(
            "com.apple.sound.beep.volume" as CFString,
            NSNumber(value: Float(clamped)),
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        )
        CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        )
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.apple.sound.beep.volumeChanged"),
            object: nil
        )
        return alertVolume() ?? clamped
    }

    private func writeControl<T: BitwiseCopyable>(_ value: T, at address: AudioObjectPropertyAddress,
                                                 id: AudioObjectID) throws {
        guard HAL.writable(id, address) else { throw BackendError.unsupported }
        try HAL.write(id, address, value: value)
    }

    var microphonePermission: MicrophonePermission {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .authorized
        case .notDetermined: .undetermined
        case .denied, .restricted: .denied
        @unknown default: .unavailable
        }
    }

    func inputIsMuted(_ uid: String) -> Bool? {
        guard let id = try? resolve(uid, for: .input) else { return nil }
        let address = HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        return (try? HAL.read(id, address, initial: UInt32(0))).map { $0 != 0 }
    }

    func canSetInputMute(_ uid: String) -> Bool {
        guard let id = try? resolve(uid, for: .input), inputIsMuted(uid) != nil else { return false }
        return HAL.writable(id, HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput))
    }

    func setInputMute(_ muted: Bool, on uid: String) throws {
        let id = try resolve(uid, for: .input)
        let address = HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        guard canSetInputMute(uid) else { throw BackendError.unsupported }
        try writeControl(UInt32(muted ? 1 : 0), at: address, id: id)
        guard inputIsMuted(uid) == muted else { throw BackendError.verificationFailed }
    }

    func testMicrophone(_ uid: String) async throws -> Double {
        _ = try resolve(uid, for: .input)
        if microphonePermission == .undetermined { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        try Task.checkCancellation()
        guard microphonePermission == .authorized else { throw BackendError.permissionDenied }
        return try await performTest(uid, direction: .input)
    }

    func playTestTone(_ uid: String) async throws {
        _ = try await performTest(uid, direction: .output)
    }

    private func performTest(_ uid: String, direction: Direction) async throws -> Double {
        while let lingering = retainedTests.first {
            try lingering.close()
            retainedTests.removeFirst()
        }
        let device = try resolve(uid, for: direction)
        let activeScope = direction == .input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
        let disabledScope = direction == .input ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
        let streams = try HAL.streams(device, activeScope)
        guard streams.count == 1, let stream = streams.first else { throw BackendError.unsupported }
        let format = try HAL.floatFormat(stream, kAudioStreamPropertyVirtualFormat)
        let disabledStreams = try HAL.streams(device, disabledScope)
        let io = try AudioIO(device: device, rate: format.mSampleRate, mode: direction == .input ? 1 : 2)
        retainedTests.append(io)
        let result: Result<Double, Error>
        do {
            try io.install()
            if !disabledStreams.isEmpty {
                try io.disableStreams(scope: disabledScope, count: disabledStreams.count)
            }
            guard try resolve(uid, for: direction) == device else { throw BackendError.staleObservation }
            try io.start()
            io.enabled = true
            for _ in 0..<(direction == .input ? 12 : 7) {
                try await Task.sleep(for: .milliseconds(100))
                guard try resolve(uid, for: direction) == device, !io.failed else {
                    throw BackendError.verificationFailed
                }
                if direction == .input, microphonePermission != .authorized {
                    throw BackendError.permissionDenied
                }
            }
            let minimumFrames = direction == .output ? UInt64(format.mSampleRate * 0.45) : 1
            guard io.frames >= minimumFrames else { throw BackendError.verificationFailed }
            result = .success(Double(io.peak))
        } catch { result = .failure(error) }
        try io.close()
        retainedTests.removeLast()
        return try result.get()
    }
}

@MainActor
final class AudioIO {
    private let device: AudioObjectID
    private let io: OpaquePointer
    private var token: AudioDeviceIOProcID?
    private var started = false
    private var released = false

    init(device: AudioObjectID, rate: Double, mode: UInt32, outputCount: UInt32 = 1) throws {
        guard let io = ad_io_create(rate, mode, outputCount) else { throw BackendError.unsupported }
        self.device = device
        self.io = io
    }

    var failed: Bool { released || ad_io_failed(io) }
    var frames: UInt64 { released ? 0 : ad_io_frames(io) }
    var peak: Float { released ? 0 : ad_io_peak(io) }
    func healthSample(sessionID: UUID, rate: Double, delay: Int, watchdog: Bool) -> EngineHealthSample? {
        guard !released else { return nil }
        var counters = ADIOHealth()
        guard ad_io_health(io, &counters) else { return nil }
        return EngineHealthSample(sessionID: sessionID, sampleRate: rate,
            configuredDelayMS: delay, frames: counters.frames, callbacks: counters.callbacks,
            invalidBuffers: counters.invalidBuffers, timestampGaps: counters.timestampGaps,
            estimatedMissingFrames: counters.missingFrames, overBudget: counters.overBudget,
            timedCallbacks: counters.timedCallbacks, peakRenderMicros: counters.peakRenderMicros,
            recordingDroppedFrames: counters.recordingDroppedFrames, watchdogTriggered: watchdog)
    }
    func listeningMeter(sessionID: UUID, rate: Double) -> ListeningMeterSample? {
        guard !released, enabled, !failed, let dsp = ad_io_dsp(io) else { return nil }
        var meter = ADListeningMeter(frames: 0, activeFrames: 0, limitedFrames: 0, energyMicrounits: 0, blockPeak: 0)
        guard ad_dsp_listening_meter(dsp, &meter) else { return nil }
        return ListeningMeterSample(sessionID: sessionID, rate: rate, frames: meter.frames,
                                    activeFrames: meter.activeFrames, limitedFrames: meter.limitedFrames,
                                    energyMicrounits: meter.energyMicrounits, blockPeak: Double(meter.blockPeak))
    }
    var recordingRing: OpaquePointer? { released ? nil : ad_io_recording(io) }
    var enabled: Bool = false {
        didSet { if !released { ad_io_enable(io, enabled) } }
    }

    func install() throws {
        try HAL.check(ad_io_install(device, io, &token))
        guard token != nil else { throw BackendError.verificationFailed }
    }

    func disableStreams(scope: AudioObjectPropertyScope, count: Int) throws {
        guard let token else { throw BackendError.verificationFailed }
        try HAL.check(ad_io_disable_streams(device, token, scope, UInt32(count)))
    }

    func start() throws {
        guard let token else { throw BackendError.verificationFailed }
        try HAL.check(AudioDeviceStart(device, token))
        started = true
    }

    func setParameters(_ request: MixerRequest) throws {
        guard let dsp = ad_io_dsp(io) else { throw BackendError.unsupported }
        let filters = request.equalizer.filters.map {
            ADEQFilter(kind: $0.kind.rawValue, frequency: $0.frequency, gain: $0.gain, quality: $0.quality)
        }
        guard filters.withUnsafeBufferPointer({
            ad_dsp_set_filters(dsp, $0.baseAddress, $0.count,
                               request.equalizer.effectivePreamp, request.equalizer.bypassed)
        }) else { throw BackendError.invalidSettings }
        guard request.voiceClarity.isValid,
              ad_dsp_set_voice_clarity(dsp, request.voiceClarity.mode.rawValue,
                                       Float(request.voiceClarity.strength)) else { throw BackendError.invalidSettings }
        guard request.normalization.isValid,
              ad_dsp_set_normalization(dsp, request.normalization.enabled,
                                       Float(request.normalization.targetDBFS)) else { throw BackendError.invalidSettings }
        guard request.spatial.isValid,
              ad_dsp_set_spatial(dsp, request.spatial.enabled, Float(request.spatial.width),
                                 Float(request.spatial.crossfeed), Float(request.spatial.ambience)) else {
            throw BackendError.invalidSettings
        }
        guard request.bassEnhancement.isValid,
              ad_dsp_set_bass(dsp, request.bassEnhancement.enabled, Float(request.bassEnhancement.frequency),
                              Float(request.bassEnhancement.bassDB), Float(request.bassEnhancement.subDB)) else {
            throw BackendError.invalidSettings
        }
        guard request.stereoBalance.isValid,
              ad_dsp_set_stereo_balance(dsp, Float(request.stereoBalance.left), Float(request.stereoBalance.right)) else {
            throw BackendError.invalidSettings
        }
        guard request.monoAudio.isValid,
              ad_dsp_set_mono(dsp, request.monoAudio.mode.rawValue, Float(request.monoAudio.rightWeight)) else {
            throw BackendError.invalidSettings
        }
        guard request.listeningLimit.isValid,
              ad_dsp_set_listening_limit(dsp, request.listeningLimit.enabled,
                                        Float(request.listeningLimit.peakDBFS)) else { throw BackendError.invalidSettings }
        guard request.audioDelay.isValid,
              ad_dsp_set_delay(dsp, UInt32(request.audioDelay.milliseconds)) else {
            throw BackendError.unsupported
        }
        ad_dsp_set_boosted_gain(dsp, Float(request.gain))
    }

    func close() throws {
        guard !released else { return }
        enabled = false
        if let token {
            if started, AudioDeviceStop(device, token) == noErr { started = false }
            try HAL.check(AudioDeviceDestroyIOProcID(device, token))
            self.token = nil
        }
        ad_io_destroy(io)
        released = true
    }

    /// Only after HAL confirms destruction of the device that owned this callback.
    func deviceWasDestroyed() {
        guard !released else { return }
        ad_io_destroy(io)
        token = nil
        released = true
    }
}
#endif
