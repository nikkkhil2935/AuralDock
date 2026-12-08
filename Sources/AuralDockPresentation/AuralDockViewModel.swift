import Foundation
import Observation
import AuralDockCore

@MainActor
public protocol AudioRuntimeDriving: AnyObject {
    var backend: AudioBackend { get }
    func updates() -> AsyncStream<BackendSnapshot>
    func start()
    @discardableResult func refresh() -> BackendSnapshot
    func shutdown() throws
}

public struct MixerProcessRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let bundleID: String?
    public let displayName: String
    public let category: AudioAppCategory
    public let pids: [Int32]
    public let isPlaying: Bool
    public let isPinned: Bool
    public let isIgnored: Bool
    public let isArmed: Bool
    public let health: MixerHealth?
    public let mix: AppMix
    public let meetingLevel: Double?
    public let canArm: Bool
}

public struct ToastFeedback: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let detail: String?
    public let allowsProfileUndo: Bool

    public init(id: UUID = UUID(), title: String, detail: String? = nil, allowsProfileUndo: Bool = false) {
        self.id = id
        self.title = title
        self.detail = detail
        self.allowsProfileUndo = allowsProfileUndo
    }
}

public struct TransientHUDMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let symbolName: String
    public let title: String
    public let valueText: String?
    public let outputUID: String?
    public let appBundleID: String?

    public init(id: UUID = UUID(), symbolName: String, title: String, valueText: String? = nil,
                outputUID: String? = nil, appBundleID: String? = nil) {
        self.id = id
        self.symbolName = symbolName
        self.title = title
        self.valueText = valueText
        self.outputUID = outputUID
        self.appBundleID = appBundleID
    }
}

@MainActor
@Observable
public final class AuralDockViewModel {
    private let runtime: any AudioRuntimeDriving
    public let preferencesStore: PreferencesStore
    private let clock: () -> Date
    private var updatesTask: Task<Void, Never>?
    public let audioUsage: AudioUsageSession

    public private(set) var snapshot: BackendSnapshot
    public private(set) var preflight: Preflight
    public private(set) var incidents: [Incident] = []
    public private(set) var outputControls: OutputControls?
    public private(set) var outputControlsError: String?
    public var selectedControlOutputUID: String?
    public private(set) var alertVolume: Double?

    public private(set) var activePreview: ProfilePreview?
    public private(set) var previewExpiresAt: Date?
    public private(set) var canUndoProfile: Bool = false

    private var microphoneActivityWarningState = MicrophoneActivityWarningState()
    public var microphoneActivity: MicrophoneActivityReport {
        MicrophoneActivityReport(processes: snapshot.processes)
    }
    public var localMicrophoneActive: Bool {
        isRunningMicTest || microphoneNoiseStatus?.capturesAudio == true
    }
    public var showMicrophoneActivity: Bool {
        localMicrophoneActive || (preferences.microphoneActivityIndicator == true && !microphoneActivity.active.isEmpty)
    }
    private func updateMicrophoneActivityWarnings() {
        guard preferences.microphoneActivityIndicator == true,
              preferences.microphoneActivityWarnings == true, !preferences.quietNotifications else {
            microphoneActivityWarningState.reset()
            return
        }
        let report = microphoneActivity
        let newlyActive = microphoneActivityWarningState.observe(report, at: .now)
        guard !newlyActive.isEmpty else { return }
        let names = newlyActive.prefix(3).map { item in
            item.bundleID.map { AudioAppCatalog.displayName(for: $0) } ?? "Unknown audio process"
        }
        showToast(title: "Audio input activity detected",
                  detail: names.joined(separator: ", ") + (newlyActive.count > 3 ? " and others" : "") + " · not proof of recording.")
    }

    public private(set) var isRunningMicTest: Bool = false
    public private(set) var isRunningToneTest: Bool = false
    public private(set) var micTestPeak: Double?
    public private(set) var micTestCheckedAt: Date?
    public private(set) var toneTestCheckedAt: Date?

    public private(set) var airPodsBatteryReport: AirPodsBatteryReport?
    public private(set) var airPodsBatteryRefreshing = false
    public var onAirPodsBatteryRefresh: (() -> Void)?
    public var onCheckForUpdates: (() -> Void)?
    public private(set) var updateStatus: UpdateAvailability = .unavailable
    public func publishUpdateStatus(_ status: UpdateAvailability) {
        if updateStatus != status { updateStatus = status }
    }
    private var batteryWarningState = AirPodsWarningState()

    public func setAirPodsBatteryRefreshing(_ refreshing: Bool) {
        airPodsBatteryRefreshing = refreshing
    }

    public func publishAirPodsBattery(_ report: AirPodsBatteryReport?) {
        guard preferences.airPodsBatteryEnabled == true else {
            airPodsBatteryReport = nil
            batteryWarningState = AirPodsWarningState()
            return
        }
        guard let report else { airPodsBatteryReport = nil; return }
        airPodsBatteryReport = report
        if preferences.airPodsLowBatteryWarnings == true, !preferences.quietNotifications {
            let warnings = batteryWarningState.evaluate(report.devices)
            if let warning = warnings.first {
                showToast(title: "Headphone battery low", detail: "\(warning.name) · \(warning.percent)% (reported by macOS)")
            }
        } else { batteryWarningState = AirPodsWarningState() }
    }

    public var activeAirPodsBattery: AirPodsBatteryDevice? {
        guard preferences.airPodsBatteryEnabled == true, let output = currentOutputEndpoint,
              output.transport == .bluetooth else { return nil }
        return airPodsBatteryReport?.uniqueDevice(named: output.name)
    }

    public private(set) var lastError: String?
    public private(set) var toast: ToastFeedback?
    public private(set) var transientHUD: TransientHUDMessage?

    public var selectedPanelTab: PanelTab = .overview
    public var selectedSettingsSection: SettingsSection = .general
    public var deviceSearchQuery: String = ""
    public var isPanelPresented: Bool = false
    public var isSettingsPresented: Bool = false
    public var isOnboardingPresented: Bool = false
    public var onSystemPrivacyRequested: (() -> Void)?

