import Foundation
import Testing
@testable import AuralDockCore

@MainActor
private final class TestHAL: AudioHardware {
    var devices = [
        Endpoint(id: "usb-mic-private", name: "Desk microphone", transport: .usb, inputChannels: 1, outputChannels: 0),
        Endpoint(id: "bt", name: "Headset", transport: .bluetooth, inputChannels: 1, outputChannels: 2),
        Endpoint(id: "speaker", name: "Built-in Speakers", transport: .builtIn, inputChannels: 0, outputChannels: 2),
        Endpoint(id: "wired", name: "Wired headphones", transport: .wired, inputChannels: 0, outputChannels: 2),
    ]
    var routes = Routes(input: "usb-mic-private", output: "bt")
    var writes: [RouteChange] = []
    var exclusiveOwners: [String: Int32] = [:]
    func exclusiveOwnerPID(_ uid: String, direction: Direction) -> Int32? { exclusiveOwners[uid] }
    var failOutput = false
    var failInput = false
    var unknown = false
    var mutedInput: String?
    var hardwareMuted: Set<String> = []
    var microphoneNoiseStatus: MicrophoneNoiseStatus?
    var microphoneNoiseStarts = 0
    var writableMicrophones: Set<String> = []
    var muteFailures: Set<String> = []
    var onMicStart: (() -> Void)?
    var audioProcesses = [AudioProcess(id: 42, pid: 100, bundleID: "example.player", isPlaying: true)]

    func inventory() throws -> Inventory {
        if unknown { throw BackendError.verificationFailed }
        return Inventory(devices: devices, routes: routes)
    }

    func setDefault(_ uid: String, for direction: Direction) throws {
        writes.append(RouteChange(direction: direction, fromUID: routes[direction], toUID: uid))
        if direction == .output {
            if failOutput { throw BackendError.hardware(-1) }
            routes.output = uid
        } else {
            if failInput { throw BackendError.hardware(-1) }
            routes.input = uid
        }
    }

    func processes() throws -> [AudioProcess] { audioProcesses }
    func inputIsMuted(_ uid: String) -> Bool? { mutedInput == uid || hardwareMuted.contains(uid) }
    func canSetInputMute(_ uid: String) -> Bool { writableMicrophones.contains(uid) }
    func setInputMute(_ muted: Bool, on uid: String) throws {
        guard writableMicrophones.contains(uid), !muteFailures.contains(uid) else { throw BackendError.unsupported }
        if muted { hardwareMuted.insert(uid) } else { hardwareMuted.remove(uid) }
    }

    func startMicrophoneNoise(source: String, destination: String, strength: Double) async throws {
        microphoneNoiseStarts += 1
        microphoneNoiseStatus = MicrophoneNoiseStatus(state: .active, sourceUID: source, destinationUID: destination)
    }
    func stopMicrophoneNoise() throws {
        microphoneNoiseStatus = nil
    }
    func setMicrophoneNoiseStrength(_ strength: Double) throws {}
    func testMicrophone(_ uid: String) async throws -> Double {
        onMicStart?()
        try await Task.sleep(for: .seconds(1))
        return 0.2
    }
}

@MainActor
private final class TestMixer: AudioMixer {
    var requests: [String: MixerRequest] = [:]
    var paused: Set<String> = []
    var failApplyFor: Set<String> = []
    var healthSamples: [String: EngineHealthSample] = [:]
    func engineHealth(_ bundleID: String) -> EngineHealthSample? { healthSamples[bundleID] }
    func clearEngineHealth(_ bundleID: String) { healthSamples.removeValue(forKey: bundleID) }
    func apply(_ request: MixerRequest) throws {
        if failApplyFor.contains(request.bundleID) { throw BackendError.verificationFailed }
        requests[request.bundleID] = request
        paused.remove(request.bundleID)
    }
    func suspend(_ bundleID: String) { paused.insert(bundleID) }
    func release(_ bundleID: String) throws {
        requests.removeValue(forKey: bundleID)
        healthSamples.removeValue(forKey: bundleID)
        paused.remove(bundleID)
    }
    func releaseAll() throws { requests.removeAll(); paused.removeAll() }
    func health(_ bundleID: String) -> MixerHealth? {
        if paused.contains(bundleID) { return .paused }
        return requests[bundleID] == nil ? nil : .rendering
    }
}

