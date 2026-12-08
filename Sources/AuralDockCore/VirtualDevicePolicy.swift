import Foundation

public enum VirtualDevicePolicy {
    public static let microphoneUID = "com.auraldock.virtual.microphone.v1"
    public static let cableUID = "com.auraldock.virtual.cable.v1"
    public static func isOwned(_ uid: String) -> Bool { uid == microphoneUID || uid == cableUID }
    public static func allowsPlayback(destinations: [String], explicitPrimary: String?, defaultOutput: String?,
                                      processes: [AudioProcess]) -> Bool {
        guard !destinations.contains(microphoneUID) else { return false }
        guard destinations.contains(cableUID) else { return true }
        // No implicit system routing or known/unknown input-consuming source.
        // This is a conservative policy, not proof against external feedback.
        return explicitPrimary != nil && defaultOutput != cableUID &&
            !processes.isEmpty && processes.allSatisfy { $0.isRunningInput == false }
    }
    public static func isCompatible(_ endpoint: Endpoint, uid: String) -> Bool {
        endpoint.id == uid && endpoint.transport == .virtual && endpoint.isAlive &&
            endpoint.inputChannels == 2 && endpoint.outputChannels == 2
    }
}