    public init(
        runtime: any AudioRuntimeDriving,
        preferencesStore: PreferencesStore = PreferencesStore(),
        clock: @escaping () -> Date = { .now },
        audioUsageFile: URL? = nil
    ) {
        self.runtime = runtime
        self.preferencesStore = preferencesStore
        self.clock = clock
        self.audioUsage = AudioUsageSession(file: audioUsageFile)
        runtime.backend.configureMeetingDetection(Self.meetingConfiguration(preferencesStore.preferences))
        let initial = runtime.backend.refresh(at: clock())
        self.snapshot = initial
        self.preflight = initial.preflight
        self.incidents = runtime.backend.store.incidents(at: clock()).reversed()
        self.selectedControlOutputUID = initial.inventory?.routes.output
        self.isOnboardingPresented = runtime.backend.store.settings.onboardingCompletedAt == nil &&
            !preferencesStore.preferences.onboardingDismissed
        reloadOutputControls()
        alertVolume = runtime.backend.alertVolume()
        updateAudioUsage()
    }

    public var backend: AudioBackend { runtime.backend }
    public var settings: Settings { runtime.backend.store.settings }
    public var preferences: FrontendPreferences { preferencesStore.preferences }
    public var mixerAvailable: Bool { runtime.backend.mixerAvailable }
    public var availablePanelTabs: [PanelTab] {
        PanelTab.allCases.filter { mixerAvailable || $0 != .mixer }
    }
    public var availableSettingsSections: [SettingsSection] {
        SettingsSection.allCases.filter { mixerAvailable || ($0 != .mixer && $0 != .effects) }
    }
    public var availableShortcutActions: [ShortcutAction] {
        ShortcutAction.allCases.filter {
            mixerAvailable || ![.toggleMeetingMode, .appVolumeUp, .appVolumeDown, .appMute].contains($0)
        }
    }

    public var readiness: CallReadySummary {
        CallReadinessEvaluator.evaluate(snapshot: snapshot, preflight: preflight)
    }

    public var isInCallContext: Bool {
        snapshot.meetingMode || snapshot.meetingDetection.appliesMix
    }

    public var activeMeetingAppLabel: String? {
        if let bundle = snapshot.meetingDetection.bundleIDs.sorted().first {
            return AudioAppCatalog.displayName(for: bundle) + " · inferred"
        }
        return snapshot.meetingMode ? "Meeting Mix active" : nil
    }

    private static func meetingConfiguration(_ preferences: FrontendPreferences) -> MeetingDetectionConfiguration {
        MeetingDetectionConfiguration(enabled: preferences.automaticMeetingDetection == true,
                                      extraBundleIDs: preferences.extraMeetingBundleIDs,
                                      ignoredBundleIDs: preferences.ignoredBundleIDs)
    }

    public func resumeAutomaticMeetingDetection() {
        backend.resumeAutomaticMeetingDetection()
        refreshNow()
    }

    public var needsOnboarding: Bool {
        settings.onboardingCompletedAt == nil && !preferences.onboardingDismissed
    }

    public var inputDevices: [Endpoint] {
        filterDevices(direction: .input)
    }

    public var outputDevices: [Endpoint] {
        filterDevices(direction: .output)
    }

    public var currentInputEndpoint: Endpoint? {
        snapshot.inventory?.endpoint(snapshot.inventory?.routes.input, for: .input)
    }

    public var currentOutputEndpoint: Endpoint? {
        snapshot.inventory?.endpoint(snapshot.inventory?.routes.output, for: .output)
    }

    public var mixerRows: [MixerProcessRow] {
        let profile = snapshot.profile
        let pinned = settings.pinnedApps ?? []
        let ignored = preferences.ignoredBundleIDs
        let processes = snapshot.processes ?? []

        var rows: [MixerProcessRow] = []
        var groupedByBundle: [String: [AudioProcess]] = [:]
        var unidentified: [AudioProcess] = []

        for process in processes {
            if let bundleID = process.bundleID, !bundleID.isEmpty {
                groupedByBundle[bundleID, default: []].append(process)
            } else {
                unidentified.append(process)
            }
        }

        let knownBundleKeys = Set(groupedByBundle.keys).union(pinned).union(snapshot.mixer.keys)
        for bundleID in knownBundleKeys.sorted() {
            let group = groupedByBundle[bundleID] ?? []
            let isPlaying = group.contains(where: \.isPlaying)
            let isPinned = pinned.contains(bundleID)
            let isArmed = snapshot.mixer[bundleID] != nil
            guard isPlaying || isPinned || isArmed else { continue }
            rows.append(MixerProcessRow(
                id: "bundle:\(bundleID)",
                bundleID: bundleID,
                displayName: AudioAppCatalog.displayName(for: bundleID),
                category: AudioAppCatalog.categorize(
                    bundleID: bundleID,
                    extraMeetingIDs: preferences.extraMeetingBundleIDs
                ),
                pids: group.map(\.pid),
                isPlaying: isPlaying,
                isPinned: isPinned,
                isIgnored: ignored.contains(bundleID),
                isArmed: isArmed,
                health: snapshot.mixer[bundleID],
                mix: profile.appMixes[bundleID] ?? AppMix(),
                meetingLevel: profile.meetingLevels[bundleID],
                canArm: mixerAvailable && !ignored.contains(bundleID)
            ))
        }

        for process in unidentified where process.isPlaying {
            rows.append(MixerProcessRow(
                id: "proc:\(process.id):\(process.pid)",
                bundleID: nil,
                displayName: "Unidentified process (PID \(process.pid))",
                category: .other,
                pids: [process.pid],
                isPlaying: process.isPlaying,
                isPinned: false,
                isIgnored: false,
                isArmed: false,
                health: nil,
                mix: AppMix(),
                meetingLevel: nil,
                canArm: false
            ))
        }

        return rows.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying && !rhs.isPlaying }
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    // MARK: - Lifecycle

    public func start() {
        guard updatesTask == nil else { return }
        let stream = runtime.updates()
        updatesTask = Task { [weak self] in
            for await next in stream {
                guard let self else { break }
                self.applySnapshot(next)
            }
        }
        runtime.start()
        refreshNow()
    }

    public func stopObserving() {
        updatesTask?.cancel()
        updatesTask = nil
    }

