import Foundation

public struct BackendSnapshot: Sendable {
    public let inventory: Inventory?
    public let preflight: Preflight
    public let profile: Profile
    public let processes: [AudioProcess]?
    public let mixer: [String: MixerHealth]
    public let mode: BackendMode
    public let meetingMode: Bool
    public let status: CheckState
    public let lastVerifiedAt: Date?
    public let issues: [Incident.Code]
    public let storageNeedsAttention: Bool
    public var sleepTimers: [String: AudioSleepTimerStatus] = [:]
    public var meetingDetection: MeetingDetectionStatus = .off
    public var observedManagedOutputs: [String: [String]] = [:]
    public var engineHealth: [String: EngineHealthSample] = [:]
}

public enum BackendMode: Equatable, Sendable {
    case active, paused(until: Date), manualHold, bypassed
}

public struct RouteChange: Equatable, Sendable {
    public let direction: Direction
    public let fromUID: String?
    public let toUID: String
}

public struct ProfilePreview: Sendable {
    public let id: UUID
    public let profile: Profile
    public let changes: [RouteChange]
    public let unavailableDirections: [Direction]
}

@MainActor
public final class AudioBackend {
    private struct Recovery {
        let expectedUID: String
        let direction: Direction
    }

    private struct PendingProfile {
        let preview: ProfilePreview
        let settings: Settings
        let routes: Routes
        let expiresAt: Date
    }

    private struct UndoProfile {
        let settings: Settings
        let changes: [RouteChange]
        let expectedSettings: Settings
        let expectedRoutes: Routes
    }

    public let store: LocalStore
    private let hardware: any AudioHardware
    private let mixer: (any AudioMixer)?
    private var armedApps: Set<String> = []
    private var sleepTimerBook = AudioSleepTimerBook()
    private let sleepClock: () -> ContinuousClock.Instant
    private var failedHealth: [String: EngineHealthSample] = [:]
    private var failedApps: Set<String> = []
    private var managedOutputs: [String: [String]] = [:]
    private var restoreOutputUID: String?
    private var lastInventory: Inventory?
    private var pending: [Direction: Recovery] = [:]
    private var attempts: [Direction: [Date]] = [:]
    private var preview: PendingProfile?
    private var undo: UndoProfile?
    private var storageNeedsAttention = false
    private var bluetoothRisk = false
    private var previousInputWasMuted = false
    private var lastVerifiedAt: Date?
    private var cleanupPending = false
    private var cancelTest: (() -> Void)?
    private(set) public var mode: BackendMode = .active
    private(set) public var meetingMode = false
    private var meetingConfiguration = MeetingDetectionConfiguration()
    private var meetingDetector = MeetingDetector()
    private var meetingOverride: Bool?
    private var meetingDetectionStatus: MeetingDetectionStatus = .off

    public init(hardware: any AudioHardware, store: LocalStore, mixer: (any AudioMixer)? = nil,
                sleepClock: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.hardware = hardware
        self.store = store
        self.mixer = mixer
        self.sleepClock = sleepClock
    }

    public var mixerAvailable: Bool { mixer != nil }

    /// Timer ownership is per app, not per profile. It never edits saved gain or mute.
    public func startSleepTimer(for bundleID: String, configuration: AudioSleepTimerConfiguration) throws {
        guard mode != .bypassed, armedApps.contains(bundleID),
              !failedApps.contains(bundleID), mixer?.health(bundleID) == .rendering else {
            throw BackendError.mixerDisabled
        }
        if case .paused = mode { throw BackendError.unsupported }
        guard configuration.isValid, !sleepTimerBook.contains(bundleID) else { throw BackendError.invalidSettings }
        try sleepTimerBook.start(for: bundleID, configuration: configuration, at: sleepClock())
    }

    public func cancelSleepTimer(for bundleID: String) {
        sleepTimerBook.cancel(for: bundleID)
    }
    public var recordingStatus: PlaybackRecordingStatus? { mixer?.recordingStatus }
    public var microphoneNoiseStatus: MicrophoneNoiseStatus? { hardware.microphoneNoiseStatus }

    public func startMicrophoneNoise(source: String, destination: String, strength: Double) async throws {
        guard mode != .bypassed, (0...1).contains(strength) else { throw BackendError.unsupported }
        if case .paused = mode { throw BackendError.unsupported }
        guard hardware.microphoneNoiseStatus?.capturesAudio != true else { throw BackendError.testInProgress }
        let inventory = try hardware.inventory()
        guard let input = inventory.endpoint(source, for: .input),
              let output = inventory.endpoint(destination, for: .output),
              MicrophoneNoisePolicy.allows(source: input, destination: output, routes: inventory.routes),
              !managedOutputs.values.contains(where: { $0.contains(destination) }) else {
            throw BackendError.privacyApprovalRequired
        }
        try await runTest {
            try await self.hardware.startMicrophoneNoise(source: source, destination: destination, strength: strength)
        }
    }

    public func stopMicrophoneNoise() throws {
        cancelTest?()
        try hardware.stopMicrophoneNoise()
    }

    public func setMicrophoneNoiseStrength(_ value: Double) throws {
        guard (0...1).contains(value) else { throw BackendError.invalidSettings }
        try hardware.setMicrophoneNoiseStrength(value)
    }

