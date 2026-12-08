import Foundation
import Testing
@testable import AuralDockCore
@testable import AuralDockPresentation

@MainActor
struct AuralDockPresentationTests {
    @Test func bluetoothRiskAndSuggestedFixFlow() throws {
        let hardware = FixtureAudioHardware(
            routes: Routes(input: "airpods-pro", output: "airpods-pro")
        )
        let driver = FixtureRuntimeDriver(hardware: hardware, mixer: nil)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        #expect(model.readiness.state == .inferred)
        #expect(model.readiness.isInferred)
        #expect(!model.readiness.isVerified)
        #expect(model.readiness.banners.contains { $0.code == .bluetoothQualityRisk })

        let btBanner = try #require(model.readiness.banners.first { $0.code == .bluetoothQualityRisk })
        let fix = try #require(btBanner.fixAction)
        model.applyDiagnosticFix(fix)

        #expect(model.snapshot.inventory?.routes.input == "built-in-mic")
        #expect(model.snapshot.mode == .manualHold)
        #expect(model.readiness.state == .attention)

        model.resumeGuard()
        #expect(model.snapshot.mode == .active)
        #expect(model.readiness.state == .verified)
        #expect(model.readiness.isVerified)
    }

    @Test func profilePreviewApplyAndUndoLifecycle() throws {
        let hardware = FixtureAudioHardware()
        let driver = FixtureRuntimeDriver(hardware: hardware)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        // Configure Music profile with wired headphones and built-in mic
        var updated = model.settings
        updated.profiles[1].inputUID = "built-in-mic"
        updated.profiles[1].outputUID = "wired-cans"
        try model.backend.updateSettings(updated)
        model.refreshNow()

        model.previewProfile("music")
        let preview = try #require(model.activePreview)
        #expect(preview.changes.count == 2)
        #expect(preview.unavailableDirections.isEmpty)

        model.confirmProfilePreview()
        #expect(model.settings.activeProfileID == "music")
        #expect(hardware.routes == Routes(input: "built-in-mic", output: "wired-cans"))
        #expect(model.canUndoProfile)
        #expect(model.toast?.allowsProfileUndo == true)

        model.undoLastProfile()
        #expect(model.settings.activeProfileID == "work")
        #expect(hardware.routes == Routes(input: "usb-desk-mic", output: "airpods-pro"))
        #expect(!model.canUndoProfile)
    }

    @Test func mixerGroupingHonorsUnidentifiedProcessesAndMeetingMode() throws {
        let hardware = FixtureAudioHardware()
        let mixer = FixtureAudioMixer()
        let driver = FixtureRuntimeDriver(hardware: hardware, mixer: mixer)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        // Unidentified PID 888 must remain separate from bundled rows
        let rows = model.mixerRows
        #expect(rows.contains { $0.bundleID == "com.spotify.client" && $0.isPlaying })
        #expect(rows.contains { $0.bundleID == nil && $0.pids == [888] })
        #expect(rows.first { $0.bundleID == nil }?.canArm == false)

        model.enableMixing(for: "com.spotify.client")
        model.setAppGain(0.85, for: "com.spotify.client")
        model.setMeetingLevel(0.2, for: "com.spotify.client")
        #expect(mixer.requests["com.spotify.client"]?.gain == 0.85)

        model.setMeetingMode(true)
        #expect(mixer.requests["com.spotify.client"]?.gain == 0.2)

        model.toggleIgnoredApp("com.spotify.client")
        #expect(model.preferences.ignoredBundleIDs.contains("com.spotify.client"))
        #expect(mixer.requests["com.spotify.client"] == nil)
    }

