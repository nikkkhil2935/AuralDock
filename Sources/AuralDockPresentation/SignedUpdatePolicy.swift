import Foundation

public enum UpdateChannel: String, Codable, CaseIterable, Sendable {
    case stable, preview
    public var allowedChannels: Set<String> { self == .preview ? ["preview"] : [] }
}
public enum UpdateAvailability: Equatable, Sendable {
    case unavailable, ready, busy, checking
}
public enum SignedUpdatePolicy {
    // Separate explicitly published signed release, never the latest preview asset.
    public static let feed = "https://github.com/nikkkhil2935/AuralDock/releases/download/updates/appcast.xml"
    public static let bundleID = "com.auraldock.app"

    public static func configurationIsValid(_ values: [String: Any]) -> Bool {
        guard values["CFBundleIdentifier"] as? String == bundleID,
              values["SUFeedURL"] as? String == feed,
              let raw = values["SUPublicEDKey"] as? String,
              let key = Data(base64Encoded: raw), key.count == 32,
              key.contains(where: { $0 != 0 }),
              values["SURequireSignedFeed"] as? Bool == true,
              values["SUSignedFeedFailureExpirationInterval"] as? Int == 0,
              values["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              values["SUAllowsAutomaticUpdates"] as? Bool == false,
              values["SUEnableAutomaticChecks"] as? Bool == false,
              values["SUEnableSystemProfiling"] as? Bool == false else { return false }
        return true
    }
    public static func isBusy(recording: Bool, forwarding: Bool, testing: Bool) -> Bool {
        recording || forwarding || testing
    }
}
