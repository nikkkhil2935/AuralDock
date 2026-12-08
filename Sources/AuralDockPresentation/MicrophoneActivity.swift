import Foundation
import AuralDockCore

public struct MicrophoneActivityItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let bundleID: String?
    public let pids: [Int32]
}

public struct MicrophoneActivityReport: Equatable, Sendable {
    public enum Coverage: Equatable, Sendable { case observed, partial, unavailable }
    public let coverage: Coverage
    public let active: [MicrophoneActivityItem]
    // Internal evidence: unknown reads are not negative observations.
    let unknownIDs: Set<String>

    public init(processes: [AudioProcess]?) {
        guard let processes else {
            coverage = .unavailable; active = []; unknownIDs = []
            return
        }
        var grouped: [String: [AudioProcess]] = [:]
        for process in processes {
            let key = process.bundleID.flatMap { $0.isEmpty ? nil : $0 }.map { "bundle:" + $0 }
                ?? "process:\(process.id):\(process.pid)"
            grouped[key, default: []].append(process)
        }
        var activeItems: [MicrophoneActivityItem] = []
        var unknown = Set<String>()
        var missing = false
        for (key, group) in grouped {
            let running = group.filter { $0.isRunningInput == true }
            if group.contains(where: { $0.isRunningInput == nil }) { missing = true; unknown.insert(key) }
            if !running.isEmpty {
                activeItems.append(MicrophoneActivityItem(id: key,
                    bundleID: running.first.flatMap { $0.bundleID }.flatMap { $0.isEmpty ? nil : $0 },
                    pids: Array(Set(running.map(\.pid))).sorted()))
            }
        }
        coverage = missing ? .partial : .observed
        active = activeItems.sorted { $0.id < $1.id }
        unknownIDs = unknown
    }
}

/// Volatile warnings only. Do not treat failed property reads as a stop.
/// Aggregate events and throttle to avoid repeated notifications.
public struct MicrophoneActivityWarningState: Sendable {
    private var knownActive = Set<String>()
    private var lastWarning: ContinuousClock.Instant?
    public init() {}
    public mutating func reset() { self = Self() }
    public mutating func observe(_ report: MicrophoneActivityReport, at now: ContinuousClock.Instant) -> [MicrophoneActivityItem] {
        guard report.coverage != .unavailable else { return [] }
        let current = Set(report.active.map(\.id))
        let additions = report.active.filter { !knownActive.contains($0.id) }
        // A missing individual reading never re-arms its warning. A complete
        // observation without that process (or explicit inactive) does.
        knownActive = current.union(knownActive.intersection(report.unknownIDs))
        guard !additions.isEmpty,
              lastWarning.map({ $0.duration(to: now) >= .seconds(15) }) ?? true else { return [] }
        lastWarning = now
        return additions
    }
}
