#if os(macOS)
import CoreAudio
import Foundation
import AuralDockCore

@MainActor
final class ProcessTapMixer: AudioMixer {
    private let hal: CoreAudioHAL
    private var sessions: [String: TapSession] = [:]
    private var retiring: [TapSession] = []
    private let recorder = PlaybackRecorder()
    private var lastFailedSamples: [String: EngineHealthSample] = [:]

    init(hal: CoreAudioHAL) { self.hal = hal }

    func apply(_ request: MixerRequest) throws {
        try drainRetiring()
        let processes = request.processes.sorted { $0.id < $1.id }
        let outputUIDs = [request.outputUID] + request.additionalOutputUIDs
        let outputs = try outputUIDs.map { try hal.resolve($0, for: .output) }
        let rates = try outputs.map { try TapSession.outputFormat($0).mSampleRate }
        // Preserve the existing same-rate path on devices where nominal-rate
        // metadata is unavailable; an experimental negotiation must read it.
        let nominalRates = try outputs.enumerated().map { index, output -> Double in
            if request.experimentalMixedRates {
                return try HAL.read(output, HAL.address(kAudioDevicePropertyNominalSampleRate), initial: Float64(0))
            }
            return rates[index]
        }
        let plan = try MixedRateRoutingPlan(outputUIDs: outputUIDs, streamRates: rates,
                                           nominalRates: nominalRates, optedIn: request.experimentalMixedRates)
        let old = sessions[request.bundleID]
        let sourceIDs = processes.map(\.id)
        let identities = processes.map(\.pid)
        // Do not silently recreate an active mixed-rate route after hardware renegotiates.
        if let old, old.plan.requiresConversion, old.outputUIDs == outputUIDs, old.plan != plan {
            old.pause()
            throw BackendError.verificationFailed
        }
        if let old, old.sourceIDs == sourceIDs, old.identities == identities, old.outputs == outputs,
           old.outputUIDs == outputUIDs, old.plan == plan,
           !old.isFailed {
            do { try old.update(request); lastFailedSamples.removeValue(forKey: request.bundleID) }
            catch { if let sample = old.healthSample { lastFailedSamples[request.bundleID] = sample }; throw error }
            return
        }

        guard processes.contains(where: \.isPlaying) ||
              (old?.hasRendered == true && old?.sourceIDs == sourceIDs && old?.identities == identities) else {
            if let old {
                if recorder.activeBundleID == request.bundleID { recorder.stop(reason: "Playback source unavailable") }
                old.pause()
                if old.sourceIDs != sourceIDs || old.identities != identities {
                    try release(request.bundleID)
                }
            }
            return
        }
        guard let bundleIDs = try? hal.processes(),
              processes.allSatisfy({ target in
                  bundleIDs.contains { $0.id == target.id && $0.pid == target.pid && $0.bundleID == request.bundleID }
              }) else { throw BackendError.processUnavailable }

        if recorder.activeBundleID == request.bundleID {
            recorder.stop(reason: "Audio route or source changed")
        }
        old?.pause()
        let next = TapSession(outputs: outputs, outputUIDs: outputUIDs, sourceIDs: sourceIDs,
                              identities: identities, plan: plan)
        do {
            try next.open(request)
            if let old {
                try old.close()
                sessions.removeValue(forKey: request.bundleID)
            }
            sessions[request.bundleID] = next
            try next.update(request)
            lastFailedSamples.removeValue(forKey: request.bundleID)
        } catch let failure {
            if let sample = next.healthSample { lastFailedSamples[request.bundleID] = sample }
            next.pause()
            retiring.append(next)
            try drainRetiring()
            throw failure
        }
    }

    func suspend(_ bundleID: String) {
        if recorder.activeBundleID == bundleID { recorder.stop(reason: "Audio route suspended") }
        sessions[bundleID]?.pause()
    }

    var recordingStatus: PlaybackRecordingStatus? { recorder.status }