    public func shutdown() throws {
        do {
            try runtime.shutdown()
            audioUsage.flush()
            audioUsage.disconnect()
            stopObserving()
        } catch {
            lastError = DiagnosticsCopy.message(for: error)
            throw error
        }
    }

    @discardableResult
    public func refreshNow() -> BackendSnapshot {
        let next = runtime.refresh()
        applySnapshot(next)
        return next
    }

    private func applySnapshot(_ next: BackendSnapshot) {
        let completed = next.sleepTimers.filter { key, status in
            status.phase == .held && snapshot.sleepTimers[key]?.phase != .held
        }
        snapshot = next
        if !completed.isEmpty {
            showToast(title: "Audio sleep timer ended",
                      detail: "Managed app mute requested. Cancel the timer hold to restore its current volume.")
        }
        recordingStatus = backend.recordingStatus
        microphoneNoiseStatus = backend.microphoneNoiseStatus
        updateMicrophoneActivityWarnings()
        updateListeningHistory(next)
        updateAudioUsage()
        preflight = next.preflight
        incidents = backend.store.incidents(at: clock()).reversed()
        if let selected = selectedControlOutputUID,
           next.inventory?.endpoint(selected, for: .output) == nil {
            selectedControlOutputUID = next.inventory?.routes.output
        } else if selectedControlOutputUID == nil {
            selectedControlOutputUID = next.inventory?.routes.output
        }
        if activePreview != nil, let expiresAt = previewExpiresAt, clock() >= expiresAt {
            activePreview = nil
            previewExpiresAt = nil
        }
        reloadOutputControls()
        alertVolume = backend.alertVolume()
    }

    // MARK: - Device Selection & Hardware Controls

    public private(set) var microphoneNoiseStatus: MicrophoneNoiseStatus?
    public private(set) var isStartingMicrophoneNoise = false
    public private(set) var microphoneNoiseStrength = 0.65

    public func startMicrophoneNoise(source: String, destination: String, strength: Double) async {
        guard !isStartingMicrophoneNoise, !isRunningMicTest, !isRunningToneTest else { return }
        isStartingMicrophoneNoise = true
        lastError = nil
        defer { isStartingMicrophoneNoise = false; refreshNow() }
        do {
            try await backend.startMicrophoneNoise(source: source, destination: destination, strength: strength)
            microphoneNoiseStrength = strength
        }
        catch { lastError = DiagnosticsCopy.message(for: error) }
    }

    public func stopMicrophoneNoise() {
        runAction { try backend.stopMicrophoneNoise() }
        refreshNow()
    }

    public func setMicrophoneNoiseStrength(_ value: Double) {
        runAction {
            try backend.setMicrophoneNoiseStrength(value)
            microphoneNoiseStrength = value
        }
    }

    public private(set) var recordingStatus: PlaybackRecordingStatus?
    public func startPlaybackRecording(for bundleID: String) {
        runAction {
            try backend.startRecording(for: bundleID)
            recordingStatus = backend.recordingStatus
        }
    }
    public func stopPlaybackRecording() {
        backend.stopRecording()
        recordingStatus = backend.recordingStatus
    }
    public func deletePlaybackRecording(_ url: URL) {
        runAction {
            try backend.deleteRecording(url)
            recordingStatus = backend.recordingStatus
        }
    }

    public private(set) var microphoneMuteReport: MicrophoneMuteReport?

    public func setMicrophoneMute(_ muted: Bool, on uid: String) {
        runAction {
            try backend.setMicrophoneMute(muted, on: uid)
            refreshNow()
            showHUD(symbol: muted ? "mic.slash.fill" : "mic.fill", title: muted ? "Microphone muted" : "Microphone unmuted")
        }
    }

    public func muteAllConnectedMicrophones() {
        microphoneMuteReport = nil
        runAction {
            let report = try backend.muteConnectedMicrophones()
            microphoneMuteReport = report
            refreshNow()
            showToast(title: report.allVerified ? "Connected microphones muted" : "Microphone mute incomplete",
                      detail: "\(report.muted.count) verified, \(report.unsupported.count) unsupported, \(report.failed.count) failed.")
        }
    }

    public func selectDefault(_ uid: String, for direction: Direction) {
        runAction {
            let name = snapshot.inventory?.endpoint(uid, for: direction)?.name ?? "Selected device"
            try backend.selectDefault(uid, for: direction)
            if direction == .output {
                selectedControlOutputUID = uid
            }
            canUndoProfile = false
            activePreview = nil
            refreshNow()
            showHUD(
                symbol: direction == .input ? "mic.fill" : "speaker.wave.2.fill",
                title: direction == .input ? "Input switched" : "Output switched",
                valueText: name
            )
            showToast(
                title: direction == .input ? "Input set to \(name)" : "Output set to \(name)",
                detail: "Route automation is on hold until you resume guard."
            )
        }
    }

    public func reloadOutputControls() {
        guard let uid = selectedControlOutputUID ?? snapshot.inventory?.routes.output else {
            outputControls = nil
            outputControlsError = "No active output endpoint."
            return
        }
        do {
            outputControls = try backend.outputControls(on: uid)
            outputControlsError = nil
        } catch {
            outputControls = nil
            outputControlsError = DiagnosticsCopy.message(for: error)
        }
    }

    public func selectControlOutput(_ uid: String) {
        selectedControlOutputUID = uid
        reloadOutputControls()
        alertVolume = backend.alertVolume()
    }

    @discardableResult
    public func setOutputVolume(_ value: Double, on uid: String) -> Bool {
        runAction {
            let clamped = min(1, max(0, value))
            let verified = try backend.setOutputVolume(clamped, on: uid)
            outputControls = verified
            outputControlsError = nil
            let pct = Int(((verified.volume ?? clamped) * 100).rounded())
            showHUD(symbol: "speaker.wave.3.fill", title: "Output volume", valueText: "\(pct)%", outputUID: uid)
        }
    }

    @discardableResult
    public func adjustDefaultOutputVolume(_ steps: Double) -> Bool {
        guard let uid = snapshot.inventory?.routes.output else { return false }
        return adjustOutputVolume(steps, on: uid)
    }

