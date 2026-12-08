import Foundation
import AuralDockCore

public struct AudioUsageObservation: Equatable, Sendable {
    public let apps: [String: String]
    public let defaultOutput: [String: String]
    public let managedOutputs: [String: String]
    public let available: Bool

    public init(apps: [String: String], defaultOutput: [String: String] = [:],
                managedOutputs: [String: String] = [:], available: Bool = true) {
        self.apps = apps; self.defaultOutput = defaultOutput
        self.managedOutputs = managedOutputs; self.available = available
    }

    public init(snapshot: BackendSnapshot, ignored: Set<String>, hidden: Set<String>) {
        guard let processes = snapshot.processes else {
            self.init(apps: [:], available: false); return
        }
        let ids = Set(processes.filter(\.isPlaying).compactMap(\.bundleID))
            .subtracting(ignored).filter { AudioUsageHistory.validID($0) }
        let apps = Dictionary(uniqueKeysWithValues: ids.sorted().prefix(128).map {
            ($0, AudioAppCatalog.displayName(for: $0))
        })
        var defaults: [String: String] = [:]
        var managed: [String: String] = [:]
        if !apps.isEmpty, let inventory = snapshot.inventory {
            if let uid = inventory.routes.output, !hidden.contains(uid),
               let device = inventory.endpoint(uid, for: .output) {
                defaults[uid] = device.name
            }
            if snapshot.mode != .bypassed {
                for (bundle, outputs) in snapshot.observedManagedOutputs
                    where apps[bundle] != nil && snapshot.mixer[bundle] == .rendering {
                    for uid in outputs where !hidden.contains(uid) {
                        if let device = inventory.endpoint(uid, for: .output) {
                            managed[uid] = device.name
                        }
                    }
                }
            }
        }
        self.init(apps: apps, defaultOutput: defaults, managedOutputs: managed)
    }
}

public struct AudioUsageEntry: Codable, Equatable, Sendable {
    public var label: String
    public var seconds: Double
    var isValid: Bool { !label.isEmpty && label.utf8.count <= 256 && seconds.isFinite && (0...90000).contains(seconds) }
}

public struct AudioUsageDay: Codable, Equatable, Sendable {
    public var observedSeconds = 0.0
    public var apps: [String: AudioUsageEntry] = [:]
    public var defaultOutputs: [String: AudioUsageEntry] = [:]
    public var managedOutputs: [String: AudioUsageEntry] = [:]

    fileprivate var isValid: Bool {
        observedSeconds.isFinite && (0...90000).contains(observedSeconds) &&
        Self.valid(apps, max: 64) && Self.valid(defaultOutputs, max: 32) && Self.valid(managedOutputs, max: 32)
    }
    private static func valid(_ values: [String: AudioUsageEntry], max: Int) -> Bool {
        values.count <= max && values.allSatisfy { AudioUsageHistory.validID($0.key) && $0.value.isValid }
    }
    fileprivate mutating func add(_ seconds: Double, apps: [String: String],
                                  defaults: [String: String], managed: [String: String]) {
        if !apps.isEmpty { observedSeconds = min(90000, observedSeconds + seconds) }
        Self.add(seconds, values: apps, to: &self.apps, maximum: 64)
        Self.add(seconds, values: defaults, to: &self.defaultOutputs, maximum: 32)
        Self.add(seconds, values: managed, to: &self.managedOutputs, maximum: 32)
    }
    private static func add(_ seconds: Double, values: [String: String],
                            to entries: inout [String: AudioUsageEntry], maximum: Int) {
        for (id, label) in values.sorted(by: { $0.key < $1.key }) {
            guard AudioUsageHistory.validID(id), !label.isEmpty, label.utf8.count <= 256,
                  entries[id] != nil || entries.count < maximum else { continue }
            let prior = entries[id]?.seconds ?? 0
            entries[id] = AudioUsageEntry(label: label, seconds: min(90000, prior + seconds))
        }
    }
}