    func startRecording(_ bundleID: String) throws {
        guard let session = sessions[bundleID], session.health == .rendering,
              let ring = session.recordingRing else { throw BackendError.unsupported }
        try recorder.start(bundleID: bundleID, ring: ring, rate: session.rate)
    }

    func stopRecording() { recorder.stop() }
    func deleteRecording(_ url: URL) throws { try recorder.delete(url) }

    func release(_ bundleID: String) throws {
        if recorder.activeBundleID == bundleID { recorder.stop(reason: "Audio tap released") }
        if let old = sessions[bundleID] {
            old.pause()
            try old.close()
            sessions.removeValue(forKey: bundleID)
        }
        try drainRetiring()
    }

    func releaseAll() throws {
        recorder.stop(reason: "Audio engine stopped")
        for session in sessions.values { session.pause() }
        for bundle in Array(sessions.keys) {
            do {
                try sessions[bundle]?.close()
                sessions.removeValue(forKey: bundle)
            } catch { continue }
        }
        try drainRetiring()
        guard sessions.isEmpty else { throw BackendError.cleanupFailed }
        lastFailedSamples.removeAll()
    }

    func health(_ bundleID: String) -> MixerHealth? { sessions[bundleID]?.health }
    func playbackPeak(_ bundleID: String) -> Double? { sessions[bundleID]?.playbackPeak }
    func listeningMeter(_ bundleID: String) -> ListeningMeterSample? { sessions[bundleID]?.listeningMeter }
    func engineHealth(_ bundleID: String) -> EngineHealthSample? { lastFailedSamples[bundleID] ?? sessions[bundleID]?.healthSample }
    func clearEngineHealth(_ bundleID: String) { lastFailedSamples.removeValue(forKey: bundleID) }

    private func drainRetiring() throws {
        retiring = retiring.filter { session in
            do { try session.close(); return false }
            catch { return true }
        }
        if !retiring.isEmpty { throw BackendError.cleanupFailed }
    }
}

@MainActor
private final class TapSession {
    private let listeningSessionID = UUID()
    let outputs: [AudioObjectID]
    let outputUIDs: [String]
    let sourceIDs: [AudioObjectID]
    let identities: [Int32]
    let rate: Double
    let plan: MixedRateRoutingPlan
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var io: AudioIO?
    private var configured: MixerRequest?
    private var lastFrameCount: UInt64 = 0
    private var lastProgress: ContinuousClock.Instant = .now
    private var started = false
    private var closing = false
    private var watchdogTriggered = false
    var healthSample: EngineHealthSample? {
        io?.healthSample(sessionID: listeningSessionID, rate: rate,
                         delay: configured?.audioDelay.milliseconds ?? 0, watchdog: watchdogTriggered)
    }

    init(outputs: [AudioObjectID], outputUIDs: [String], sourceIDs: [AudioObjectID], identities: [Int32], plan: MixedRateRoutingPlan) {
        self.outputs = outputs
        self.outputUIDs = outputUIDs
        self.sourceIDs = sourceIDs
        self.identities = identities
        self.rate = plan.primaryRate
        self.plan = plan
    }

    static func outputFormat(_ output: AudioObjectID) throws -> AudioStreamBasicDescription {
        // The first tap prototype supports dedicated stereo outputs only.
        let outputs = try HAL.streams(output, kAudioObjectPropertyScopeOutput)
        guard try HAL.streams(output, kAudioObjectPropertyScopeInput).isEmpty,
              outputs.count == 1, let stream = outputs.first else {
            throw BackendError.unsupported
        }
        let format = try HAL.floatFormat(stream, kAudioStreamPropertyVirtualFormat)
        guard format.mChannelsPerFrame == 2 else { throw BackendError.unsupported }
        return format
    }

    var recordingRing: OpaquePointer? { io?.recordingRing }

