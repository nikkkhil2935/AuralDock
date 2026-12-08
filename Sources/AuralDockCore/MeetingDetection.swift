import Foundation

public struct MeetingDetectionConfiguration: Equatable, Sendable {
    public static let defaultBundleIDs: Set<String> = [
        "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2",
        "com.cisco.webexmeetingsapp", "com.webex.meetingmanager", "com.cisco.webex",
        "com.tinyspeck.slackmacgap", "com.hnc.Discord", "com.skype.skype"
    ]
    public var enabled: Bool
    public let bundleIDs: Set<String>
    public init(enabled: Bool = false, extraBundleIDs: Set<String> = [], ignoredBundleIDs: Set<String> = []) {
        self.enabled = enabled
        self.bundleIDs = Self.defaultBundleIDs.union(extraBundleIDs.filter { !$0.isEmpty && $0.count <= 255 })
            .subtracting(ignoredBundleIDs)
    }
}

public struct MeetingDetectionStatus: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case off, waiting, candidate, active, ending, unavailable, suspended, manualOn, manualOff
    }
    public let phase: Phase
    public let bundleIDs: Set<String>
    public let appliesMix: Bool
    public static let off = Self(phase: .off, bundleIDs: [], appliesMix: false)
    public static let waiting = Self(phase: .waiting, bundleIDs: [], appliesMix: false)
    public static let suspended = Self(phase: .suspended, bundleIDs: [], appliesMix: false)
    public static func manual(_ enabled: Bool) -> Self {
        Self(phase: enabled ? .manualOn : .manualOff, bundleIDs: [], appliesMix: enabled)
    }
}

/// Pure policy: require input and output in the same allowed bundle (possibly
/// different processes). No inference from a running app or playback alone.
public struct MeetingDetector: Sendable {
    private var candidates: [String: ContinuousClock.Instant] = [:]
    private var active: [String: ContinuousClock.Instant] = [:]
    private var lastObservation: ContinuousClock.Instant?
    public init() {}
    public mutating func reset() { self = Self() }

    public mutating func evaluate(_ processes: [AudioProcess]?, configuration: MeetingDetectionConfiguration,
                                  at now: ContinuousClock.Instant) -> MeetingDetectionStatus {
        guard configuration.enabled else { reset(); return .off }
        if let lastObservation, lastObservation.duration(to: now) > .seconds(3) {
            // Never infer continuous evidence across sleep or a polling gap.
            candidates.removeAll()
            // Expire confirmed calls before refreshing evidence after a long gap.
            active = active.filter { $0.value.duration(to: now) < .seconds(8) }
        }
        lastObservation = now
        var inputs = Set<String>()
        var outputs = Set<String>()
        var unknown = processes == nil
        if let processes {
            for process in processes {
                guard let bundle = process.bundleID, configuration.bundleIDs.contains(bundle) else { continue }
                if process.isRunningInput == true { inputs.insert(bundle) }
                if process.isRunningInput == nil { unknown = true }
                if process.isPlaying { outputs.insert(bundle) }
            }
        }
        let strong = inputs.intersection(outputs)
        candidates = candidates.filter { strong.contains($0.key) && active[$0.key] == nil }
        active = active.filter { configuration.bundleIDs.contains($0.key) }
        for bundle in strong where active[bundle] == nil {
            if let since = candidates[bundle], since.duration(to: now) >= .seconds(2) {
                active[bundle] = now
                candidates.removeValue(forKey: bundle)
            } else if candidates[bundle] == nil { candidates[bundle] = now }
        }
        // Once confirmed, microphone input alone can maintain the inference
        // during quiet moments. No-output/no-input and unavailable observations
        // expire after an eight-second grace period.
        for bundle in Array(active.keys) {
            if inputs.contains(bundle) { active[bundle] = now }
            else if let last = active[bundle], last.duration(to: now) >= .seconds(8) {
                active.removeValue(forKey: bundle)
            }
        }
        if !active.isEmpty {
            let ids = Set(active.keys)
            let phase: MeetingDetectionStatus.Phase = ids.isDisjoint(with: inputs) ? (unknown ? .unavailable : .ending) : .active
            return MeetingDetectionStatus(phase: phase, bundleIDs: ids, appliesMix: true)
        }
        if !candidates.isEmpty {
            return MeetingDetectionStatus(phase: .candidate, bundleIDs: Set(candidates.keys), appliesMix: false)
        }
        return unknown ? MeetingDetectionStatus(phase: .unavailable, bundleIDs: [], appliesMix: false) : .waiting
    }
}
