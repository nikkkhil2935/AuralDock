import Foundation

public struct ListeningLimit: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var peakDBFS: Double
    public init(enabled: Bool = false, peakDBFS: Double = -12) {
        self.enabled = enabled
        self.peakDBFS = peakDBFS
    }
    public var isValid: Bool { (-30 ... -3).contains(peakDBFS) }
    public static let off = ListeningLimit()
}

public struct ListeningMeterSample: Equatable, Sendable {
    public let sessionID: UUID
    public let rate: Double
    public let frames, activeFrames, limitedFrames, energyMicrounits: UInt64
    public let blockPeak: Double
    public init(sessionID: UUID, rate: Double, frames: UInt64, activeFrames: UInt64,
                limitedFrames: UInt64, energyMicrounits: UInt64, blockPeak: Double) {
        self.sessionID = sessionID; self.rate = rate; self.frames = frames
        self.activeFrames = activeFrames; self.limitedFrames = limitedFrames
        self.energyMicrounits = energyMicrounits; self.blockPeak = blockPeak
    }
    public var isValid: Bool {
        (32000...192000).contains(rate) && (0...1).contains(blockPeak) &&
        activeFrames <= frames && limitedFrames <= frames &&
        Double(energyMicrounits) <= Double(frames) * 1000000
    }
}

public struct ListeningSummary: Equatable, Sendable {
    public fileprivate(set) var observedSeconds = 0.0
    public fileprivate(set) var activeSeconds = 0.0
    public fileprivate(set) var limitedSeconds = 0.0
    public fileprivate(set) var energySeconds = 0.0
    public fileprivate(set) var latestPeak: Double?
    public var rmsDBFS: Double? {
        guard observedSeconds > 0, energySeconds > 0 else { return nil }
        return 10 * log10(energySeconds / observedSeconds)
    }
    public var peakDBFS: Double? {
        guard let latestPeak, latestPeak > 0 else { return nil }
        return 20 * log10(latestPeak)
    }
}

/// Session-local digital playback statistics. No sample storage, calendar
/// history, user identifiers beyond current app keys, or acoustic-dose claims.
public struct ListeningHistory: Sendable {
    public private(set) var summaries: [String: ListeningSummary] = [:]
    private var baselines: [String: ListeningMeterSample] = [:]
    private var consecutiveLimited: [String: Double] = [:]
    public init() {}
    public mutating func reset() { self = Self() }
    public mutating func retain(_ enabled: Set<String>) {
        summaries = summaries.filter { enabled.contains($0.key) }
        baselines = baselines.filter { enabled.contains($0.key) }
        consecutiveLimited = consecutiveLimited.filter { enabled.contains($0.key) }
    }
    public mutating func disconnect() {
        baselines.removeAll(); consecutiveLimited.removeAll()
        for key in Array(summaries.keys) { summaries[key]?.latestPeak = nil }
    }

    /// Returns true once when the ceiling was exceeded for at least one second
    /// of consecutive observed render intervals. Missing samples are not inferred.
    @discardableResult
    public mutating func observe(_ sample: ListeningMeterSample?, for bundle: String) -> Bool {
        guard let sample, sample.isValid else {
            baselines.removeValue(forKey: bundle)
            consecutiveLimited.removeValue(forKey: bundle)
            summaries[bundle]?.latestPeak = nil
            return false
        }
        var summary = summaries[bundle] ?? ListeningSummary()
        let previous = baselines.updateValue(sample, forKey: bundle)
        defer { summaries[bundle] = summary }
        summary.latestPeak = sample.frames > 0 ? sample.blockPeak : nil
        guard let previous, previous.sessionID == sample.sessionID, previous.rate == sample.rate,
              sample.frames >= previous.frames, sample.activeFrames >= previous.activeFrames,
              sample.limitedFrames >= previous.limitedFrames, sample.energyMicrounits >= previous.energyMicrounits else {
            consecutiveLimited[bundle] = 0; return false
        }
        let frames = sample.frames - previous.frames
        guard frames > 0 else { summary.latestPeak = nil; return false }
        let active = sample.activeFrames - previous.activeFrames
        let limited = sample.limitedFrames - previous.limitedFrames
        let energy = sample.energyMicrounits - previous.energyMicrounits
        guard active <= frames, limited <= frames, Double(energy) <= Double(frames) * 1000000 else {
            consecutiveLimited[bundle] = 0; return false
        }
        summary.observedSeconds += Double(frames) / sample.rate
        summary.activeSeconds += Double(active) / sample.rate
        summary.limitedSeconds += Double(limited) / sample.rate
        summary.energySeconds += Double(energy) / 1000000 / sample.rate
        let prior = consecutiveLimited[bundle] ?? 0
        let current = limited > 0 ? prior + Double(limited) / sample.rate : 0
        consecutiveLimited[bundle] = current
        return prior < 1 && current >= 1
    }
}