    var hasRendered: Bool { (io?.frames ?? 0) > 0 }
    var isFailed: Bool { closing || io?.failed == true }

    var listeningMeter: ListeningMeterSample? {
        guard health == .rendering else { return nil }
        return io?.listeningMeter(sessionID: listeningSessionID, rate: rate)
    }

    var playbackPeak: Double? {
        guard health == .rendering, let io, !io.failed else { return nil }
        return Double(io.peak)
    }

    var health: MixerHealth {
        if isFailed { return .failed }
        guard let io, io.enabled else { return .paused }
        return io.frames > 0 ? .rendering : .waitingForAudio
    }

    func open(_ request: MixerRequest) throws {
        guard !sourceIDs.isEmpty, let primaryUID = outputUIDs.first else { throw BackendError.processUnavailable }
        let description = CATapDescription(stereoMixdownOfProcesses: sourceIDs)
        description.name = "AuralDock playback"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try HAL.check(AudioHardwareCreateProcessTap(description, &tap))
        let tapUID = try HAL.string(tap, kAudioTapPropertyUID)
        let tapFormat = try HAL.floatFormat(tap, kAudioTapPropertyFormat)
        guard tapFormat.mChannelsPerFrame == 2,
              (plan.requiresConversion || MixedRateRoutingPlan.sameRate(tapFormat.mSampleRate, rate)) else {
            throw BackendError.unsupported
        }
        let configuration: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AuralDock private playback",
            kAudioAggregateDeviceUIDKey: "com.auraldock.private.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: primaryUID,
            kAudioAggregateDeviceSubDeviceListKey: outputUIDs.map { uid in
                [kAudioSubDeviceUIDKey: uid, kAudioSubDeviceDriftCompensationKey: uid != primaryUID]
            },
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        try HAL.check(AudioHardwareCreateAggregateDevice(configuration as CFDictionary, &aggregate))
        let inputs = try HAL.streams(aggregate, kAudioObjectPropertyScopeInput)
        let outputs = try HAL.streams(aggregate, kAudioObjectPropertyScopeOutput)
        guard inputs.count == 1, outputs.count == outputUIDs.count, let input = inputs.first else {
            throw BackendError.unsupported
        }
        for stream in [input] + outputs {
            let format = try HAL.floatFormat(stream, kAudioStreamPropertyVirtualFormat)
            guard format.mChannelsPerFrame == 2, MixedRateRoutingPlan.sameRate(format.mSampleRate, rate) else { throw BackendError.unsupported }
        }
        if plan.requiresConversion { try verifyMixedRateNegotiation() }
        let io = try AudioIO(device: aggregate, rate: rate, mode: 0, outputCount: UInt32(outputs.count))
        self.io = io
        try io.install()
        try io.setParameters(request)
        try io.start()
        if plan.requiresConversion { try verifyMixedRateNegotiation() }
        configured = request
    }