public struct AudioUsageHistory: Codable, Equatable, Sendable {
    public private(set) var version = 1
    public private(set) var days: [String: AudioUsageDay] = [:]
    public init() {}
    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 512 &&
            !id.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    public static func calendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
    }
    public static func dayKey(_ date: Date, calendar: Calendar = calendar()) -> String {
        let parts = calendar.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    public static func recentKeys(days: Int, at date: Date, calendar: Calendar = calendar()) -> [String] {
        (0..<min(30,max(1,days))).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: date))
                .map { dayKey($0, calendar: calendar) }
        }
    }
    public var isValid: Bool {
        version == 1 && days.count <= 30 && days.allSatisfy { key, value in
            let bytes = Array(key.utf8)
            return bytes.count == 10 && bytes[4] == 45 && bytes[7] == 45 &&
                bytes.enumerated().allSatisfy { i, b in i == 4 || i == 7 || (48...57).contains(b) } &&
                value.isValid
        }
    }
    public mutating func prune(days count: Int, at date: Date, calendar: Calendar = calendar()) {
        let keys = Set(Self.recentKeys(days: count, at: date, calendar: calendar))
        days = days.filter { keys.contains($0.key) }
    }
    public mutating func add(_ seconds: Double, day: String, apps: [String: String],
                             defaults: [String: String], managed: [String: String]) {
        guard seconds.isFinite, seconds > 0, seconds <= 3, !apps.isEmpty,
              days[day] != nil || days.count < 30 else { return }
        var data = days[day] ?? AudioUsageDay()
        data.add(seconds, apps: apps, defaults: defaults, managed: managed)
        days[day] = data
    }
    public func total(for keys: [String], entries: KeyPath<AudioUsageDay, [String: AudioUsageEntry]>) -> [String: AudioUsageEntry] {
        var result: [String: AudioUsageEntry] = [:]
        for key in keys {
            for (id, entry) in days[key]?[keyPath: entries] ?? [:] {
                result[id] = AudioUsageEntry(label: entry.label, seconds: (result[id]?.seconds ?? 0) + entry.seconds)
            }
        }
        return result
    }
}

/// Only intersect adjacent successful observations; never infer an interval
/// across sleep, missing data, time-zone changes or a wall-clock jump.
public struct AudioUsageAccumulator: Sendable {
    private struct Sample: Sendable {
        let observation: AudioUsageObservation
        let date: Date
        let instant: ContinuousClock.Instant
        let day: String
        let timezone: String
    }
    private var previous: Sample?
    public init() {}
    public mutating func disconnect() { previous = nil }
    public mutating func observe(_ observation: AudioUsageObservation, at date: Date,
                                 monotonic: ContinuousClock.Instant, calendar: Calendar = AudioUsageHistory.calendar(),
                                 history: inout AudioUsageHistory) {
        guard observation.available else { disconnect(); return }
        let current = Sample(observation: observation, date: date, instant: monotonic,
                             day: AudioUsageHistory.dayKey(date, calendar: calendar), timezone: calendar.timeZone.identifier)
        let prior = previous
        previous = current
        guard let prior, prior.day == current.day, prior.timezone == current.timezone else { return }
        let parts = prior.instant.duration(to: monotonic).components
        let elapsed = Double(parts.seconds) + Double(parts.attoseconds)/1e18
        let wall = date.timeIntervalSince(prior.date)
        guard elapsed > 0, elapsed <= 3, wall >= 0, abs(wall-elapsed) <= 1 else { return }
        func common(_ a: [String:String], _ b: [String:String]) -> [String:String] {
            b.filter { a[$0.key] != nil }
        }
        let apps = common(prior.observation.apps, observation.apps)
        history.add(elapsed, day: current.day, apps: apps,
                    defaults: common(prior.observation.defaultOutput, observation.defaultOutput),
                    managed: common(prior.observation.managedOutputs, observation.managedOutputs))
    }
}