    public func startRecording(for bundleID: String) throws {
        if case .paused = mode { throw BackendError.unsupported }
        guard mode != .bypassed, armedApps.contains(bundleID),
              !failedApps.contains(bundleID), let mixer,
              mixer.health(bundleID) == .rendering else { throw BackendError.mixerDisabled }
        try mixer.startRecording(bundleID)
    }

    public func stopRecording() { mixer?.stopRecording() }
    public func deleteRecording(_ url: URL) throws {
        guard let mixer else { throw BackendError.mixerDisabled }
        try mixer.deleteRecording(url)
    }

    /// Read only existing managed taps; never arm audio capture for the notch.
    public func managedListeningMeter(for bundleID: String) -> ListeningMeterSample? {
        guard mode != .bypassed, profile.appMixes[bundleID]?.listeningLimit?.enabled == true,
              !failedApps.contains(bundleID), mixer?.health(bundleID) == .rendering else { return nil }
        return mixer?.listeningMeter(bundleID)
    }

    public func managedPlaybackPeak(for bundleID: String) -> Double? {
        guard mode != .bypassed, !failedApps.contains(bundleID),
              mixer?.health(bundleID) == .rendering,
              let peak = mixer?.playbackPeak(bundleID), peak.isFinite else { return nil }
        return min(1, max(0, peak))
    }

    public func observedInputMute(on uid: String) -> Bool? {
        hardware.inputIsMuted(uid)
    }
    public func microphoneControls(on uid: String) -> MicrophoneControls {
        MicrophoneControls(muted: hardware.inputIsMuted(uid), canSetMute: hardware.canSetInputMute(uid))
    }

    public func setMicrophoneMute(_ muted: Bool, on uid: String) throws {
        let inventory = try hardware.inventory()
        guard inventory.endpoint(uid, for: .input) != nil else { throw BackendError.deviceUnavailable }
        guard hardware.canSetInputMute(uid) else { throw BackendError.unsupported }
        if muted { try? stopMicrophoneNoise() }
        try hardware.setInputMute(muted, on: uid)
        guard hardware.inputIsMuted(uid) == muted else { throw BackendError.verificationFailed }
        if inventory.routes.input == uid {
            previousInputWasMuted = muted
            if muted, mode != .bypassed { mode = .manualHold }
        }
    }

    /// One-way privacy action; never unmute another endpoint implicitly.
    public func muteConnectedMicrophones() throws -> MicrophoneMuteReport {
        // Disable forwarding before attempting any individual hardware mute.
        try? stopMicrophoneNoise()
        let inputs = try hardware.inventory().devices.filter { $0.supports(.input) }
        var report = MicrophoneMuteReport()
        for device in inputs {
            if hardware.inputIsMuted(device.id) == true { report.muted.append(device.id); continue }
            guard hardware.canSetInputMute(device.id) else { report.unsupported.append(device.id); continue }
            do {
                try setMicrophoneMute(true, on: device.id)
                report.muted.append(device.id)
            } catch { report.failed.append(device.id) }
        }
        return report
    }

    public var profile: Profile { store.settings.activeProfile ?? Profile.templates[0] }

    @discardableResult
    public func refresh(at date: Date = .now) -> BackendSnapshot {
        hardware.pollMicrophoneNoise()
        if case let .paused(until) = mode, date >= until { mode = .active }
        do { try store.prune(at: date) } catch { storageNeedsAttention = true }
        if cleanupPending {
            do { try mixer?.releaseAll(); cleanupPending = false }
            catch { return snapshot(lastInventory, processes: nil, issues: [.tapError]) }
        }

        guard var current = try? hardware.inventory() else {
            evaluateMeetingDetection(nil)
            for bundleID in armedApps { mixer?.suspend(bundleID) }
            return snapshot(nil, processes: nil, issues: [])
        }
        var issues: [Incident.Code] = []

        if let before = lastInventory {
            observeTransition(from: before, to: current, at: date)
            preferConnectedOutput(previous: before, current: &current, at: date)
        }
        if mode == .active {
            for direction in Direction.allCases {
                guard mode == .active, let recovery = pending[direction] else { continue }
                let decision = RecoveryPolicy.evaluate(direction, lostUID: recovery.expectedUID,
                                                       inventory: current, profile: profile)
                if let uid = decision.targetUID {
                    if current.routes[direction] == uid {
                        if direction == .output, decision.usesFallback { restoreOutputUID = recovery.expectedUID }
                        pending.removeValue(forKey: direction)
                    } else if direction == .input, previousInputWasMuted ||
                                current.routes.input.flatMap(hardware.inputIsMuted) == true {
                        record(decision.code, .held, direction, current, uid, at: date)
                    } else if recover(recovery, decision: decision, target: uid, current: &current, at: date) {
                        if direction == .output { restoreOutputUID = decision.usesFallback ? recovery.expectedUID : nil }
                        pending.removeValue(forKey: direction)
                    }
                } else {
                    record(decision.code, .held, direction, current, nil, at: date)
                }
            }
        }
        for direction in Direction.allCases where current.endpoint(current.routes[direction], for: direction) == nil ||
            pending[direction] != nil {
            issues.append(direction == .input ? .inputMissing : .outputMissing)
        }
        if profile.guardInput, current.routes.input != profile.inputUID,
           !issues.contains(.inputMissing) { issues.append(.inputChanged) }
        if mode == .manualHold { issues.append(.routeConflict) }

        let readiness = preflight(in: current)
        let risk = readiness.bluetoothQualityRisk == true
        if risk && !bluetoothRisk { record(.bluetoothQualityRisk, .observed, nil, current, nil, at: date) }
        bluetoothRisk = risk
        if risk { issues.append(.bluetoothQualityRisk) }

        // A failed write may still have changed hardware. Base the next observation on a fresh read.
        if pending[.input] == nil {
            previousInputWasMuted = current.routes.input.flatMap(hardware.inputIsMuted) == true
        }
        lastInventory = current
        if Direction.allCases.allSatisfy({ current.endpoint(current.routes[$0], for: $0) != nil }) {
            lastVerifiedAt = date
        }
        let processes = try? hardware.processes()
        evaluateMeetingDetection(processes)
        reconcileMixer(in: current, processes: processes, at: date)
        if !failedApps.isEmpty { issues.append(.tapError) }
        return snapshot(current, processes: processes, issues: issues, preflight: readiness)
    }