@MainActor
struct AudioBackendTests {
    @Test func microphoneNoiseRequiresLoopbackAndStopsOnPrivacyActions() async throws {
        let hardware = TestHAL()
        hardware.devices.append(Endpoint(id: "loop", name: "Loopback", transport: .virtual, inputChannels: 2, outputChannels: 2))
        let backend = AudioBackend(hardware: hardware, store: try LocalStore())
        do {
            try await backend.startMicrophoneNoise(source: "usb-mic-private", destination: "speaker", strength: 0.8)
            Issue.record("Physical speaker must not receive microphone forwarding")
        } catch {}
        #expect(hardware.microphoneNoiseStarts == 0)
        try await backend.startMicrophoneNoise(source: "usb-mic-private", destination: "loop", strength: 0.8)
        #expect(backend.microphoneNoiseStatus?.capturesAudio == true)
        _ = try backend.muteConnectedMicrophones()
        #expect(backend.microphoneNoiseStatus == nil)
        try await backend.startMicrophoneNoise(source: "usb-mic-private", destination: "loop", strength: 0.5)
        try backend.emergencyBypass()
        #expect(backend.microphoneNoiseStatus == nil)
    }

    @Test func muteAllReportsUnsupportedAndNeverUnmutes() throws {
        let hardware = TestHAL()
        hardware.writableMicrophones = ["usb-mic-private"]
        let backend = AudioBackend(hardware: hardware, store: try LocalStore())
        let report = try backend.muteConnectedMicrophones()
        #expect(report.muted == ["usb-mic-private"])
        #expect(report.unsupported == ["bt"])
        #expect(!report.allVerified)
        #expect(hardware.hardwareMuted.contains("usb-mic-private"))
        #expect(backend.mode == .manualHold)
        _ = try backend.muteConnectedMicrophones()
        #expect(hardware.hardwareMuted.contains("usb-mic-private"))
        try backend.setMicrophoneMute(false, on: "usb-mic-private")
        #expect(!hardware.hardwareMuted.contains("usb-mic-private"))
    }

