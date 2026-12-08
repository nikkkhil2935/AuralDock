#if os(macOS)
import Foundation
import AppKit
import Security
import AuralDockPresentation
#if canImport(Sparkle)
import Sparkle
#endif

@MainActor
final class SignedUpdateController: NSObject {
    private weak var model: AuralDockViewModel?
    #if canImport(Sparkle)
    private var controller: SPUStandardUpdaterController?
    private var channel: UpdateChannel = .stable
    #endif

    func start(model: AuralDockViewModel) {
        self.model = model
        #if canImport(Sparkle)
        guard SignedUpdatePolicy.configurationIsValid(Bundle.main.infoDictionary ?? [:]),
              Self.hasDistributionSignature() else {
            model.publishUpdateStatus(.unavailable); return
        }
        channel = model.preferences.updateChannel ?? .stable
        let updater = SPUStandardUpdaterController(startingUpdater: false,
            updaterDelegate: self, userDriverDelegate: nil)
        controller = updater
        updater.startUpdater()
        updater.updater.sendsSystemProfile = false
        updater.updater.automaticallyDownloadsUpdates = false
        updater.updater.automaticallyChecksForUpdates = false
        updater.updater.updateCheckInterval = 86400
        sync()
        #else
        model.publishUpdateStatus(.unavailable)
        #endif
    }

    private var busy: Bool {
        guard let model else { return true }
        return SignedUpdatePolicy.isBusy(recording: model.recordingStatus?.state == .recording,
            forwarding: model.isStartingMicrophoneNoise || model.microphoneNoiseStatus?.capturesAudio == true,
            testing: model.isRunningMicTest || model.isRunningToneTest)
    }

    func sync() {
        #if canImport(Sparkle)
        guard let model, let updater = controller?.updater else { return }
        let enabled = model.preferences.automaticUpdateChecks == true && !busy
        if updater.automaticallyChecksForUpdates != enabled {
            updater.automaticallyChecksForUpdates = enabled
        }
        if updater.automaticallyDownloadsUpdates { updater.automaticallyDownloadsUpdates = false }
        let next = model.preferences.updateChannel ?? .stable
        if next != channel && !updater.sessionInProgress {
            channel = next
            if enabled { updater.resetUpdateCycle() }
        }
        model.publishUpdateStatus(busy ? .busy : updater.sessionInProgress || !updater.canCheckForUpdates ? .checking : .ready)
        #endif
    }

    func checkNow() {
        #if canImport(Sparkle)
        sync()
        guard !busy, let controller, controller.updater.canCheckForUpdates else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
        sync()
        #endif
    }

    #if canImport(Sparkle)
    private static func hasDistributionSignature() -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let expression = #"anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and identifier "com.auraldock.app""#
        guard SecRequirementCreateWithString(expression as CFString, SecCSFlags(), &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, SecCSFlags(), &code) == errSecSuccess,
              let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
    }
    #endif
}

#if canImport(Sparkle)
extension SignedUpdateController: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> { channel.allowedChannels }
    func feedURLString(for updater: SPUUpdater) -> String? { SignedUpdatePolicy.feed }
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        // In the pinned SDK, raw value 0 is the explicit user-initiated check.
        guard !busy, updateCheck.rawValue == 0 || model?.preferences.automaticUpdateChecks == true else {
            throw NSError(domain: "com.auraldock.updates", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Automatic checks are disabled or audio work is active. Finish audio work before checking."])
        }
    }
}
#endif
#endif