    public func selectDefault(_ uid: String, for direction: Direction) throws {
        if direction == .output, hardware.microphoneNoiseStatus?.destinationUID == uid,
           hardware.microphoneNoiseStatus?.capturesAudio == true { try stopMicrophoneNoise() }
        let before = try hardware.inventory()
        try writeRoute(uid, for: direction, expected: before.routes[direction])
        pending.removeValue(forKey: direction)
        if direction == .output { restoreOutputUID = nil }
        if mode != .bypassed { mode = .manualHold }
        if direction == .input { previousInputWasMuted = hardware.inputIsMuted(uid) == true }
        lastInventory = try? hardware.inventory()
        preview = nil
        undo = nil
    }

    public func resumeGuard() {
        guard mode != .bypassed else { return }
        mode = .active
        attempts.removeAll()
        if let current = try? hardware.inventory(), let uid = current.routes.input,
           let muted = hardware.inputIsMuted(uid) { previousInputWasMuted = muted }
        if profile.guardInput, let uid = profile.inputUID {
            pending[.input] = Recovery(expectedUID: uid, direction: .input)
        }
    }

    public func pause(until date: Date) {
        if mode != .bypassed { try? stopMicrophoneNoise(); mixer?.stopRecording(); mode = .paused(until: date) }
    }

    private var duckingState = AudioDuckingState()

    public func emergencyBypass() throws {
        duckingState.reset()
        sleepTimerBook.reset()
        meetingDetector.reset()
        meetingOverride = nil
        meetingMode = false
        meetingDetectionStatus = .off
        mode = .bypassed
        cancelTest?()
        let micStop = Result { try hardware.stopMicrophoneNoise() }
        armedApps.removeAll()
        failedApps.removeAll()
        failedHealth.removeAll()
        managedOutputs.removeAll()
        restoreOutputUID = nil
        pending.removeAll()
        attempts.removeAll()
        lastInventory = nil
        previousInputWasMuted = false
        preview = nil
        undo = nil
        cleanupPending = true
        try mixer?.releaseAll()
        cleanupPending = false
        try micStop.get()
    }

    public func exitBypass() throws {
        guard mode == .bypassed else { return }
        if cleanupPending { try emergencyBypass() }
        mode = .manualHold
    }

    /// Explicit manual toggles take precedence over automation until the user
    /// chooses Resume Automatic or changes the automatic detection setting.
    public func setMeetingMode(_ enabled: Bool) {
        guard mode != .bypassed else { return }
        meetingOverride = enabled
        meetingMode = enabled
        meetingDetector.reset()
        meetingDetectionStatus = .manual(enabled)
    }

    public func configureMeetingDetection(_ configuration: MeetingDetectionConfiguration) {
        guard configuration != meetingConfiguration else { return }
        let wasEnabled = meetingConfiguration.enabled
        meetingConfiguration = configuration
        meetingDetector.reset()
        if wasEnabled != configuration.enabled {
            meetingOverride = nil
        }
        meetingMode = meetingOverride ?? false
        meetingDetectionStatus = meetingOverride.map(MeetingDetectionStatus.manual) ?? (configuration.enabled ? .waiting : .off)
    }

    public func resumeAutomaticMeetingDetection() {
        guard meetingConfiguration.enabled, mode != .bypassed else { return }
        meetingOverride = nil
        meetingDetector.reset()
        meetingMode = false
        meetingDetectionStatus = .waiting
    }

    private func evaluateMeetingDetection(_ processes: [AudioProcess]?) {
        guard mode != .bypassed else {
            meetingDetector.reset()
            meetingDetectionStatus = .off
            meetingMode = false
            return
        }
        if let manual = meetingOverride {
            meetingMode = manual
            meetingDetectionStatus = .manual(manual)
            return
        }
        guard meetingConfiguration.enabled, mixerAvailable else {
            meetingDetector.reset()
            meetingMode = false
            meetingDetectionStatus = .off
            return
        }
        if case .paused = mode {
            // Guard pause intentionally freezes mixer changes. Restart evidence
            // on resume rather than counting observations during the pause.
            meetingDetector.reset()
            meetingDetectionStatus = .suspended
            return
        }
        let status = meetingDetector.evaluate(processes, configuration: meetingConfiguration, at: sleepClock())
        meetingDetectionStatus = status
        meetingMode = status.appliesMix
    }

