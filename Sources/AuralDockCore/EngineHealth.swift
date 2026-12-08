import Foundation

public struct EngineHealthSample: Equatable, Codable, Sendable {
    public let sessionID: UUID
    public let sampleRate: Double
    public let configuredDelayMS: Int
    public let frames, callbacks, invalidBuffers, timestampGaps: UInt64
    public let estimatedMissingFrames, overBudget, timedCallbacks, peakRenderMicros: UInt64
    public let recordingDroppedFrames: UInt64
    public let watchdogTriggered: Bool

    public init(sessionID: UUID, sampleRate: Double, configuredDelayMS: Int, frames: UInt64,
                callbacks: UInt64, invalidBuffers: UInt64, timestampGaps: UInt64,
                estimatedMissingFrames: UInt64, overBudget: UInt64, timedCallbacks: UInt64,
                peakRenderMicros: UInt64, recordingDroppedFrames: UInt64, watchdogTriggered: Bool) {
        self.sessionID = sessionID; self.sampleRate = sampleRate; self.configuredDelayMS = configuredDelayMS
        self.frames = frames; self.callbacks = callbacks; self.invalidBuffers = invalidBuffers
        self.timestampGaps = timestampGaps; self.estimatedMissingFrames = estimatedMissingFrames
        self.overBudget = overBudget; self.timedCallbacks = timedCallbacks; self.peakRenderMicros = peakRenderMicros
        self.recordingDroppedFrames = recordingDroppedFrames; self.watchdogTriggered = watchdogTriggered
    }
    public var valid: Bool {
        sampleRate.isFinite && (32000...192000).contains(sampleRate) && (0...1000).contains(configuredDelayMS)
    }
    public var peakRenderMS: Double? { timedCallbacks > 0 ? Double(peakRenderMicros)/1000 : nil }
    public var overBudgetFraction: Double? {
        timedCallbacks > 0 && overBudget <= timedCallbacks ? Double(overBudget)/Double(timedCallbacks) : nil
    }
}

/// Export only anonymous session counters and coarse availability. No names,
/// bundle/device IDs, PIDs, paths, audio, session UUIDs or absolute timestamps.
public struct EngineHealthReport: Codable, Sendable {
    public struct Session: Codable, Sendable {
        public let state: String
        public let rate: Double?
        public let configuredDelayMS: Int?
        public let callbacks, frames, invalidBuffers, timestampGaps: UInt64?
        public let estimatedMissingFrames, overBudget, timedCallbacks, recordingDroppedFrames: UInt64?
        public let peakRenderMS: Double?
        public let watchdogTriggered: Bool?
        init(state: MixerHealth, sample: EngineHealthSample?) {
            let s = sample.flatMap { $0.valid ? $0 : nil }
            self.state = state.rawValue
            rate = s?.sampleRate; configuredDelayMS = s?.configuredDelayMS
            callbacks = s?.callbacks; frames = s?.frames; invalidBuffers = s?.invalidBuffers
            timestampGaps = s?.timestampGaps; estimatedMissingFrames = s?.estimatedMissingFrames
            overBudget = s?.overBudget; timedCallbacks = s?.timedCallbacks
            recordingDroppedFrames = s?.recordingDroppedFrames; peakRenderMS = s?.peakRenderMS
            watchdogTriggered = s?.watchdogTriggered
        }
    }
    public let version: Int
    public let inventoryAvailable, processInventoryAvailable, bypassed, storageNeedsAttention: Bool
    public let inputAvailable, outputAvailable: Bool?
    public let sessions: [Session]
    public init(snapshot: BackendSnapshot) {
        version = 1
        inventoryAvailable = snapshot.inventory != nil
        processInventoryAvailable = snapshot.processes != nil
        bypassed = snapshot.mode == .bypassed
        storageNeedsAttention = snapshot.storageNeedsAttention
        inputAvailable = snapshot.preflight.inputAvailable
        outputAvailable = snapshot.preflight.outputAvailable
        let rows = snapshot.mixer.keys.compactMap { key in
            snapshot.mixer[key].map { Session(state: $0, sample: snapshot.engineHealth[key]) }
        }
        // Sort on anonymous metrics, not identifiers, so row order does not leak bundle ordering.
        sessions = Array(rows.sorted { a, b in
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            let first = (try? encoder.encode(a)) ?? Data()
            let second = (try? encoder.encode(b)) ?? Data()
            return first.lexicographicallyPrecedes(second)
        }.prefix(256))
    }
    public func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return try encoder.encode(self)
    }
}
