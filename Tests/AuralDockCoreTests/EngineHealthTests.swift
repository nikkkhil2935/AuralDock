import Foundation
import Testing
@testable import AuralDockCore

struct EngineHealthTests {
    private func sample(rate: Double = 48000, delay: Int = 100, over: UInt64 = 2, timed: UInt64 = 10) -> EngineHealthSample {
        EngineHealthSample(sessionID: UUID(), sampleRate: rate, configuredDelayMS: delay,
            frames: 5120, callbacks: 11, invalidBuffers: 1, timestampGaps: 2,
            estimatedMissingFrames: 512, overBudget: over, timedCallbacks: timed,
            peakRenderMicros: 1250, recordingDroppedFrames: 64, watchdogTriggered: true)
    }

    @Test func metricsAndUnavailableRatios() {
        let observed = sample()
        #expect(observed.valid)
        #expect(observed.peakRenderMS == 1.25)
        #expect(observed.overBudgetFraction == 0.2)
        #expect(sample(over: 0, timed: 0).peakRenderMS == nil)
        #expect(sample(over: 0, timed: 0).overBudgetFraction == nil)
        #expect(sample(over: 11).overBudgetFraction == nil)
        #expect(!sample(rate: .nan).valid)
        #expect(!sample(rate: 8000).valid)
        #expect(!sample(delay: -1).valid)
        #expect(!sample(delay: 1001).valid)
    }

    @Test func reportSessionDoesNotExposeSessionIdentity() throws {
        let observed = sample()
        let session = EngineHealthReport.Session(state: .failed, sample: observed)
        let data = try JSONEncoder().encode(session)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains(observed.sessionID.uuidString))
        #expect(!text.contains("sessionID"))
        #expect(session.state == "failed")
        #expect(session.watchdogTriggered == true)
        #expect(session.estimatedMissingFrames == 512)
        #expect(session.peakRenderMS == 1.25)
        let decoded = try JSONDecoder().decode(EngineHealthReport.Session.self, from: data)
        #expect(decoded.callbacks == 11)
        #expect(decoded.recordingDroppedFrames == 64)
    }

    @Test func unavailableOrInvalidSamplesDoNotFabricateZeroes() {
        for invalid in [nil, sample(rate: .infinity)] {
            let row = EngineHealthReport.Session(state: .waitingForAudio, sample: invalid)
            #expect(row.state == "waitingForAudio")
            #expect(row.frames == nil)
            #expect(row.peakRenderMS == nil)
            #expect(row.watchdogTriggered == nil)
        }
    }
}