    public func updateSettings(_ settings: Settings) throws {
        guard settings.activeProfileID == store.settings.activeProfileID else {
            throw BackendError.invalidSettings
        }
        let previous = profile
        try store.update(settings)
        if previous.duckingRules != profile.duckingRules { duckingState.reset() }
        if previous.inputUID != profile.inputUID || previous.guardInput != profile.guardInput ||
            previous.inputFallbacks != profile.inputFallbacks {
            pending.removeValue(forKey: .input)
            attempts.removeValue(forKey: .input)
        }
        if previous.outputFallbacks != profile.outputFallbacks {
            attempts.removeValue(forKey: .output)
        }
        preview = nil
        undo = nil
    }

    /// Automatic switches never change routes or route policy. Changes with a
    /// privacy or routing consequence require the normal user-confirmed preview.
    public func canAutomaticallyApplyContextProfile(_ id: String) -> Bool {
        guard mode == .active, let target = store.settings.profiles.first(where: { $0.id == id }),
              let inventory = try? hardware.inventory(),
              target.inputUID == nil || target.inputUID == inventory.routes.input,
              target.outputUID == nil || target.outputUID == inventory.routes.output else { return false }
        return ContextProfilePolicy.routePolicyMatches(profile, target)
    }

    public func applyContextProfile(_ id: String, at date: Date = .now) throws {
        guard canAutomaticallyApplyContextProfile(id) else { throw BackendError.privacyApprovalRequired }
        let candidate = try previewProfile(id, at: date)
        guard candidate.changes.isEmpty, candidate.unavailableDirections.isEmpty else {
            preview = nil
            throw BackendError.privacyApprovalRequired
        }
        try applyProfile(candidate.id, at: date)
    }

    public func previewProfile(_ id: String, at date: Date = .now) throws -> ProfilePreview {
        guard let profile = store.settings.profiles.first(where: { $0.id == id }) else {
            throw BackendError.invalidSettings
        }
        let inventory = try hardware.inventory()
        var changes: [RouteChange] = []
        var unavailable: [Direction] = []
        for direction in Direction.allCases {
            guard let uid = direction == .input ? profile.inputUID : profile.outputUID else { continue }
            if inventory.endpoint(uid, for: direction) == nil { unavailable.append(direction) }
            if inventory.routes[direction] != uid {
                changes.append(RouteChange(direction: direction, fromUID: inventory.routes[direction], toUID: uid))
            }
        }
        let result = ProfilePreview(id: UUID(), profile: profile, changes: changes,
                                    unavailableDirections: unavailable)
        preview = PendingProfile(preview: result, settings: store.settings, routes: inventory.routes,
                                 expiresAt: date.addingTimeInterval(60))
        return result
    }

    public func applyProfile(_ token: UUID, at date: Date = .now) throws {
        guard let preview, preview.preview.id == token, preview.expiresAt > date,
              preview.settings == store.settings, try hardware.inventory().routes == preview.routes else {
            throw BackendError.staleObservation
        }
        self.preview = nil
        guard preview.preview.unavailableDirections.isEmpty else { throw BackendError.deviceUnavailable }
        if let mic = hardware.microphoneNoiseStatus, mic.capturesAudio,
           preview.preview.changes.contains(where: { $0.direction == .output && $0.toUID == mic.destinationUID }) {
            try stopMicrophoneNoise()
        }
        var settings = store.settings
        settings.activeProfileID = preview.preview.profile.id
        let previousSettings = store.settings
        let appliedRoutes = try perform(preview.preview.changes, initial: preview.routes,
                                        settings: settings, at: date)
        undo = UndoProfile(settings: previousSettings, changes: preview.preview.changes,
                           expectedSettings: settings, expectedRoutes: appliedRoutes)
        pending.removeValue(forKey: .input)
        if preview.preview.profile.outputUID != nil {
            pending.removeValue(forKey: .output)
            restoreOutputUID = nil
        }
        attempts.removeAll()
        lastInventory = try? hardware.inventory()
        if mode != .bypassed { mode = .active }
    }

    public func undoProfile(at date: Date = .now) throws {
        guard let undo, store.settings == undo.expectedSettings,
              try hardware.inventory().routes == undo.expectedRoutes else {
            throw BackendError.staleObservation
        }
        let reverse = try undo.changes.reversed().map { change in
            guard let uid = change.fromUID else { throw BackendError.deviceUnavailable }
            return RouteChange(direction: change.direction, fromUID: change.toUID, toUID: uid)
        }
        _ = try perform(reverse, initial: undo.expectedRoutes, settings: undo.settings, at: date)
        self.undo = nil
        pending.removeValue(forKey: .input)
        if undo.changes.contains(where: { $0.direction == .output }) { pending.removeValue(forKey: .output) }
        attempts.removeAll()
        lastInventory = try? hardware.inventory()
    }

    public func preflight() -> Preflight { preflight(in: try? hardware.inventory()) }

    public func runMicrophoneTest(on uid: String) async throws -> Double {
        guard hardware.microphoneNoiseStatus?.capturesAudio != true else { throw BackendError.testInProgress }
        guard mode != .bypassed else { throw BackendError.unsupported }
        return try await runTest {
            do { return try await self.hardware.testMicrophone(uid) }
            catch BackendError.permissionDenied {
                self.record(.permissionDenied, .held, .input, nil, nil, at: .now)
                throw BackendError.permissionDenied
            }
        }
    }

