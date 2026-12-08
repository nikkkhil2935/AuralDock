import Foundation

public struct PlaybackRecordingStatus: Equatable, Sendable {
    public enum State: String, Sendable { case recording, saved, incomplete, failed }
    public let bundleID: String
    public let state: State
    public let seconds: Double
    public let fileURL: URL?
    public let detail: String?
    public init(bundleID: String, state: State, seconds: Double, fileURL: URL? = nil, detail: String? = nil) {
        self.bundleID = bundleID; self.state = state; self.seconds = seconds
        self.fileURL = fileURL; self.detail = detail
    }
}
