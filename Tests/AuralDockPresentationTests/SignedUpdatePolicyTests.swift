import Foundation
import Testing
@testable import AuralDockPresentation

struct SignedUpdatePolicyTests {
    private var valid: [String: Any] {
        [
            "CFBundleIdentifier": SignedUpdatePolicy.bundleID,
            "SUFeedURL": SignedUpdatePolicy.feed,
            // Synthetic data for structural tests only; not a production key.
            "SUPublicEDKey": Data(repeating: 7, count: 32).base64EncodedString(),
            "SURequireSignedFeed": true,
            "SUSignedFeedFailureExpirationInterval": 0,
            "SUVerifyUpdateBeforeExtraction": true,
            "SUAllowsAutomaticUpdates": false,
            "SUEnableAutomaticChecks": false,
            "SUEnableSystemProfiling": false
        ]
    }
    @Test func distributionConfigurationRequiresAllFields() {
        #expect(SignedUpdatePolicy.configurationIsValid(valid))
        #expect(!SignedUpdatePolicy.configurationIsValid([:]))
        for key in valid.keys {
            var config = valid
            config.removeValue(forKey: key)
            #expect(!SignedUpdatePolicy.configurationIsValid(config))
        }
    }
    @Test func rejectsAlternateFeedsAndInvalidKeys() {
        for value in ["http://github.com/nikkkhil2935/AuralDock/releases/download/updates/appcast.xml",
                      SignedUpdatePolicy.feed + "?alternate=1",
                      "https://example.com/appcast.xml"] {
            var config = valid
            config["SUFeedURL"] = value
            #expect(!SignedUpdatePolicy.configurationIsValid(config))
        }
        for value in ["invalid", "", Data(repeating: 1, count: 31).base64EncodedString(),
                      Data(repeating: 0, count: 32).base64EncodedString()] {
            var config = valid
            config["SUPublicEDKey"] = value
            #expect(!SignedUpdatePolicy.configurationIsValid(config))
        }
        var config = valid
        config["CFBundleIdentifier"] = "com.other.app"
        #expect(!SignedUpdatePolicy.configurationIsValid(config))
    }
    @Test func rejectsInsecureUpdateOptions() {
        for key in ["SURequireSignedFeed","SUVerifyUpdateBeforeExtraction"] {
            var config = valid
            config[key] = false
            #expect(!SignedUpdatePolicy.configurationIsValid(config))
        }
        for key in ["SUAllowsAutomaticUpdates","SUEnableAutomaticChecks","SUEnableSystemProfiling"] {
            var config = valid
            config[key] = true
            #expect(!SignedUpdatePolicy.configurationIsValid(config))
        }
        var config = valid
        config["SUSignedFeedFailureExpirationInterval"] = 1728000
        #expect(!SignedUpdatePolicy.configurationIsValid(config))
    }
    @Test func channelsAndBusyPolicy() {
        #expect(UpdateChannel.stable.allowedChannels.isEmpty)
        #expect(UpdateChannel.preview.allowedChannels == ["preview"])
        #expect(!SignedUpdatePolicy.isBusy(recording: false, forwarding: false, testing: false))
        #expect(SignedUpdatePolicy.isBusy(recording: true, forwarding: false, testing: false))
        #expect(SignedUpdatePolicy.isBusy(recording: false, forwarding: true, testing: false))
        #expect(SignedUpdatePolicy.isBusy(recording: false, forwarding: false, testing: true))
    }
}