    public func playTestTone(on uid: String) async throws {
        guard mode != .bypassed else { throw BackendError.unsupported }
        try await runTest { try await self.hardware.playTestTone(uid) }
    }

    public func outputControls(on uid: String) throws -> OutputControls {
        let hardwareControls = Result { try hardware.outputControls(uid) }
        let forced = profile.softwareOutputLevels?[uid]
        let hasManagedAudio = managedOutputs.contains { bundle, outputs in
            outputs.first == uid && mixer?.health(bundle) == .rendering && !failedApps.contains(bundle)
        }
        let underlying = (try? hardwareControls.get()) ?? OutputControls()
        if mixer != nil, forced != nil || (!underlying.canSetVolume && hasManagedAudio) {
            return OutputControls(volume: forced ?? 1, balance: underlying.balance,
                                  muted: profile.softwareMutedOutputs?.contains(uid) == true,
                                  canSetVolume: true, canSetBalance: underlying.canSetBalance,
                                  canSetMute: true, usesManagedVolume: true)
        }
        return try hardwareControls.get()
    }

    /// Read-only troubleshooting scan. Unlike refresh(), this never reconciles
    /// mixer sessions, changes routes, or writes hardware or profile settings.
    public func scanAudioConflicts(runningApps: [ConflictProcess], selfPID: Int32) -> AudioConflictReport {
        let inventory = try? hardware.inventory()
        let processes = try? hardware.processes()
        let microphone = hardware.microphoneNoiseStatus
        let targets = AudioConflictDetector.targets(inventory: inventory, profile: profile,
            armed: armedApps, managed: managedOutputs,
            microphoneSource: microphone?.capturesAudio == true ? microphone?.sourceUID : nil,
            microphoneDestination: microphone?.capturesAudio == true ? microphone?.destinationUID : nil)
        let observations = targets.prefix(32).map { target in
            ConflictDeviceObservation(target: target,
                ownerPID: hardware.exclusiveOwnerPID(target.uid, direction: target.direction))
        }
        return AudioConflictDetector.evaluate(inventory: inventory, processes: processes,
            runningApps: runningApps, observations: Array(observations),
            targetCount: targets.count, selfPID: selfPID, at: .now)
    }

    public func inspectDevice(_ uid: String, direction: Direction) throws -> DeviceInspection {
        try hardware.inspectDevice(uid, direction: direction)
    }

    public func setSampleRate(_ rate: Double, on uid: String, direction: Direction) throws -> DeviceInspection {
        guard rate.isFinite, rate > 0 else { throw BackendError.invalidSettings }
        return try hardware.setSampleRate(rate, on: uid, direction: direction)
    }

    public func setInputGain(_ gain: Double, on uid: String) throws -> DeviceInspection {
        guard (0...1).contains(gain) else { throw BackendError.invalidSettings }
        return try hardware.setInputGain(gain, on: uid)
    }

    @discardableResult
    public func setOutputVolume(_ value: Double, on uid: String) throws -> OutputControls {
        guard (0...1).contains(value) else { throw BackendError.invalidSettings }
        if try outputControls(on: uid).usesManagedVolume {
            var settings = store.settings
            guard let index = settings.profiles.firstIndex(where: { $0.id == settings.activeProfileID }) else {
                throw BackendError.invalidSettings
            }
            var levels = settings.profiles[index].softwareOutputLevels ?? [:]
            levels[uid] = value
            settings.profiles[index].softwareOutputLevels = levels
            try updateSettings(settings)
            return try outputControls(on: uid)
        }
        return try hardware.setOutputVolume(value, on: uid)
    }

    @discardableResult
    public func setOutputBalance(_ value: Double, on uid: String) throws -> OutputControls {
        guard (0...1).contains(value) else { throw BackendError.invalidSettings }
        return try hardware.setOutputBalance(value, on: uid)
    }

    @discardableResult
    public func setOutputMute(_ muted: Bool, on uid: String) throws -> OutputControls {
        if try outputControls(on: uid).usesManagedVolume {
            var settings = store.settings
            guard let index = settings.profiles.firstIndex(where: { $0.id == settings.activeProfileID }) else {
                throw BackendError.invalidSettings
            }
            var mutedOutputs = settings.profiles[index].softwareMutedOutputs ?? []
            if muted { mutedOutputs.insert(uid) } else { mutedOutputs.remove(uid) }
            settings.profiles[index].softwareMutedOutputs = mutedOutputs
            try updateSettings(settings)
            return try outputControls(on: uid)
        }
        return try hardware.setOutputMute(muted, on: uid)
    }

    public func alertVolume() -> Double? {
        hardware.alertVolume()
    }

    @discardableResult
    public func setAlertVolume(_ value: Double) throws -> Double {
        guard (0...1).contains(value) else { throw BackendError.invalidSettings }
        return try hardware.setAlertVolume(value)
    }

    public func enableMixing(for bundleID: String) throws {
        guard mixer != nil, mode != .bypassed else { throw BackendError.mixerDisabled }
        guard !bundleID.isEmpty else { throw BackendError.processUnavailable }
        armedApps.insert(bundleID)
        failedApps.remove(bundleID)
        mixer?.clearEngineHealth(bundleID)
        failedHealth.removeValue(forKey: bundleID)
    }

