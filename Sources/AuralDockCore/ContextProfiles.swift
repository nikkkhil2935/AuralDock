import Foundation

public enum ContextTriggerKind: String, Codable, CaseIterable, Sendable {
    case playing, foreground, connected, time
    public var title: String {
        switch self {
        case .playing: "App playing audio"
        case .foreground: "Foreground app"
        case .connected: "Device connected"
        case .time: "Time of day"
        }
    }
}

public struct ContextProfileRule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var profileID: String
    public var kind: ContextTriggerKind
    public var value: String
    public var startMinute: Int
    public var endMinute: Int
    public var priority: Int
    public var enabled: Bool
    public var automatic: Bool

    public init(id: UUID = UUID(), profileID: String, kind: ContextTriggerKind,
                value: String = "", startMinute: Int = 0, endMinute: Int = 360,
                priority: Int = 0, enabled: Bool = true, automatic: Bool = false) {
        self.id = id; self.profileID = profileID; self.kind = kind; self.value = value
        self.startMinute = startMinute; self.endMinute = endMinute; self.priority = priority
        self.enabled = enabled; self.automatic = automatic
    }
    public var isValid: Bool {
        !profileID.isEmpty && (0...100).contains(priority) &&
        (kind == .time
         ? ((0..<1440).contains(startMinute) && (0..<1440).contains(endMinute) && startMinute != endMinute)
         : !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

public struct ContextProfileObservation: Sendable {
    public let playing: Set<String>?
    public let foreground: String?
    public let connected: Set<String>?
    public let localMinute: Int
    public init(playing: Set<String>?, foreground: String?, connected: Set<String>?, localMinute: Int) {
        self.playing = playing; self.foreground = foreground; self.connected = connected; self.localMinute = localMinute
    }
    public func matches(_ rule: ContextProfileRule) -> Bool {
        switch rule.kind {
        case .playing: return playing?.contains(rule.value) == true
        case .foreground: return foreground == rule.value
        case .connected: return connected?.contains(rule.value) == true
        case .time:
            guard (0..<1440).contains(localMinute) else { return false }
            if rule.startMinute < rule.endMinute { return localMinute >= rule.startMinute && localMinute < rule.endMinute }
            return localMinute >= rule.startMinute || localMinute < rule.endMinute
        }
    }
}

public enum ContextProfilePolicy {
    public static func routePolicyMatches(_ a: Profile, _ b: Profile) -> Bool {
        guard a.guardInput == b.guardInput, a.inputUID == b.inputUID, a.outputUID == b.outputUID,
              a.inputFallbacks == b.inputFallbacks, a.outputFallbacks == b.outputFallbacks,
              a.automaticallyPreferOutputs == b.automaticallyPreferOutputs else { return false }
        let ids = Set(a.appMixes.keys).union(b.appMixes.keys)
        return ids.allSatisfy { id in
            let left = a.appMixes[id] ?? AppMix()
            let right = b.appMixes[id] ?? AppMix()
            return left.outputUID == right.outputUID &&
                (left.additionalOutputUIDs ?? []) == (right.additionalOutputUIDs ?? []) &&
                (left.experimentalMixedRates == true) == (right.experimentalMixedRates == true)
        }
    }
}

public struct ContextProfileState: Sendable {
    private var previousRules: [ContextProfileRule] = []
    private var candidate: UUID?
    private var since: Date?
    private var last: Date?
    private var consumed: Set<UUID> = []
    public init() {}
    public mutating func reset() { self = Self() }
    public mutating func consume(_ id: UUID) { consumed.insert(id) }

    public mutating func evaluate(rules: [ContextProfileRule], observation: ContextProfileObservation,
                                  activeProfileID: String, at date: Date) -> ContextProfileRule? {
        if previousRules != rules || (last.map { date < $0 || date.timeIntervalSince($0) > 5 } ?? false) {
            reset()
        }
        previousRules = rules
        last = date
        let matches = rules.filter { $0.enabled && $0.isValid && observation.matches($0) }
            .sorted { lhs, rhs in
                lhs.priority == rhs.priority ? lhs.id.uuidString < rhs.id.uuidString : lhs.priority > rhs.priority
            }
        consumed.formIntersection(Set(matches.map(\.id)))
        guard let best = matches.first else { candidate = nil; since = nil; return nil }
        if best.profileID == activeProfileID { consume(best.id); return nil }
        if candidate != best.id { candidate = best.id; since = date; return nil }
        guard !consumed.contains(best.id), let since, date.timeIntervalSince(since) >= 1 else { return nil }
        return best
    }
}
