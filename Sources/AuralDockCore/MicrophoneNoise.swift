import Foundation

public struct MicrophoneNoiseStatus: Equatable, Sendable {
    public enum State: String, Sendable { case active, stopped, failed, cleanupPending }
    public let state: State
    public let sourceUID: String
    public let destinationUID: String
    public let rawPeak: Double
    public let cleanPeak: Double
    public let detail: String?
    public init(state: State, sourceUID: String, destinationUID: String, rawPeak: Double = 0, cleanPeak: Double = 0, detail: String? = nil) {
        self.state = state; self.sourceUID = sourceUID; self.destinationUID = destinationUID
        self.rawPeak = rawPeak; self.cleanPeak = cleanPeak; self.detail = detail
    }
    public var capturesAudio: Bool { state == .active }
}

public enum MicrophoneNoisePolicy {
    public static func allows(source: Endpoint, destination: Endpoint, routes: Routes) -> Bool {
        source.supports(.input) && [.builtIn, .usb, .wired, .bluetooth].contains(source.transport) &&
        destination.supports(.input) && destination.supports(.output) &&
        destination.transport == .virtual && destination.id != VirtualDevicePolicy.cableUID &&
        source.id != destination.id && routes.output != destination.id
    }
}