    public func disableMixing(for bundleID: String) throws {
        // If release fails, keep the app armed but held so the user can retry cleanup.
        failedApps.insert(bundleID)
        mixer?.suspend(bundleID)
        try mixer?.release(bundleID)
        armedApps.remove(bundleID)
        failedApps.remove(bundleID)
        mixer?.clearEngineHealth(bundleID)
        failedHealth.removeValue(forKey: bundleID)
        managedOutputs.removeValue(forKey: bundleID)
        sleepTimerBook.cancel(for: bundleID)
    }

    private func runTest<Value: Sendable>(_ operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        guard cancelTest == nil else { throw BackendError.testInProgress }
        let task = Task {
            try Task.checkCancellation()
            return try await operation()
        }
        cancelTest = { task.cancel() }
        defer { cancelTest = nil }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func preflight(in inventory: Inventory?) -> Preflight {
        let input = inventory?.endpoint(inventory?.routes.input, for: .input)
        let output = inventory?.endpoint(inventory?.routes.output, for: .output)
        let risk = input != nil && output != nil ?
            (input?.transport == .bluetooth && output?.transport == .bluetooth) : nil
        let availableInputs = inventory?.devices.filter {
            $0.supports(.input) && $0.transport != .bluetooth && $0.transport != .unknown
        } ?? []
        return Preflight(inputAvailable: inventory.map { _ in input != nil },
                         outputAvailable: inventory.map { _ in output != nil },
                         microphonePermission: hardware.microphonePermission, bluetoothQualityRisk: risk,
                         suggestedInput: risk == true ? availableInputs.first : nil)
    }

    private func observeTransition(from before: Inventory, to now: Inventory, at date: Date) {
        guard mode != .bypassed else { return }
        for direction in Direction.allCases {
            guard let old = before.routes[direction], old != now.routes[direction] else { continue }
            let lost = before.endpoint(old, for: direction) != nil && now.endpoint(old, for: direction) == nil
            let next = now.routes[direction]
            if direction == .output, let restoreOutputUID, next == restoreOutputUID,
               before.endpoint(restoreOutputUID, for: .output) == nil,
               now.endpoint(restoreOutputUID, for: .output) != nil {
                self.restoreOutputUID = nil
                continue
            }
            if direction == .output, lost || pending[.output] != nil {
                // OS-selected routes during recovery cannot authorize an unmanaged fallback.
                if pending[.output] == nil { pending[.output] = Recovery(expectedUID: old, direction: direction) }
                if lost { record(.outputMissing, .observed, direction, now, nil, at: date) }
            } else if direction == .input, !profile.guardInput {
                continue
            } else if direction == .input, profile.guardInput, let preferred = profile.inputUID,
                      old == preferred, lost || (next != nil && before.endpoint(next, for: direction) == nil) {
                pending[.input] = Recovery(expectedUID: preferred, direction: direction)
                record(lost ? .inputMissing : .inputChanged, .observed, direction, now, preferred, at: date)
            } else {
                pending.removeValue(forKey: direction)
                if direction == .output { restoreOutputUID = nil }
                if mode == .active { mode = .manualHold }
                record(.routeConflict, .held, direction, now, nil, at: date)
            }
        }
        // Some drivers keep a dead endpoint set as the default until a different one is selected.
        for direction in Direction.allCases {
            guard let old = before.routes[direction], old == now.routes[direction],
                  before.endpoint(old, for: direction) != nil, now.endpoint(old, for: direction) == nil,
                  direction == .output || (profile.guardInput && old == profile.inputUID) else { continue }
            if pending[direction] == nil { pending[direction] = Recovery(expectedUID: old, direction: direction) }
        }
    }

    private func preferConnectedOutput(previous: Inventory, current: inout Inventory, at date: Date) {
        guard mode == .active, pending[.output] == nil else { return }
        let priorities = [profile.outputUID].compactMap { $0 } +
            profile.outputFallbacks.filter(\.approvedForPrivateAudio).map(\.uid)
        let preferred = profile.automaticallyPreferOutputs == true
            ? priorities.first { current.endpoint($0, for: .output) != nil } : nil
        let candidate = restoreOutputUID.flatMap { current.endpoint($0, for: .output)?.id } ?? preferred
        guard let candidate, candidate != current.routes.output,
              previous.endpoint(candidate, for: .output) == nil else { return }
        if candidate != restoreOutputUID {
            do {
                try writeRoute(candidate, for: .output, expected: current.routes.output)
                current = try hardware.inventory()
            } catch {
                if let latest = try? hardware.inventory() { current = latest }
                mode = .manualHold
                record(.routeConflict, .failed, .output, current, candidate, at: date)
            }
            return
        }
        let decision = RecoveryDecision(code: .outputMissing, targetUID: candidate, usesFallback: false)
        let recovery = Recovery(expectedUID: candidate, direction: .output)
        if recover(recovery, decision: decision, target: candidate, current: &current, at: date) {
            restoreOutputUID = nil
        }
    }

    private func recover(_ recovery: Recovery, decision: RecoveryDecision, target: String,
                         current: inout Inventory, at date: Date) -> Bool {
        let direction = recovery.direction
        let observed = current
        let recentAttempts = (attempts[direction] ?? []).filter { abs(date.timeIntervalSince($0)) < 10 }
        guard recentAttempts.count < 2 else {
            mode = .manualHold
            record(.routeConflict, .held, direction, observed, target, at: date)
            return false
        }
        attempts[direction] = recentAttempts + [date]
        do {
            try writeRoute(target, for: direction, expected: observed.routes[direction])
            current = try hardware.inventory()
            guard current.routes[direction] == target,
                  current.endpoint(target, for: direction) != nil else { throw BackendError.verificationFailed }
            record(decision.code, decision.usesFallback ? .approvedFallback : .restored,
                   direction, observed, target, at: date)
            attempts.removeValue(forKey: direction)
            return true
        } catch {
            if let latest = try? hardware.inventory() { current = latest }
            if current.routes[direction] != observed.routes[direction] {
                mode = .manualHold
            }
            record(decision.code, .failed, direction, observed, target, at: date)
            return false
        }
    }

    private func writeRoute(_ uid: String, for direction: Direction, expected: String?,
                            didWrite: () -> Void = {}) throws {
        let now = try hardware.inventory()
        guard now.routes[direction] == expected else { throw BackendError.staleObservation }
        guard now.endpoint(uid, for: direction) != nil else { throw BackendError.deviceUnavailable }
        guard !VirtualDevicePolicy.isOwned(uid) else { throw BackendError.unsupported }
        if uid != expected {
            if direction == .output, let mic = hardware.microphoneNoiseStatus,
               mic.capturesAudio, mic.destinationUID == uid {
                try stopMicrophoneNoise()
            }
            try hardware.setDefault(uid, for: direction)
            didWrite()
        }
        let readback = try hardware.inventory()
        guard readback.routes[direction] == uid, readback.endpoint(uid, for: direction) != nil else {
            throw BackendError.verificationFailed
        }
    }

    private func perform(_ changes: [RouteChange], initial: Routes, settings: Settings,
                         at date: Date) throws -> Routes {
        var attempted: [RouteChange] = []
        var expected = initial
        do {
            for change in changes {
                guard try hardware.inventory().routes == expected else { throw BackendError.staleObservation }
                try writeRoute(change.toUID, for: change.direction, expected: change.fromUID) {
                    attempted.append(change)
                }
                if change.direction == .input { expected.input = change.toUID }
                else { expected.output = change.toUID }
            }
            guard try hardware.inventory().routes == expected else { throw BackendError.staleObservation }
            try store.update(settings, at: date)
            return expected
        } catch let failure {
            var rolledBack = true
            for change in attempted.reversed() {
                guard let current = try? hardware.inventory() else { rolledBack = false; continue }
                guard current.routes[change.direction] == change.toUID else { continue }
                guard let old = change.fromUID else { rolledBack = false; continue }
                do { try writeRoute(old, for: change.direction, expected: change.toUID) }
                catch { rolledBack = false }
            }
            if !rolledBack {
                if mode != .bypassed { mode = .manualHold }
                record(.routeConflict, .failed, nil, try? hardware.inventory(), nil, at: date)
                throw BackendError.cleanupFailed
            }
            throw failure
        }
    }

    private func reconcileMixer(in inventory: Inventory, processes: [AudioProcess]?, at date: Date) {
        guard let mixer, mode != .bypassed else { duckingState.reset(); return }
        let playing = processes.map { observations in
            Set(observations.filter(\.isPlaying).compactMap(\.bundleID))
        }
        let caps: [String: Double]
        if case .paused = mode {
            duckingState.reset()
            caps = [:]
        } else {
            caps = duckingState.evaluate(profileID: profile.id, rules: profile.duckingRules ?? [],
                                         playing: playing, at: date)
        }
        let timerNow = sleepClock()
        var hardwareLevels: [String: Double] = [:]
        for bundle in armedApps.sorted() {
            guard !failedApps.contains(bundle) else {
                mixer.suspend(bundle)
                continue
            }
            let mix = profile.appMixes[bundle] ?? AppMix()
            let uid = mix.outputUID ?? inventory.routes.output
            guard let uid, inventory.endpoint(uid, for: .output) != nil,
                  mix.outputUID != nil || pending[.output] == nil,
                  let processes else {
                mixer.suspend(bundle)
                continue
            }
            let extraOutputs = (mix.additionalOutputUIDs ?? []).filter { $0 != uid }
            guard extraOutputs.allSatisfy({ inventory.endpoint($0, for: .output) != nil }) else {
                mixer.suspend(bundle)
                continue
            }
            let destinations = [uid] + extraOutputs
            let matching = processes.filter { $0.bundleID == bundle }
            // Owned buses must be explicit destinations. The microphone bus is
            // reserved for explicit forwarding, never general playback.
            guard VirtualDevicePolicy.allowsPlayback(destinations: destinations,
                explicitPrimary: mix.outputUID, defaultOutput: inventory.routes.output,
                processes: matching) else {
                mixer.suspend(bundle)
                continue
            }
            if let mic = hardware.microphoneNoiseStatus, mic.capturesAudio, destinations.contains(mic.destinationUID) {
                // Do not share the dedicated microphone bus with managed playback.
                do { try stopMicrophoneNoise() }
                catch {
                    mixer.suspend(bundle)
                    failedApps.insert(bundle)
                    record(.tapError, .failed, .output, inventory, uid, at: date)
                    continue
                }
            }
            let timerFactor = sleepTimerBook.multiplier(for: bundle, at: timerNow)
            if case .paused = mode {
                // The guard pause freezes parameter edits, but a completed timer
                // must not keep playing. Suspend the existing tap until resumed.
                if managedOutputs[bundle] != destinations || timerFactor == 0 { mixer.suspend(bundle) }
                continue
            }
            do {
                if matching.isEmpty {
                    try mixer.release(bundle)
                    managedOutputs.removeValue(forKey: bundle)
                    continue
                }
                let outputLevel = profile.softwareMutedOutputs?.contains(uid) == true ? 0
                    : profile.softwareOutputLevels?[uid] ?? 1
                let gain = mix.effectiveGain(ceiling: profile.managedGainCeiling,
                                             meetingLevel: meetingMode ? profile.meetingLevels[bundle] : nil)
                    * outputLevel * (caps[bundle] ?? 1) * timerFactor
                var equalizer = mix.equalizer ?? profile.equalizers[uid] ?? Equalizer()
                if mix.loudnessCompensation == true {
                    let volume = hardwareLevels[uid] ?? ((try? hardware.outputControls(uid))?.volume ?? 1)
                    hardwareLevels[uid] = volume
                    equalizer = equalizer.compensatingLoudness(at: volume * gain)
                }
                try mixer.apply(MixerRequest(bundleID: bundle, processes: matching, outputUID: uid,
                                             additionalOutputUIDs: extraOutputs, gain: gain,
                                             equalizer: equalizer, voiceClarity: mix.voiceClarity ?? .off,
                                             normalization: mix.normalization ?? .off, spatial: mix.spatial ?? .off,
                                             bassEnhancement: mix.bassEnhancement ?? .off,
                                             stereoBalance: mix.stereoBalance ?? .center, monoAudio: mix.monoAudio ?? .off,
                                             listeningLimit: mix.listeningLimit ?? .off,
                                             audioDelay: mix.audioDelay ?? .off,
                                             experimentalMixedRates: mix.experimentalMixedRates == true))
                if mixer.health(bundle) == .failed { throw BackendError.verificationFailed }
                managedOutputs[bundle] = destinations
            } catch {
                if let sample = mixer.engineHealth(bundle) { failedHealth[bundle] = sample }
                mixer.suspend(bundle)
                failedApps.insert(bundle)
                // Fail open only when no mute was requested and the intended route is still the system route.
                // Never discard an explicit multi-output or active ducking policy on failure.
                if extraOutputs.isEmpty, (caps[bundle] ?? 1) >= 1,
                   !mix.muted, !sleepTimerBook.contains(bundle), mix.listeningLimit?.enabled != true, mix.gain > 0, profile.managedGainCeiling > 0,
                   profile.softwareMutedOutputs?.contains(uid) != true,
                   profile.softwareOutputLevels?[uid] != 0,
                   !meetingMode || profile.meetingLevels[bundle] != 0,
                   let latest = try? hardware.inventory(), latest.routes.output == uid,
                   latest.endpoint(uid, for: .output) != nil {
                    try? mixer.release(bundle)
                }
                record(.tapError, .failed, .output, inventory, uid, at: date)
            }
        }
    }

    private func record(_ code: Incident.Code, _ result: Incident.Result, _ direction: Direction?,
                        _ inventory: Inventory?, _ target: String?, at date: Date) {
        let observed = direction.flatMap { inventory?.routes[$0] }
        do {
            try store.record(code, result, direction: direction,
                             observed: inventory?.devices.first { $0.id == observed }?.transport,
                             target: inventory?.devices.first { $0.id == target }?.transport, at: date)
        } catch { storageNeedsAttention = true }
    }

    private func snapshot(_ inventory: Inventory?, processes: [AudioProcess]?,
                          issues: [Incident.Code], preflight observation: Preflight? = nil) -> BackendSnapshot {
        let status: CheckState
        switch mode {
        case .paused, .bypassed: status = .paused
        case .active, .manualHold:
            if inventory == nil { status = .unknown }
            else if issues == [.bluetoothQualityRisk] { status = .inferred }
            else if !issues.isEmpty { status = .attention }
            else { status = .verified }
        }
        let health = Dictionary(uniqueKeysWithValues: armedApps.map {
            ($0, failedApps.contains($0) ? .failed : mixer?.health($0) ?? .waitingForAudio)
        })
        return BackendSnapshot(inventory: inventory, preflight: observation ?? preflight(in: inventory),
                               profile: profile, processes: processes,
                               mixer: health, mode: mode, meetingMode: meetingMode, status: status,
                               lastVerifiedAt: lastVerifiedAt, issues: issues,
                               storageNeedsAttention: storageNeedsAttention,
                               sleepTimers: sleepTimerBook.statuses(at: sleepClock()),
                               meetingDetection: meetingDetectionStatus,
                               observedManagedOutputs: managedOutputs.filter { health[$0.key] == .rendering },
                               engineHealth: Dictionary(uniqueKeysWithValues: armedApps.compactMap { bundle in
                                   (failedHealth[bundle] ?? mixer?.engineHealth(bundle)).map { (bundle, $0) }
                               }))
    }
}
