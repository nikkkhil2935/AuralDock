import Foundation

public struct AudioSleepTimerConfiguration: Equatable, Sendable {
    public let durationSeconds: Int
    public let fadeSeconds: Int
    public init(durationSeconds: Int, fadeSeconds: Int = 30) {
        self.durationSeconds = durationSeconds
        self.fadeSeconds = fadeSeconds
    }
    public var isValid: Bool {
        (60...43200).contains(durationSeconds) && (0...300).contains(fadeSeconds) &&
        fadeSeconds <= durationSeconds
    }
}

public struct AudioSleepTimerStatus: Equatable, Sendable {
    public enum Phase: String, Sendable { case countingDown, fading, held }
    public let phase: Phase
    public let remainingSeconds: Double
    public let durationSeconds: Int
    public let fadeSeconds: Int
    public let multiplier: Double
}

/// Transient gain overlays. ContinuousClock includes system sleep and is
/// unaffected by wall-clock/time-zone changes. Expired entries intentionally
/// remain as a zero-gain hold until explicit cancellation or disarm.
public struct AudioSleepTimerBook: Sendable {
    private struct Entry: Sendable {
        let configuration: AudioSleepTimerConfiguration
        let deadline: ContinuousClock.Instant

        func status(at now: ContinuousClock.Instant) -> AudioSleepTimerStatus {
            let parts = now.duration(to: deadline).components
            let remaining = min(Double(configuration.durationSeconds),
                                max(0, Double(parts.seconds) + Double(parts.attoseconds) / 1e18))
            let fade = Double(configuration.fadeSeconds)
            let phase: AudioSleepTimerStatus.Phase = remaining == 0 ? .held :
                fade > 0 && remaining < fade ? .fading : .countingDown
            let multiplier = remaining == 0 ? 0 : fade > 0 ? min(1, remaining / fade) : 1
            return AudioSleepTimerStatus(phase: phase, remainingSeconds: remaining,
                                         durationSeconds: configuration.durationSeconds,
                                         fadeSeconds: configuration.fadeSeconds, multiplier: multiplier)
        }
    }

    private var entries: [String: Entry] = [:]
    public init() {}
    public func contains(_ bundleID: String) -> Bool { entries[bundleID] != nil }
    public mutating func start(for bundleID: String, configuration: AudioSleepTimerConfiguration,
                               at now: ContinuousClock.Instant) throws {
        guard !bundleID.isEmpty, configuration.isValid, entries[bundleID] == nil, entries.count < 64 else {
            throw BackendError.invalidSettings
        }
        entries[bundleID] = Entry(configuration: configuration,
                                  deadline: now.advanced(by: .seconds(configuration.durationSeconds)))
    }
    public mutating func cancel(for bundleID: String) { entries.removeValue(forKey: bundleID) }
    public mutating func reset() { entries.removeAll() }
    public func multiplier(for bundleID: String, at now: ContinuousClock.Instant) -> Double {
        entries[bundleID]?.status(at: now).multiplier ?? 1
    }
    public func statuses(at now: ContinuousClock.Instant) -> [String: AudioSleepTimerStatus] {
        entries.mapValues { $0.status(at: now) }
    }
}
