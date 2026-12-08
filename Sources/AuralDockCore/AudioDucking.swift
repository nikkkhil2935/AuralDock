import Foundation

public struct AudioDuckingRule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var triggerBundleID: String
    public var targetBundleID: String
    public var level: Double
    public var enabled: Bool

    public init(id: UUID = UUID(), triggerBundleID: String, targetBundleID: String,
                level: Double = 0.25, enabled: Bool = true) {
        self.id = id
        self.triggerBundleID = triggerBundleID
        self.targetBundleID = targetBundleID
        self.level = level
        self.enabled = enabled
    }

    public var isValid: Bool {
        !triggerBundleID.isEmpty && !targetBundleID.isEmpty && triggerBundleID != targetBundleID &&
        level.isFinite && (0.05...1).contains(level)
    }
}

/// Holds a transient attenuation only. No saved gain is ever changed.
public struct AudioDuckingState: Sendable {
    private struct Observation: Sendable {
        var active = false
        var playingSince: Date?
        var stoppedSince: Date?
    }
    private var profileID: String?
    private var lastDate: Date?
    private var previousRules: [AudioDuckingRule] = []
    private var observations: [UUID: Observation] = [:]

    public init() {}
    public mutating func reset() { self = Self() }

    public mutating func evaluate(profileID: String, rules: [AudioDuckingRule],
                                  playing: Set<String>?, at date: Date) -> [String: Double] {
        guard let playing else { reset(); return [:] }
        if self.profileID != profileID || previousRules != rules ||
            (lastDate.map { date < $0 || date.timeIntervalSince($0) > 5 } ?? false) {
            reset()
        }
        self.profileID = profileID
        previousRules = rules
        lastDate = date
        var result: [String: Double] = [:]
        for rule in rules where rule.enabled && rule.isValid {
            var state = observations[rule.id] ?? Observation()
            if playing.contains(rule.triggerBundleID) {
                state.stoppedSince = nil
                if state.playingSince == nil { state.playingSince = date }
                if let start = state.playingSince, date.timeIntervalSince(start) >= 0.25 {
                    state.active = true
                }
            } else {
                state.playingSince = nil
                if state.stoppedSince == nil { state.stoppedSince = date }
                if let stop = state.stoppedSince, date.timeIntervalSince(stop) >= 1.5 {
                    state.active = false
                }
            }
            observations[rule.id] = state
            if state.active { result[rule.targetBundleID] = min(result[rule.targetBundleID] ?? 1, rule.level) }
        }
        return result
    }
}