    @discardableResult
    public func adjustOutputVolume(_ steps: Double, on uid: String) -> Bool {
        guard let current = try? backend.outputControls(on: uid), current.canSetVolume,
              let value = current.volume else { return false }
        let step = (preferences.volumeStep ?? .normal).amount * steps
        if steps > 0, current.muted == true, current.canSetMute { _ = setOutputMute(false, on: uid) }
        return setOutputVolume(value + step, on: uid)
    }

    public func toggleDefaultOutputMute() -> Bool {
        guard let uid = snapshot.inventory?.routes.output,
              let current = try? backend.outputControls(on: uid), current.canSetMute,
              let muted = current.muted else { return false }
        return setOutputMute(!muted, on: uid)
    }

    public func setOutputBalance(_ value: Double, on uid: String) {
        runAction {
            let clamped = min(1, max(0, value))
            let verified = try backend.setOutputBalance(clamped, on: uid)
            outputControls = verified
            outputControlsError = nil
        }
    }

    public func setAlertVolume(_ value: Double) {
        runAction {
            let clamped = min(1, max(0, value))
            alertVolume = try backend.setAlertVolume(clamped)
        }
    }

    public func adjustAlertVolume(_ steps: Double) {
        let base = alertVolume ?? 0.5
        let step = (preferences.volumeStep ?? .normal).amount * steps
        setAlertVolume(base + step)
    }

    @discardableResult
    public func setOutputMute(_ muted: Bool, on uid: String) -> Bool {
        runAction {
            let verified = try backend.setOutputMute(muted, on: uid)
            outputControls = verified
            outputControlsError = nil
            showHUD(
                symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                title: muted ? "Output muted" : "Output unmuted", outputUID: uid
            )
        }
    }

    public func toggleFavoriteOutput(_ uid: String) {
        mutateSettings { next in
            if next.favoriteOutputs.contains(uid) {
                next.favoriteOutputs.remove(uid)
            } else {
                next.favoriteOutputs.insert(uid)
            }
        }
    }

    // MARK: - Guard, Pause, Bypass

    public func setInputGuardEnabled(_ enabled: Bool, preferredInputUID: String? = nil) {
        runAction {
            var next = settings
            guard let index = next.profiles.firstIndex(where: { $0.id == next.activeProfileID }) else {
                throw BackendError.invalidSettings
            }
            if enabled {
                let candidate = preferredInputUID
                    ?? next.profiles[index].inputUID
                    ?? snapshot.inventory?.routes.input
                    ?? inputDevices.first?.id
                guard let candidate, !candidate.isEmpty else {
                    throw BackendError.deviceUnavailable
                }
                next.profiles[index].inputUID = candidate
                next.profiles[index].guardInput = true
            } else {
                next.profiles[index].guardInput = false
            }
            try backend.updateSettings(next)
            if enabled && backend.mode != .bypassed {
                backend.resumeGuard()
            }
            refreshNow()
            showToast(title: enabled ? "Preferred mic guard enabled" : "Preferred mic guard turned off")
        }
    }

    public func setPreferredEndpoint(_ uid: String?, for direction: Direction) {
        mutateActiveProfile { profile in
            if direction == .input {
                profile.inputUID = uid
                if uid == nil { profile.guardInput = false }
            } else {
                profile.outputUID = uid
            }
        }
    }

    public func togglePrivateAudioFallback(_ uid: String) {
        mutateActiveProfile { profile in
            if let existing = profile.outputFallbacks.firstIndex(where: { $0.uid == uid }) {
                let wasApproved = profile.outputFallbacks[existing].approvedForPrivateAudio
                profile.outputFallbacks[existing] = Fallback(uid: uid, approvedForPrivateAudio: !wasApproved)
            } else {
                profile.outputFallbacks.append(Fallback(uid: uid, approvedForPrivateAudio: true))
            }
        }
    }

    public func removeOutputFallback(_ uid: String) {
        mutateActiveProfile { profile in
            profile.outputFallbacks.removeAll { $0.uid == uid }
        }
    }

    public func moveOutputFallback(uid: String, direction offset: Int) {
        mutateActiveProfile { profile in
            guard let index = profile.outputFallbacks.firstIndex(where: { $0.uid == uid }) else { return }
            let target = index + offset
            guard profile.outputFallbacks.indices.contains(target) else { return }
            profile.outputFallbacks.swapAt(index, target)
        }
    }

    public func addInputFallback(_ uid: String) {
        mutateActiveProfile { profile in
            guard !profile.inputFallbacks.contains(where: { $0.uid == uid }) else { return }
            profile.inputFallbacks.append(Fallback(uid: uid, approvedForPrivateAudio: false))
        }
    }

    public func removeInputFallback(_ uid: String) {
        mutateActiveProfile { profile in
            profile.inputFallbacks.removeAll { $0.uid == uid }
        }
    }

    public func pause(preset: PauseDurationPreset) {
        pause(minutes: Int(preset.interval / 60))
    }

    public func pause(minutes: Int) {
        let until = clock().addingTimeInterval(TimeInterval(max(1, minutes)) * 60)
        backend.pause(until: until)
        refreshNow()
        showToast(title: "Guard paused for \(max(1, minutes)) min")
    }

    public func resumeGuard() {
        backend.resumeGuard()
        refreshNow()
        showToast(title: "Guard resumed")
    }

    public func emergencyBypass() {
        runAction {
            try backend.emergencyBypass()
            activePreview = nil
            canUndoProfile = false
            isRunningMicTest = false
            isRunningToneTest = false
            refreshNow()
            showHUD(symbol: "bolt.slash.fill", title: "Emergency bypass")
            showToast(
                title: "Emergency bypass active",
                detail: "All taps released. Unmanaged audio may play on the system output."
            )
        }
    }

    public func exitBypass() {
        runAction {
            try backend.exitBypass()
            refreshNow()
            showToast(title: "Exited bypass", detail: "Routes are on hold until you resume guard.")
        }
    }

    // MARK: - Preflight & Explicit Hardware Tests

    public func runMicTest(on uid: String) async {
        guard !isRunningMicTest, !isRunningToneTest else {
            lastError = DiagnosticsCopy.message(for: BackendError.testInProgress)
            return
        }
        isRunningMicTest = true
        lastError = nil
        defer { isRunningMicTest = false; refreshNow() }
        do {
            let peak = try await backend.runMicrophoneTest(on: uid)
            micTestPeak = min(1, max(0, peak))
            micTestCheckedAt = clock()
            refreshNow()
        } catch {
            lastError = DiagnosticsCopy.message(for: error)
            refreshNow()
        }
    }

