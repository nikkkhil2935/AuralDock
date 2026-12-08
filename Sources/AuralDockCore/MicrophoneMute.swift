import Foundation

public struct MicrophoneControls: Equatable, Sendable {
    public let muted: Bool?
    public let canSetMute: Bool
    public init(muted: Bool?, canSetMute: Bool) {
        self.muted = muted
        self.canSetMute = canSetMute
    }
}

public struct MicrophoneMuteReport: Equatable, Sendable {
    public var muted: [String] = []
    public var unsupported: [String] = []
    public var failed: [String] = []
    public init() {}
    public var allVerified: Bool { !muted.isEmpty && unsupported.isEmpty && failed.isEmpty }
}