    @Test func lostOutputUsesOnlyApprovedFallback() throws {
        let hardware = TestHAL()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store)
        var settings = store.settings
        settings.profiles[0].outputFallbacks = [
            Fallback(uid: "speaker"), Fallback(uid: "wired", approvedForPrivateAudio: true),
        ]
        try backend.updateSettings(settings)
        backend.refresh()
        hardware.devices.removeAll { $0.id == "bt" }
        hardware.routes.output = "speaker"
        let state = backend.refresh()
        #expect(state.inventory?.routes.output == "wired")
        #expect(hardware.writes.map(\.toUID) == ["wired"])
        #expect(store.incidents().last?.result == .approvedFallback)
    }

    @Test func missingPrivateRouteHoldsFollowDefaultMix() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        try backend.enableMixing(for: "example.player")
        #expect(backend.refresh().mixer["example.player"] == .rendering)
        hardware.devices.removeAll { $0.id == "bt" }
        hardware.routes.output = "speaker"
        hardware.routes.input = nil
        let state = backend.refresh()
        #expect(state.issues.contains(.outputMissing))
        #expect(state.mixer["example.player"] == .paused)
        #expect(mixer.requests["example.player"]?.outputUID == "bt")
        #expect(hardware.writes.isEmpty)
        hardware.routes.output = "wired"
        let secondFallback = backend.refresh()
        #expect(secondFallback.issues.contains(.outputMissing))
        #expect(secondFallback.mixer["example.player"] == .paused)
        #expect(hardware.writes.isEmpty)
        let profile = try backend.previewProfile("music")
        try backend.applyProfile(profile.id)
        #expect(backend.refresh().mixer["example.player"] == .paused)
        try backend.selectDefault("wired", for: .output)
        #expect(backend.refresh().mixer["example.player"] == .rendering)
        #expect(mixer.requests["example.player"]?.outputUID == "wired")
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
        #expect(backend.refresh().mode == .bypassed)
    }

    @Test func explicitAdditionalOutputsSuspendAndRestoreAfterDisconnect() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let wired = try #require(hardware.devices.first { $0.id == "wired" })
        var settings = store.settings
        settings.profiles[0].appMixes["example.player"] = AppMix(additionalOutputUIDs: ["wired"], boost: .double)
        try backend.updateSettings(settings)
        try backend.enableMixing(for: "example.player")
        backend.refresh()
        #expect(mixer.requests["example.player"]?.additionalOutputUIDs == ["wired"])
        #expect(mixer.requests["example.player"]?.gain == 2)
        hardware.devices.removeAll { $0.id == "wired" }
        #expect(backend.refresh().mixer["example.player"] == .paused)
        hardware.devices.append(wired)
        #expect(backend.refresh().mixer["example.player"] == .rendering)
        #expect(mixer.requests["example.player"]?.additionalOutputUIDs == ["wired"])
    }

    @Test func autoEQImportPreservesShelfGainAndPreamp() throws {
        let eq = try HeadphoneCorrection.parseParametricEQ("""
        Preamp: -5.1 dB
        Filter 1: ON LSC Fc 105 Hz Gain 2.7 dB Q 0.7
        Filter 2: OFF PK Fc 982 Hz Gain -2.3 dB Q 1.2
        Filter 3: ON PK Fc 3800 Hz Gain -4.0 dB Q 2.1
        """)
        #expect(eq.isValid)
        #expect(eq.preamp == -5.1)
        #expect(eq.filters.map(\.kind) == [.lowShelf, .peak])
        #expect(eq.graphicGains.count == 10)
    }

    @Test func bluetoothTakeoverRestoresPreferredButHonorsManualSwitch() throws {
        let hardware = TestHAL()
        let bluetooth = try #require(hardware.devices.first { $0.id == "bt" })
        hardware.devices.removeAll { $0.id == "bt" }
        hardware.routes.output = "wired"
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store)
        var settings = store.settings
        settings.profiles[0].inputUID = "usb-mic-private"
        settings.profiles[0].guardInput = true
        try backend.updateSettings(settings)
        backend.refresh()
        hardware.devices.append(bluetooth)
        hardware.routes.input = "bt"
        #expect(backend.refresh().inventory?.routes.input == "usb-mic-private")
        try backend.selectDefault("bt", for: .input)
        #expect(backend.refresh().inventory?.routes.input == "bt")
        #expect(backend.mode == .manualHold)
        backend.resumeGuard()
        #expect(backend.refresh().inventory?.routes.input == "usb-mic-private")
    }

    @Test func retriesAreBounded() throws {
        let hardware = TestHAL()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store)
        var settings = store.settings
        settings.profiles[0].inputUID = "bt"
        settings.profiles[0].guardInput = true
        try backend.updateSettings(settings)
        backend.resumeGuard()
        hardware.failInput = true
        let start = Date.now
        for second in 0..<6 { backend.refresh(at: start.addingTimeInterval(Double(second))) }
        #expect(hardware.writes.count == 2)
        #expect(backend.mode == .manualHold)
    }

    @Test func inputRecoveryHoldsWhenThePreviousMicWasMuted() throws {
        let hardware = TestHAL()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store)
        var settings = store.settings
        settings.profiles[0].inputUID = "usb-mic-private"
        settings.profiles[0].guardInput = true
        settings.profiles[0].inputFallbacks = [Fallback(uid: "bt")]
        let spare = Endpoint(id: "spare", name: "Spare mic", transport: .usb, inputChannels: 1, outputChannels: 0)
        hardware.devices.append(spare)
        hardware.mutedInput = "usb-mic-private"
        try backend.updateSettings(settings)
        backend.refresh()
        hardware.devices.removeAll { $0.id == "usb-mic-private" }
        hardware.routes.input = "spare"
        let state = backend.refresh()
        #expect(state.issues.contains(.inputMissing))
        #expect(hardware.writes.isEmpty)
        #expect(store.incidents().last?.result == .held)
    }

    @Test func failedProfileWriteRollsBackOnlyAuralDockChange() throws {
        let hardware = TestHAL()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store)
        var settings = store.settings
        settings.profiles[1].inputUID = "bt"
        settings.profiles[1].outputUID = "wired"
        try backend.updateSettings(settings)
        let preview = try backend.previewProfile("music")
        hardware.failOutput = true
        #expect(throws: BackendError.hardware(-1)) { try backend.applyProfile(preview.id) }
        #expect(hardware.routes == Routes(input: "usb-mic-private", output: "bt"))
        #expect(store.settings.activeProfileID == "work")
        #expect(hardware.writes.map(\.toUID) == ["bt", "wired", "usb-mic-private"])
    }

    @Test func previewAndUndoRejectExternalRouteChanges() throws {
        let hardware = TestHAL()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store)
        var settings = store.settings
        settings.profiles[1].outputUID = "wired"
        try backend.updateSettings(settings)
        let preview = try backend.previewProfile("music")
        hardware.routes.output = "speaker"
        #expect(throws: BackendError.staleObservation) { try backend.applyProfile(preview.id) }
        let fresh = try backend.previewProfile("music")
        try backend.applyProfile(fresh.id)
        try backend.undoProfile()
        #expect(hardware.routes.output == "speaker")
        #expect(store.settings.activeProfileID == "work")
        let second = try backend.previewProfile("music")
        try backend.applyProfile(second.id)
        hardware.routes.output = "bt"
        #expect(throws: BackendError.staleObservation) { try backend.undoProfile() }
        #expect(hardware.routes.output == "bt")
    }

    @Test func automaticMeetingMixRestoresCurrentGainAndNeverArmsOrChangesRoutes() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        var instant = ContinuousClock.now
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer, sleepClock: { instant })
        let player = "example.player"
        let call = AudioProcess(id: 43, pid: 101, bundleID: "us.zoom.xos", isPlaying: true, isRunningInput: true)
        hardware.audioProcesses.append(call)
        var settings = store.settings
        settings.profiles[0].appMixes[player] = AppMix(gain: 0.8)
        settings.profiles[0].meetingLevels[player] = 0.2
        try backend.updateSettings(settings)
        try backend.enableMixing(for: player)
        backend.configureMeetingDetection(MeetingDetectionConfiguration(enabled: true))
        #expect(backend.refresh().meetingDetection.phase == .candidate)
        #expect(mixer.requests[player]?.gain == 0.8)
        instant = instant.advanced(by: .seconds(2))
        #expect(backend.refresh().meetingDetection.phase == .active)
        #expect(mixer.requests[player]?.gain == 0.2)
        #expect(mixer.requests["us.zoom.xos"] == nil)
        #expect(hardware.writes.isEmpty)
        settings.profiles[0].appMixes[player]?.gain = 0.6
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[player]?.gain == 0.2)
        hardware.audioProcesses.removeAll { $0.bundleID == "us.zoom.xos" }
        instant = instant.advanced(by: .seconds(7))
        #expect(backend.refresh().meetingDetection.phase == .ending)
        #expect(mixer.requests[player]?.gain == 0.2)
        instant = instant.advanced(by: .seconds(1))
        #expect(backend.refresh().meetingDetection.phase == .waiting)
        #expect(mixer.requests[player]?.gain == 0.6)
        #expect(store.settings.activeProfile?.appMixes[player]?.gain == 0.6)
        #expect(hardware.writes.isEmpty)
    }

    @Test func manualMeetingOverrideAndBypassTakePrecedence() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        var instant = ContinuousClock.now
        let backend = AudioBackend(hardware: hardware, store: try LocalStore(), mixer: mixer, sleepClock: { instant })
        hardware.audioProcesses.append(AudioProcess(id: 43, pid: 101, bundleID: "us.zoom.xos", isPlaying: true, isRunningInput: true))
        #expect(backend.refresh().meetingDetection.phase == .off)
        backend.configureMeetingDetection(MeetingDetectionConfiguration(enabled: true))
        #expect(backend.refresh().meetingDetection.phase == .candidate)
        backend.setMeetingMode(false)
        instant = instant.advanced(by: .seconds(2))
        #expect(backend.refresh().meetingDetection.phase == .manualOff)
        #expect(!backend.meetingMode)
        backend.resumeAutomaticMeetingDetection()
        #expect(backend.refresh().meetingDetection.phase == .candidate)
        instant = instant.advanced(by: .seconds(2))
        #expect(backend.refresh().meetingDetection.phase == .active)
        backend.setMeetingMode(true)
        #expect(backend.refresh().meetingDetection.phase == .manualOn)
        try backend.emergencyBypass()
        #expect(backend.refresh().meetingDetection.phase == .off)
        #expect(!backend.meetingMode)
        #expect(mixer.requests.isEmpty)
    }

    @Test func mixedRatePreferencePropagatesAndFailureDoesNotReleaseHeldTap() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(additionalOutputUIDs: ["speaker"], experimentalMixedRates: true)
        try backend.updateSettings(settings)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.experimentalMixedRates == true)
        #expect(mixer.requests[bundle]?.additionalOutputUIDs == ["speaker"])
        mixer.failApplyFor.insert(bundle)
        let failure = backend.refresh()
        #expect(failure.mixer[bundle] == .failed)
        #expect(mixer.paused.contains(bundle))
        #expect(mixer.requests[bundle] != nil)
        #expect(hardware.writes.isEmpty)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
    }

    @Test(arguments: [0.25, 1.0])
    func mixerFailurePreservesAttenuationOnDefaultOutput(gain: Double) throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: gain)
        try backend.updateSettings(settings)
        try backend.enableMixing(for: bundle)
        _ = backend.refresh()
        #expect(mixer.requests[bundle]?.gain == gain)

        mixer.failApplyFor.insert(bundle)
        let snapshot = backend.refresh()
        #expect(snapshot.mixer[bundle] == .failed)
        if gain < 1 {
            #expect(mixer.paused.contains(bundle))
            #expect(mixer.requests[bundle] != nil)
        } else {
            #expect(mixer.requests[bundle] == nil)
        }
    }

    @Test func conflictScanIsReadOnlyAndIncludesArmedDestinations() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(outputUID: "speaker")
        try backend.updateSettings(settings)
        try backend.enableMixing(for: bundle)
        let requestsBefore = mixer.requests
        hardware.exclusiveOwners = ["usb-mic-private": -1, "bt": -1, "speaker": 123]
        let before = store.settings
        let report = backend.scanAudioConflicts(runningApps: [.init(pid:123,bundleID:"com.bitgapp.eqmac",name:"eqMac")], selfPID: 999)
        #expect(report.targetCount == 3)
        #expect(report.checkedCount == 3)
        #expect(report.unknownOwnershipCount == 0)
        #expect(report.findings.contains { $0.kind == .exclusiveAccess })
        #expect(report.findings.contains { $0.kind == .utilityRunning })
        #expect(hardware.writes.isEmpty)
        #expect(mixer.requests == requestsBefore)
        #expect(store.settings == before)
    }

    @Test func engineHealthRetainedOnFailedReleaseAndClearedOnRearm() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let backend = AudioBackend(hardware: hardware, store: try LocalStore(), mixer: mixer)
        let bundle = "example.player"
        #expect(backend.refresh().engineHealth.isEmpty)
        try backend.enableMixing(for: bundle)
        let id = UUID()
        let sample = EngineHealthSample(sessionID: id, sampleRate: 48000, configuredDelayMS: 100,
            frames: 512, callbacks: 2, invalidBuffers: 1, timestampGaps: 0,
            estimatedMissingFrames: 0, overBudget: 0, timedCallbacks: 1,
            peakRenderMicros: 200, recordingDroppedFrames: 0, watchdogTriggered: true)
        mixer.healthSamples[bundle] = sample
        #expect(backend.refresh().engineHealth[bundle] == sample)
        mixer.failApplyFor.insert(bundle)
        let failure = backend.refresh()
        #expect(failure.mixer[bundle] == .failed)
        #expect(failure.engineHealth[bundle] == sample)
        mixer.failApplyFor.remove(bundle)
        try backend.enableMixing(for: bundle)
        #expect(backend.refresh().engineHealth[bundle] == nil)
        try backend.emergencyBypass()
        #expect(backend.refresh().engineHealth.isEmpty)
    }

    @Test func audioDelayRequiresArmedAppAndPreservesGainAndMute() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let delay = AudioDelay(milliseconds: 125)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.4, audioDelay: delay)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.audioDelay == delay)
        #expect(mixer.requests[bundle]?.gain == 0.4)
        settings.profiles[0].appMixes[bundle]?.muted = true
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0)
        #expect(mixer.requests[bundle]?.audioDelay == delay)
        settings.profiles[0].appMixes[bundle]?.audioDelay = AudioDelay.off
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.audioDelay == AudioDelay.off)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
    }

    @Test func sleepTimerFadesCurrentGainAndHoldsWithoutSavingMute() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        var instant = ContinuousClock.now
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer, sleepClock: { instant })
        let bundle = "example.player"
        let config = AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: 30)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.8)
        try backend.updateSettings(settings)
        #expect(throws: BackendError.self) { try backend.startSleepTimer(for: bundle, configuration: config) }
        try backend.enableMixing(for: bundle)
        backend.refresh()
        try backend.startSleepTimer(for: bundle, configuration: config)
        #expect(backend.refresh().sleepTimers[bundle]?.phase == .countingDown)
        instant = instant.advanced(by: .seconds(45))
        #expect(backend.refresh().sleepTimers[bundle]?.phase == .fading)
        #expect(abs((mixer.requests[bundle]?.gain ?? -1) - 0.4) < 0.000001)
        settings.profiles[0].appMixes[bundle]?.gain = 0.6
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(abs((mixer.requests[bundle]?.gain ?? -1) - 0.3) < 0.000001)
        instant = instant.advanced(by: .seconds(20))
        #expect(backend.refresh().sleepTimers[bundle]?.phase == .held)
        #expect(mixer.requests[bundle]?.gain == 0)
        #expect(store.settings.activeProfile?.appMixes[bundle]?.muted == false)
        #expect(store.settings.activeProfile?.appMixes[bundle]?.gain == 0.6)
        backend.cancelSleepTimer(for: bundle)
        #expect(backend.refresh().sleepTimers.isEmpty)
        #expect(mixer.requests[bundle]?.gain == 0.6)
    }

    @Test func sleepTimerDeadlineSurvivesPauseAndRouteLoss() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        var instant = ContinuousClock.now
        let backend = AudioBackend(hardware: hardware, store: try LocalStore(), mixer: mixer, sleepClock: { instant })
        let bundle = "example.player"
        try backend.enableMixing(for: bundle)
        let wall = Date()
        backend.refresh(at: wall)
        try backend.startSleepTimer(for: bundle, configuration: AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: 10))
        backend.pause(until: wall.addingTimeInterval(300))
        instant = instant.advanced(by: .seconds(90))
        #expect(backend.refresh(at: wall.addingTimeInterval(90)).sleepTimers[bundle]?.phase == .held)
        #expect(mixer.paused.contains(bundle))
        hardware.unknown = true
        #expect(backend.refresh(at: wall.addingTimeInterval(100)).sleepTimers[bundle]?.phase == .held)
        hardware.unknown = false
        #expect(backend.refresh(at: wall.addingTimeInterval(301)).sleepTimers[bundle]?.phase == .held)
        #expect(mixer.requests[bundle]?.gain == 0)
        try backend.disableMixing(for: bundle)
        #expect(backend.refresh().sleepTimers.isEmpty)
    }

    @Test func sleepTimerFailureDoesNotDeliberatelyReleaseTapAndBypassClearsHold() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        var instant = ContinuousClock.now
        let backend = AudioBackend(hardware: hardware, store: try LocalStore(), mixer: mixer, sleepClock: { instant })
        let bundle = "example.player"
        try backend.enableMixing(for: bundle)
        backend.refresh()
        try backend.startSleepTimer(for: bundle, configuration: AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: 0))
        instant = instant.advanced(by: .seconds(61))
        mixer.failApplyFor.insert(bundle)
        let snapshot = backend.refresh()
        #expect(snapshot.sleepTimers[bundle]?.phase == .held)
        #expect(snapshot.mixer[bundle] == .failed)
        #expect(mixer.requests[bundle] != nil)
        #expect(mixer.paused.contains(bundle))
        try backend.emergencyBypass()
        #expect(backend.refresh().sleepTimers.isEmpty)
        #expect(mixer.requests.isEmpty)
    }

    @Test func listeningLimitIsOptInAndDoesNotOverwriteUserVolume() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let limit = ListeningLimit(enabled: true, peakDBFS: -18)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.4, listeningLimit: limit)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        #expect(backend.managedListeningMeter(for: bundle) == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.listeningLimit == limit)
        #expect(mixer.requests[bundle]?.gain == 0.4)
        settings.profiles[0].appMixes[bundle]?.muted = true
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0)
        #expect(mixer.requests[bundle]?.listeningLimit == limit)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
        #expect(backend.managedListeningMeter(for: bundle) == nil)
    }

    @Test func monoAudioRequiresArmedMixerAndPreservesBalanceAndMute() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let mono = MonoAudio(mode: .mix, rightWeight: 0.3)
        let balance = StereoBalance(left: 0.5, right: 1)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.4, stereoBalance: balance, monoAudio: mono)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.monoAudio == mono)
        #expect(mixer.requests[bundle]?.stereoBalance == balance)
        #expect(mixer.requests[bundle]?.gain == 0.4)
        settings.profiles[0].appMixes[bundle]?.muted = true
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0)
        settings.profiles[0].appMixes[bundle]?.monoAudio = MonoAudio.off
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.monoAudio == MonoAudio.off)
        #expect(mixer.requests[bundle]?.stereoBalance == balance)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
    }

    @Test func stereoBalanceIsAppliedOnlyToArmedAppAndRetainsMute() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let balance = StereoBalance(left: 0.25, right: 0.8)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.4, stereoBalance: balance)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.stereoBalance == balance)
        #expect(mixer.requests[bundle]?.gain == 0.4)
        settings.profiles[0].appMixes[bundle]?.muted = true
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0)
        #expect(mixer.requests[bundle]?.stereoBalance == balance)
        settings.profiles[0].appMixes[bundle]?.stereoBalance = StereoBalance.center
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.stereoBalance == StereoBalance.center)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
    }

    @Test func bassEnhancementRequiresArmedMixerAndPreservesMute() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let bass = BassPreset.deep.configuration
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.4, bassEnhancement: bass)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.bassEnhancement == bass)
        #expect(mixer.requests[bundle]?.gain == 0.4)
        settings.profiles[0].appMixes[bundle]?.muted = true
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0)
        #expect(mixer.requests[bundle]?.bassEnhancement == bass)
        settings.profiles[0].appMixes[bundle]?.bassEnhancement = BassEnhancement.off
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.bassEnhancement == BassEnhancement.off)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
    }

    @Test func spatialSimulationRequiresArmedMixerAndPreservesUserGain() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let spatial = SpatialPreset.cinema.configuration
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.4, spatial: spatial)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.spatial == spatial)
        #expect(mixer.requests[bundle]?.gain == 0.4)
        settings.profiles[0].appMixes[bundle]?.muted = true
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0)
        #expect(mixer.requests[bundle]?.spatial == spatial)
        try backend.emergencyBypass()
        #expect(mixer.requests.isEmpty)
    }

    @Test func normalizationReachesArmedMixerAndDoesNotChangeUserGain() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let config = VolumeNormalization(enabled: true, targetDBFS: -18)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.3, normalization: config)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.normalization == config)
        #expect(mixer.requests[bundle]?.gain == 0.3)
    }

    @Test func voiceClarityOnlyReachesArmedMixer() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        let bundle = "example.player"
        let clarity = VoiceClarity(mode: .dialogue, strength: 0.8)
        var settings = store.settings
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.6, voiceClarity: clarity)
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle] == nil)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.voiceClarity == clarity)
        #expect(mixer.requests[bundle]?.gain == 0.6)
        settings.profiles[0].appMixes[bundle]?.muted = true
        settings.profiles[0].appMixes[bundle]?.voiceClarity = VoiceClarity.off
        try backend.updateSettings(settings)
        backend.refresh()
        #expect(mixer.requests[bundle]?.voiceClarity == VoiceClarity.off)
        #expect(mixer.requests[bundle]?.gain == 0)
    }

    @Test func meetingMixDoesNotOverwriteChangedUserGain() throws {
        let hardware = TestHAL()
        let mixer = TestMixer()
        let store = try LocalStore()
        let backend = AudioBackend(hardware: hardware, store: store, mixer: mixer)
        var settings = store.settings
        let bundle = "example.player"
        settings.profiles[0].meetingLevels[bundle] = 0.15
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.9)
        settings.profiles[0].managedGainCeiling = 0.8
        try backend.updateSettings(settings)
        try backend.enableMixing(for: bundle)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0.8)
        backend.setMeetingMode(true)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0.15)
        settings.profiles[0].appMixes[bundle] = AppMix(gain: 0.6)
        try backend.updateSettings(settings)
        backend.setMeetingMode(false)
        backend.refresh()
        #expect(mixer.requests[bundle]?.gain == 0.6)
    }

    @Test func logRedactsDeviceIdentityAndExpiresOnDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        let hardware = TestHAL()
        let store = try LocalStore(file: file)
        let backend = AudioBackend(hardware: hardware, store: store)
        let start = Date.now
        backend.refresh(at: start)
        hardware.routes.input = "bt"
        backend.refresh(at: start)
        let serialized = String(decoding: try store.exportIncidents(at: start), as: UTF8.self)
        #expect(serialized.contains("BT_QUALITY_RISK"))
        #expect(!serialized.contains("usb-mic-private"))
        #expect(!serialized.contains("Desk microphone"))
        backend.refresh(at: start.addingTimeInterval(8 * 86_400))
        let reopened = try LocalStore(file: file)
        #expect(reopened.incidents(at: start).isEmpty)
    }

    @Test func inventoryFailureCannotPresentReady() throws {
        let hardware = TestHAL()
        let backend = AudioBackend(hardware: hardware, store: try LocalStore())
        #expect(backend.refresh().status == .verified)
        hardware.unknown = true
        #expect(backend.refresh().status == .unknown)
        #expect(backend.preflight().outputAvailable == nil)
    }

    @Test func bypassCancelsMicTestAndBlocksAnother() async throws {
        let hardware = TestHAL()
        let backend = AudioBackend(hardware: hardware, store: try LocalStore())
        hardware.onMicStart = { [weak backend] in try? backend?.emergencyBypass() }
        await #expect(throws: CancellationError.self) {
            try await backend.runMicrophoneTest(on: "usb-mic-private")
        }
        #expect(backend.mode == .bypassed)
        await #expect(throws: BackendError.unsupported) {
            try await backend.runMicrophoneTest(on: "usb-mic-private")
        }
    }
}