    @Test func onboardingPersistsDevicesAndApprovedFallbacks() {
        let hardware = FixtureAudioHardware()
        let driver = FixtureRuntimeDriver(hardware: hardware, mixer: nil)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        #expect(model.needsOnboarding)
        model.completeOnboarding(
            preferredInputUID: "usb-desk-mic",
            preferredOutputUID: "airpods-pro",
            guardInput: true,
            approvedOutputUIDs: ["wired-cans"],
            activateGuardNow: true
        )

        #expect(!model.needsOnboarding)
        #expect(model.settings.onboardingCompletedAt != nil)
        #expect(model.snapshot.profile.guardInput)
        #expect(model.snapshot.profile.inputUID == "usb-desk-mic")
        #expect(model.snapshot.profile.outputFallbacks == [Fallback(uid: "wired-cans", approvedForPrivateAudio: true)])
    }

    @Test func outputControlsHonorCapabilitiesAndReadback() {
        let hardware = FixtureAudioHardware()
        let driver = FixtureRuntimeDriver(hardware: hardware, mixer: nil)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        model.selectControlOutput("hdmi-display")
        #expect(model.outputControls?.canSetVolume == false)
        #expect(model.outputControls?.canSetMute == false)

        model.selectControlOutput("built-in-spk")
        #expect(model.outputControls?.canSetVolume == true)
        model.setOutputVolume(0.4, on: "built-in-spk")
        #expect(model.outputControls?.volume == 0.4)
        model.setOutputMute(true, on: "built-in-spk")
        #expect(model.outputControls?.muted == true)
    }

    @Test func explicitTestsAndBypassBehavior() async {
        let hardware = FixtureAudioHardware()
        let mixer = FixtureAudioMixer()
        let driver = FixtureRuntimeDriver(hardware: hardware, mixer: mixer)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        await model.runMicTest(on: "usb-desk-mic")
        #expect(model.micTestPeak == 0.42)
        await model.playTestTone(on: "airpods-pro")
        #expect(model.toneTestCheckedAt != nil)

        model.emergencyBypass()
        #expect(model.snapshot.mode == .bypassed)
        #expect(model.readiness.bypassDisclosure != nil)

        await model.runMicTest(on: "usb-desk-mic")
        #expect(model.lastError != nil)

        model.exitBypass()
        #expect(model.snapshot.mode == .manualHold)
    }

    @Test func deepLinksRequireOptInToChangeAudio() throws {
        let parsedProfile = DeepLinkCommand.parse(try #require(URL(string: "auraldock://profile/focus")))
        #expect(parsedProfile == .previewProfile(id: "focus"))

        let parsedMix = DeepLinkCommand.parse(try #require(URL(string: "auraldock://mix/com.spotify.client/40")))
        #expect(parsedMix == .setAppGain(bundleID: "com.spotify.client", gain: 0.4))

        let parsedBypass = DeepLinkCommand.parse(try #require(URL(string: "auraldock://bypass")))
        #expect(parsedBypass == .emergencyBypass)

        let hardware = FixtureAudioHardware()
        let driver = FixtureRuntimeDriver(hardware: hardware)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        model.handleDeepLink(try #require(URL(string: "auraldock://settings/diagnostics")))
        #expect(model.isSettingsPresented)
        #expect(model.selectedSettingsSection == .diagnostics)

        let bypass = try #require(URL(string: "auraldock://bypass"))
        model.handleDeepLink(bypass)
        #expect(model.snapshot.mode == .active)
        #expect(model.selectedSettingsSection == .automation)
        model.updatePreferences { $0.allowAudioControlLinks = true }
        model.handleDeepLink(bypass)
        #expect(model.snapshot.mode == .bypassed)
    }

    @Test func alertVolumeUpdateClampsAndPersists() {
        let hardware = FixtureAudioHardware()
        let driver = FixtureRuntimeDriver(hardware: hardware)
        let model = AuralDockViewModel(runtime: driver, preferencesStore: PreferencesStore())

        #expect(model.alertVolume == 0.75)
        model.setAlertVolume(0.4)
        #expect(model.alertVolume == 0.4)
        #expect(hardware.simulatedAlertVolume == 0.4)
        model.adjustAlertVolume(2)
        #expect(model.alertVolume == 0.525)
        model.setAlertVolume(1.5)
        #expect(model.alertVolume == 1.0)
    }
}