    /// Verify the common callback domain and negotiated composition before
    /// enabling rendering. Core Audio owns the SRC and drift compensation.
    private func verifyMixedRateNegotiation() throws {
        let active = try HAL.ids(aggregate, HAL.address(kAudioAggregateDevicePropertyActiveSubDeviceList))
        guard active.count == outputUIDs.count, Set(active).count == active.count else { throw BackendError.verificationFailed }
        let composition = try HAL.aggregateComposition(aggregate)
        guard let primary = composition[kAudioAggregateDeviceMainSubDeviceKey] as? String,
              let list = composition[kAudioAggregateDeviceSubDeviceListKey] as? [[String: Any]],
              let tapList = composition[kAudioAggregateDeviceTapListKey] as? [[String: Any]],
              tapList.count == 1,
              let tapDrift = tapList[0][kAudioSubTapDriftCompensationKey] as? NSNumber,
              tapDrift.boolValue else { throw BackendError.verificationFailed }
        var flags: [String: Bool] = [:]
        for row in list {
            guard let uid = row[kAudioSubDeviceUIDKey] as? String, flags[uid] == nil else {
                throw BackendError.verificationFailed
            }
            // A missing drift key on the primary is equivalent to disabled.
            if let flag = row[kAudioSubDeviceDriftCompensationKey] as? NSNumber {
                flags[uid] = flag.boolValue
            } else if uid == primary { flags[uid] = false }
            else { throw BackendError.verificationFailed }
        }
        let currentRates = try self.outputs.map { try HAL.read($0, HAL.address(kAudioDevicePropertyNominalSampleRate), initial: Float64(0)) }
        let currentStreams = try self.outputs.map { try Self.outputFormat($0).mSampleRate }
        let aggregateRate = try HAL.read(aggregate, HAL.address(kAudioDevicePropertyNominalSampleRate), initial: Float64(0))
        let ins = try HAL.streams(aggregate, kAudioObjectPropertyScopeInput)
        let outs = try HAL.streams(aggregate, kAudioObjectPropertyScopeOutput)
        let formats = try (ins + outs).map { try HAL.floatFormat($0, kAudioStreamPropertyVirtualFormat) }
        guard ins.count == 1, outs.count == outputUIDs.count,
              formats.allSatisfy({ $0.mChannelsPerFrame == 2 }),
              plan.accepts(primaryUID: primary, driftFlags: flags, aggregateRate: aggregateRate,
                           callbackRates: formats.map(\.mSampleRate), physicalRates: currentRates,
                           physicalStreamRates: currentStreams) else { throw BackendError.verificationFailed }
    }

    func update(_ request: MixerRequest) throws {
        guard let io, !isFailed else { throw BackendError.verificationFailed }
        if plan.requiresConversion {
            do { try verifyMixedRateNegotiation() }
            catch { pause(); throw error }
        }
        let frames = io.frames
        if !started || frames != lastFrameCount {
            lastFrameCount = frames
            lastProgress = .now
        } else if (frames == 0 || request.processes.contains(where: \.isPlaying)),
                  lastProgress.duration(to: .now) > .seconds(2) {
            watchdogTriggered = true
            throw BackendError.verificationFailed
        }
        if configured?.gain != request.gain || configured?.equalizer != request.equalizer ||
            configured?.voiceClarity != request.voiceClarity || configured?.normalization != request.normalization || configured?.spatial != request.spatial || configured?.bassEnhancement != request.bassEnhancement || configured?.stereoBalance != request.stereoBalance || configured?.monoAudio != request.monoAudio || configured?.listeningLimit != request.listeningLimit || configured?.audioDelay != request.audioDelay {
            try io.setParameters(request)
        }
        configured = request
        started = true
        io.enabled = true
    }

    func pause() {
        io?.enabled = false
        started = false
    }

    func close() throws {
        pause()
        closing = true
        if let io {
            do { try io.close(); self.io = nil }
            catch { /* Keep the callback context until HAL destroys its aggregate. */ }
        }
        if aggregate != kAudioObjectUnknown {
            let status = AudioHardwareDestroyAggregateDevice(aggregate)
            let gone = status == kAudioHardwareBadObjectError &&
                ((try? HAL.ids(HAL.system, HAL.address(kAudioHardwarePropertyDevices)))?.contains(aggregate) == false)
            if status == noErr || gone {
                io?.deviceWasDestroyed()
                io = nil
                aggregate = kAudioObjectUnknown
            }
        }
        if tap != kAudioObjectUnknown {
            let status = AudioHardwareDestroyProcessTap(tap)
            let gone = status == kAudioHardwareBadObjectError &&
                ((try? HAL.ids(HAL.system, HAL.address(kAudioHardwarePropertyTapList)))?.contains(tap) == false)
            if status == noErr || gone { tap = kAudioObjectUnknown }
        }
        guard tap == kAudioObjectUnknown, aggregate == kAudioObjectUnknown else { throw BackendError.cleanupFailed }
    }
}
#endif