    public func playTestTone(on uid: String) async {
        guard !isRunningMicTest, !isRunningToneTest else {
            lastError = DiagnosticsCopy.message(for: BackendError.testInProgress)
            return
        }
        isRunningToneTest = true
        lastError = nil
        defer { isRunningToneTest = false }
        do {
            try await backend.playTestTone(on: uid)
            toneTestCheckedAt = clock()
            refreshNow()
        } catch {
            lastError = DiagnosticsCopy.message(for: error)
            refreshNow()
        }
    }

    // MARK: - Profiles (Preview, Apply, Undo, Manage)

    private var contextState = ContextProfileState()
    public private(set) var suggestedContextProfileID: String?

    public func evaluateContextProfiles(frontmostBundleID: String?) {
        let rules = settings.contextProfileRules ?? []
        let date = clock()
        let playing = snapshot.processes.map { Set($0.filter(\.isPlaying).compactMap(\.bundleID)) }
        let connected = snapshot.inventory.map { Set($0.devices.filter(\.isAlive).map(\.id)) }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        guard snapshot.mode == .active, activePreview == nil, !isOnboardingPresented,
              snapshot.inventory != nil else {
            contextState.reset()
            suggestedContextProfileID = nil
            return
        }
        let observation = ContextProfileObservation(playing: playing, foreground: frontmostBundleID,
                                                    connected: connected, localMinute: minute)
        let decision = contextState.evaluate(rules: rules, observation: observation,
                                             activeProfileID: settings.activeProfileID, at: date)
        suggestedContextProfileID = decision?.profileID
        guard let decision, decision.automatic, backend.canAutomaticallyApplyContextProfile(decision.profileID) else { return }
        // Mark consumed before refresh so an observation cannot recursively reapply.
        contextState.consume(decision.id)
        runAction {
            try backend.applyContextProfile(decision.profileID, at: date)
            suggestedContextProfileID = nil
            canUndoProfile = true
            refreshNow()
            showToast(title: "Context profile switched", detail: "Audio route unchanged.", allowsProfileUndo: true)
        }
    }

    public func setContextProfileRules(_ rules: [ContextProfileRule]) {
        guard rules.count <= 64, rules.allSatisfy(\.isValid) else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        contextState.reset()
        suggestedContextProfileID = nil
        mutateSettings { $0.contextProfileRules = rules }
    }

    public func previewProfile(_ id: String) {
        runAction {
            let preview = try backend.previewProfile(id, at: clock())
            activePreview = preview
            previewExpiresAt = clock().addingTimeInterval(60)
        }
    }

    public func confirmProfilePreview() {
        guard let preview = activePreview else { return }
        runAction {
            try backend.applyProfile(preview.id, at: clock())
            activePreview = nil
            previewExpiresAt = nil
            canUndoProfile = true
            refreshNow()
            showHUD(symbol: "person.2.crop.square.stack.fill", title: "Profile active", valueText: preview.profile.name)
            showToast(
                title: "Switched to \(preview.profile.name)",
                detail: "You can undo if routes have not changed externally.",
                allowsProfileUndo: true
            )
        }
    }

    public func cancelProfilePreview() {
        activePreview = nil
        previewExpiresAt = nil
    }

    public func undoLastProfile() {
        runAction {
            try backend.undoProfile(at: clock())
            canUndoProfile = false
            refreshNow()
            showToast(title: "Profile change undone")
        }
    }

    /// Import as inactive copies, using one validated settings transaction.
    @discardableResult
    public func importPresetArchive(_ archive: PresetArchive) -> Bool {
        let success = runAction {
            let next = try archive.appending(to: settings)
            try backend.updateSettings(next)
            canUndoProfile = false
            activePreview = nil
            refreshNow()
        }
        if success { showToast(title: "Presets imported", detail: "Saved as new copies. No preset was activated.") }
        return success
    }

    public func createProfile(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateSettings { next in
            var created = Profile(name: trimmed)
            created.inputUID = snapshot.inventory?.routes.input
            created.outputUID = snapshot.inventory?.routes.output
            next.profiles.append(created)
        }
        showToast(title: "Created profile \(trimmed)")
    }

    public func deleteProfile(id: String) {
        guard id != settings.activeProfileID else {
            lastError = "Switch to another profile before deleting the active profile."
            return
        }
        mutateSettings { next in
            next.profiles.removeAll { $0.id == id }
            next.contextProfileRules?.removeAll { $0.profileID == id }
        }
    }

    public func renameProfile(id: String, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateSettings { next in
            guard let index = next.profiles.firstIndex(where: { $0.id == id }) else { return }
            next.profiles[index].name = trimmed
        }
    }

    // MARK: - Per-App Mixer, Meeting Mix & Equalizer

    public func enableMixing(for bundleID: String) {
        runAction {
            try backend.enableMixing(for: bundleID)
            refreshNow()
        }
    }

    public func disableMixing(for bundleID: String) {
        runAction {
            try backend.disableMixing(for: bundleID)
            refreshNow()
        }
    }

    public func setAppGain(_ gain: Double, for bundleID: String) {
        let clamped = min(1, max(0, gain))
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.gain = clamped
            profile.appMixes[bundleID] = mix
        }
    }

    public func adjustAppVolume(_ steps: Double, for bundleID: String) {
        let direction = steps * (preferences.volumeStep ?? .normal).amount
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            if direction > 0 { mix.muted = false }
            mix.gain = min(1, max(0, mix.gain + direction))
            profile.appMixes[bundleID] = mix
        }
        if lastError == nil { showAppVolume(bundleID) }
    }

    public func hotkeyTarget(frontmostBundleID: String?) -> String? {
        let available = mixerRows.filter { !$0.isIgnored && $0.bundleID != nil }
        if let active = available.first(where: { $0.isPlaying && $0.bundleID == frontmostBundleID }) ??
            available.first(where: \.isPlaying) { return active.bundleID }
        guard frontmostBundleID != "com.auraldock.app",
              !preferences.ignoredBundleIDs.contains(frontmostBundleID ?? "") else { return nil }
        return frontmostBundleID
    }

    public func handleAppHotkey(_ action: ShortcutAction, frontmostBundleID: String?) {
        guard mixerAvailable, let bundleID = hotkeyTarget(frontmostBundleID: frontmostBundleID) else { return }
        if snapshot.mixer[bundleID] == nil {
            runAction { try backend.enableMixing(for: bundleID) }
            guard lastError == nil else { return }
        }
        switch action {
        case .appVolumeUp: adjustAppVolume(1, for: bundleID)
        case .appVolumeDown: adjustAppVolume(-1, for: bundleID)
        case .appMute:
            setAppMuted(!(snapshot.profile.appMixes[bundleID]?.muted ?? false), for: bundleID)
        default: return
        }
        if action == .appMute { showAppVolume(bundleID) }
    }

    private func showAppVolume(_ bundleID: String) {
        let mix = snapshot.profile.appMixes[bundleID] ?? AppMix()
        showHUD(symbol: mix.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                title: AudioAppCatalog.displayName(for: bundleID),
                valueText: mix.muted ? "Muted" : "\(Int((mix.gain * 100).rounded()))%", appBundleID: bundleID)
    }

    public func setAppBoost(_ boost: GainBoost, for bundleID: String) {
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.boost = boost
            profile.appMixes[bundleID] = mix
        }
    }

    public func setAudioDuckingRules(_ rules: [AudioDuckingRule]) {
        guard rules.count <= 64, Set(rules.map(\.id)).count == rules.count,
              rules.allSatisfy(\.isValid) else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { $0.duckingRules = rules }
    }

    public private(set) var listeningHistory = ListeningHistory()
    private var lastListeningWarning: Date?
    private var listeningProfileID: String?

    private func updateListeningHistory(_ next: BackendSnapshot) {
        if listeningProfileID != next.profile.id {
            listeningHistory.reset()
            listeningProfileID = next.profile.id
        }
        let enabled = Set(next.profile.appMixes.filter { $0.value.listeningLimit?.enabled == true }.map(\.key))
        listeningHistory.retain(enabled)
        guard next.mode != .bypassed else { listeningHistory.disconnect(); return }
        for bundle in enabled.sorted() {
            let sample = backend.managedListeningMeter(for: bundle)
            if listeningHistory.observe(sample, for: bundle) {
                let now = clock()
                if lastListeningWarning.map({ now.timeIntervalSince($0) >= 60 || now < $0 }) ?? true {
                    lastListeningWarning = now
                    showToast(title: "Digital audio ceiling engaged", detail: "Managed playback was attenuated. This does not measure acoustic exposure.")
                }
            }
        }
    }

    public func resetListeningHistory() {
        listeningHistory.reset()
        lastListeningWarning = nil
        refreshNow()
    }

    public func startSleepTimer(for bundleID: String, configuration: AudioSleepTimerConfiguration) {
        runAction {
            try backend.startSleepTimer(for: bundleID, configuration: configuration)
            refreshNow()
        }
    }

    public func cancelSleepTimer(for bundleID: String) {
        backend.cancelSleepTimer(for: bundleID)
        refreshNow()
    }

    public func setAudioUnitChain(_ chain: AudioUnitChain, for bundleID: String) {
        guard !bundleID.isEmpty, chain.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.audioUnitChain = chain
            profile.appMixes[bundleID] = mix
        }
    }

    public func setAudioDelay(_ delay: AudioDelay, for bundleID: String) {
        guard !bundleID.isEmpty, delay.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.audioDelay = delay
            profile.appMixes[bundleID] = mix
        }
    }

    public func setListeningLimit(_ limit: ListeningLimit, for bundleID: String) {
        guard !bundleID.isEmpty, limit.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.listeningLimit = limit
            profile.appMixes[bundleID] = mix
        }
    }

    public func setMonoAudio(_ mono: MonoAudio, for bundleID: String) {
        guard !bundleID.isEmpty, mono.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.monoAudio = mono
            profile.appMixes[bundleID] = mix
        }
    }

    public func setStereoBalance(_ balance: StereoBalance, for bundleID: String) {
        guard !bundleID.isEmpty, balance.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.stereoBalance = balance
            profile.appMixes[bundleID] = mix
        }
    }

    public func setBassEnhancement(_ bass: BassEnhancement, for bundleID: String) {
        guard !bundleID.isEmpty, bass.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.bassEnhancement = bass
            profile.appMixes[bundleID] = mix
        }
    }

    public func setSpatialSimulation(_ spatial: SpatialSimulation, for bundleID: String) {
        guard !bundleID.isEmpty, spatial.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.spatial = spatial
            profile.appMixes[bundleID] = mix
        }
    }

    public func setVolumeNormalization(_ normalization: VolumeNormalization, for bundleID: String) {
        guard !bundleID.isEmpty, normalization.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.normalization = normalization
            profile.appMixes[bundleID] = mix
        }
    }

    public func setVoiceClarity(_ clarity: VoiceClarity, for bundleID: String) {
        guard !bundleID.isEmpty, clarity.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.voiceClarity = clarity
            profile.appMixes[bundleID] = mix
        }
    }

    public func setAppLoudnessCompensation(_ enabled: Bool, for bundleID: String) {
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.loudnessCompensation = enabled
            profile.appMixes[bundleID] = mix
        }
    }

    public func setAppMuted(_ muted: Bool, for bundleID: String) {
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.muted = muted
            profile.appMixes[bundleID] = mix
        }
    }

    public func setAppOutput(_ outputUID: String?, for bundleID: String) {
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.outputUID = (outputUID?.isEmpty == false) ? outputUID : nil
            mix.additionalOutputUIDs?.removeAll { $0 == outputUID }
            profile.appMixes[bundleID] = mix
        }
    }

    public func setExperimentalMixedRates(_ enabled: Bool, for bundleID: String) {
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            mix.experimentalMixedRates = enabled ? true : nil
            profile.appMixes[bundleID] = mix
        }
    }

    public func toggleAdditionalAppOutput(_ uid: String, for bundleID: String) {
        mutateActiveProfile { profile in
            var mix = profile.appMixes[bundleID] ?? AppMix()
            let primary = mix.outputUID ?? snapshot.inventory?.routes.output
            guard uid != primary else { return }
            var outputs = mix.additionalOutputUIDs ?? []
            if outputs.contains(uid) {
                outputs.removeAll { $0 == uid }
            } else if outputs.count < 3 {
                outputs.append(uid)
            }
            mix.additionalOutputUIDs = outputs
            profile.appMixes[bundleID] = mix
        }
    }

    public func toggleAutomaticOutputPriority(_ enabled: Bool) {
        mutateActiveProfile { $0.automaticallyPreferOutputs = enabled }
    }

    public func setManagedSoftwareVolume(_ enabled: Bool, for uid: String) {
        mutateActiveProfile { profile in
            var levels = profile.softwareOutputLevels ?? [:]
            if enabled {
                levels[uid] = levels[uid] ?? 1
            } else {
                levels.removeValue(forKey: uid)
                profile.softwareMutedOutputs?.remove(uid)
            }
            profile.softwareOutputLevels = levels
        }
    }

    public func setMeetingLevel(_ level: Double?, for bundleID: String) {
        mutateActiveProfile { profile in
            if let level {
                profile.meetingLevels[bundleID] = min(1, max(0, level))
            } else {
                profile.meetingLevels.removeValue(forKey: bundleID)
            }
        }
    }

    public func setManagedGainCeiling(_ ceiling: Double) {
        mutateActiveProfile { profile in
            profile.managedGainCeiling = min(1, max(0, ceiling))
        }
    }

    public func setMeetingMode(_ enabled: Bool) {
        guard mixerAvailable else { return }
        backend.setMeetingMode(enabled)
        refreshNow()
        showHUD(
            symbol: enabled ? "person.2.wave.2.fill" : "person.2.wave.2",
            title: enabled ? "Meeting Mix on" : "Meeting Mix off"
        )
    }

    public func togglePinnedApp(_ bundleID: String) {
        mutateSettings { next in
            var pinned = next.pinnedApps ?? []
            if pinned.contains(bundleID) {
                pinned.remove(bundleID)
            } else {
                pinned.insert(bundleID)
            }
            next.pinnedApps = pinned
        }
    }

    public func toggleIgnoredApp(_ bundleID: String) {
        runAction {
            if snapshot.mixer[bundleID] != nil {
                try backend.disableMixing(for: bundleID)
            }
            try preferencesStore.update { prefs in
                if prefs.ignoredBundleIDs.contains(bundleID) {
                    prefs.ignoredBundleIDs.remove(bundleID)
                } else {
                    prefs.ignoredBundleIDs.insert(bundleID)
                }
            }
            backend.configureMeetingDetection(Self.meetingConfiguration(preferencesStore.preferences))
            refreshNow()
        }
    }

    public func equalizer(for outputUID: String, bundleID: String? = nil) -> Equalizer {
        if let bundleID, let appEQ = snapshot.profile.appMixes[bundleID]?.equalizer { return appEQ }
        return snapshot.profile.equalizers[outputUID] ?? Equalizer()
    }

    public func setEqualizer(_ equalizer: Equalizer, for outputUID: String, bundleID: String? = nil) {
        guard equalizer.isValid else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        mutateActiveProfile { profile in
            if let bundleID {
                var mix = profile.appMixes[bundleID] ?? AppMix()
                mix.equalizer = equalizer
                profile.appMixes[bundleID] = mix
            } else {
                profile.equalizers[outputUID] = equalizer
            }
        }
    }

    public func importHeadphoneCorrection(_ data: Data, for outputUID: String, bundleID: String? = nil) {
        runAction {
            guard let text = String(data: data, encoding: .utf8) else { throw BackendError.invalidSettings }
            let correction = try HeadphoneCorrection.parseParametricEQ(text)
            applyHeadphoneCorrection(correction, for: outputUID, bundleID: bundleID)
        }
    }

    public func applyHeadphoneCorrection(_ correction: Equalizer, for outputUID: String, bundleID: String? = nil) {
        guard correction.isValid, correction.correction != nil else {
            lastError = DiagnosticsCopy.message(for: BackendError.invalidSettings)
            return
        }
        var current = equalizer(for: outputUID, bundleID: bundleID)
        current.applyCorrectionLayer(correction)
        setEqualizer(current, for: outputUID, bundleID: bundleID)
    }

    public func saveEqualizer(_ equalizer: Equalizer, named name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !trimmed.isEmpty else { return }
        mutateSettings { next in
            var presets = next.savedEqualizers ?? []
            presets.append(SavedEqualizer(name: trimmed, equalizer: equalizer))
            next.savedEqualizers = presets
        }
    }

    public func renameEqualizer(_ id: UUID, to name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !trimmed.isEmpty else { return }
        mutateSettings { next in
            guard let index = next.savedEqualizers?.firstIndex(where: { $0.id == id }) else { return }
            next.savedEqualizers?[index].name = trimmed
        }
    }

    public func deleteEqualizer(_ id: UUID) {
        mutateSettings { $0.savedEqualizers?.removeAll { $0.id == id } }
    }

    public func applyEQPreset(_ preset: EQPreset, for outputUID: String) {
        setEqualizer(preset.equalizer, for: outputUID)
    }

    // MARK: - Onboarding

    @discardableResult
    public func completeOnboarding(
        preferredInputUID: String?,
        preferredOutputUID: String?,
        guardInput: Bool,
        approvedOutputUIDs: Set<String>,
        activateGuardNow: Bool
    ) -> Bool {
        runAction {
            var next = settings
            guard let index = next.profiles.firstIndex(where: { $0.id == next.activeProfileID }) else {
                throw BackendError.invalidSettings
            }
            next.profiles[index].inputUID = preferredInputUID
            next.profiles[index].guardInput = guardInput && preferredInputUID != nil
            next.profiles[index].outputUID = preferredOutputUID
            let previousFallbacks = next.profiles[index].outputFallbacks.map(\.uid)
            let existing = previousFallbacks.filter { approvedOutputUIDs.contains($0) }
            let added = approvedOutputUIDs.subtracting(existing).sorted()
            next.profiles[index].outputFallbacks = (existing + added).map {
                Fallback(uid: $0, approvedForPrivateAudio: true)
            }
            next.onboardingCompletedAt = clock()
            try backend.updateSettings(next)
            if activateGuardNow && backend.mode != .bypassed {
                backend.resumeGuard()
            }
            isOnboardingPresented = false
            selectedPanelTab = .overview
            isPanelPresented = true
            refreshNow()
            showToast(title: "AuralDock setup complete")
        }
    }

    @discardableResult
    public func skipOnboarding() -> Bool {
        runAction {
            try preferencesStore.update { $0.onboardingDismissed = true }
            isOnboardingPresented = false
            selectedPanelTab = .overview
            isPanelPresented = true
        }
    }

    public func reopenOnboarding() {
        isOnboardingPresented = true
    }

    // MARK: - Diagnostics & Preferences

    public func applyDiagnosticFix(_ fix: DiagnosticFixKind) {
        switch fix {
        case let .switchInput(uid, _):
            selectDefault(uid, for: .input)
        case .resumeGuard:
            resumeGuard()
        case .exitBypass:
            exitBypass()
        case .retryBypassCleanup:
            emergencyBypass()
        case .openPrivacySettings:
            onSystemPrivacyRequested?()
        case .openDevicesTab:
            selectedPanelTab = .devices
            isPanelPresented = true
        }
    }

    public func exportIncidentsJSON() throws -> Data {
        try backend.store.exportIncidents(at: clock())
    }

    public func clearIncidents() {
        runAction {
            try backend.store.clearIncidents()
            refreshNow()
            showToast(title: "Incident history cleared")
        }
    }

    public func setIncidentRetentionDays(_ days: Int) {
        let clamped = min(90, max(0, days))
        mutateSettings { $0.incidentRetentionDays = clamped }
    }

    public func updatePreferences(_ transform: (inout FrontendPreferences) -> Void) {
        runAction {
            let before = Self.meetingConfiguration(preferencesStore.preferences)
            try preferencesStore.update(transform)
            let after = Self.meetingConfiguration(preferencesStore.preferences)
            updateAudioUsage()
            if before != after {
                backend.configureMeetingDetection(after)
                refreshNow()
            }
        }
    }

    private func updateAudioUsage() {
        audioUsage.configure(enabled: preferences.audioUsageEnabled == true,
                             retentionDays: preferences.audioUsageRetentionDays ?? 30, at: clock())
        guard preferences.audioUsageEnabled == true else { return }
        let observation = AudioUsageObservation(snapshot: snapshot,
            ignored: preferences.ignoredBundleIDs, hidden: preferences.hiddenDevices ?? [])
        audioUsage.observe(observation, at: clock(), monotonic: .now)
    }

    public func resetAudioUsage() {
        audioUsage.reset()
    }

    public func clearError() {
        lastError = nil
    }

    public func dismissToast() {
        toast = nil
    }

    public func dismissHUD() {
        transientHUD = nil
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ url: URL) {
        guard let command = DeepLinkCommand.parse(url) else {
            lastError = "Unsupported AuralDock link."
            return
        }
        if command.changesAudioState, preferences.allowAudioControlLinks != true {
            lastError = "To use links that change audio, allow Audio Control Links in Settings → Automation."
            selectedSettingsSection = .automation
            isSettingsPresented = true
            return
        }
        switch command {
        case let .openPanel(tab):
            if let tab { selectedPanelTab = availablePanelTabs.contains(tab) ? tab : .overview }
            isPanelPresented = true
        case let .openSettings(section):
            if let section { selectedSettingsSection = availableSettingsSections.contains(section) ? section : .general }
            isSettingsPresented = true
        case .runPreflight:
            selectedPanelTab = .overview
            isPanelPresented = true
            refreshNow()
        case .emergencyBypass:
            emergencyBypass()
        case .exitBypass:
            exitBypass()
        case .resumeGuard:
            resumeGuard()
        case let .pause(minutes):
            pause(minutes: minutes)
        case let .previewProfile(id):
            selectedPanelTab = .profiles
            isPanelPresented = true
            previewProfile(id)
        case let .setMeetingMode(desired):
            setMeetingMode(desired ?? !snapshot.meetingMode)
        case let .setAppGain(bundleID, gain):
            setAppGain(gain, for: bundleID)
        case let .setAppMute(bundleID, muted):
            let currentMuted = snapshot.profile.appMixes[bundleID]?.muted ?? false
            setAppMuted(muted ?? !currentMuted, for: bundleID)
        case let .setAppOutput(bundleID, uid):
            setAppOutput(uid, for: bundleID)
        }
    }

    // MARK: - Helpers

    private func filterDevices(direction: Direction) -> [Endpoint] {
        let query = deviceSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hidden = preferences.hiddenDevices ?? []
        let devices = snapshot.inventory?.devices.filter { $0.supports(direction) && !hidden.contains($0.id) } ?? []
        guard !query.isEmpty else { return devices }
        return devices.filter {
            $0.name.lowercased().contains(query) || $0.transport.displayName.lowercased().contains(query)
        }
    }

    private func mutateSettings(_ transform: (inout Settings) -> Void) {
        runAction {
            var next = settings
            transform(&next)
            try backend.updateSettings(next)
            canUndoProfile = false
            activePreview = nil
            refreshNow()
        }
    }

    private func mutateActiveProfile(_ transform: (inout Profile) -> Void) {
        mutateSettings { next in
            guard let index = next.profiles.firstIndex(where: { $0.id == next.activeProfileID }) else { return }
            transform(&next.profiles[index])
        }
    }

    @discardableResult
    private func runAction(_ work: () throws -> Void) -> Bool {
        lastError = nil
        do {
            try work()
            return true
        } catch {
            lastError = DiagnosticsCopy.message(for: error)
            return false
        }
    }

    private func showToast(title: String, detail: String? = nil, allowsProfileUndo: Bool = false) {
        toast = ToastFeedback(title: title, detail: detail, allowsProfileUndo: allowsProfileUndo)
    }

    private func showHUD(symbol: String, title: String, valueText: String? = nil,
                         outputUID: String? = nil, appBundleID: String? = nil) {
        guard preferences.transientHUDEnabled else { return }
        transientHUD = TransientHUDMessage(symbolName: symbol, title: title, valueText: valueText,
                                          outputUID: outputUID, appBundleID: appBundleID)
    }
}
