import Foundation
import Testing
@testable import AuralDockCore

struct MeetingDetectionTests {
    private let config = MeetingDetectionConfiguration(enabled: true)
    private func process(_ bundle: String = "us.zoom.xos", input: Bool?, output: Bool, id: UInt32 = 1) -> AudioProcess {
        AudioProcess(id: id, pid: Int32(id), bundleID: bundle, isPlaying: output, isRunningInput: input)
    }
    @Test func disabledAndPlaybackOnlyNeverActivate() {
        var detector = MeetingDetector()
        let now = ContinuousClock.now
        let both = [process(input: true, output: true)]
        let checkedObservation1 = detector.evaluate(both, configuration: .init(), at: now) == .off
        #expect(checkedObservation1)
        let checkedObservation2 = detector.evaluate([process(input: false, output: true)], configuration: config, at: now) == .waiting
        #expect(checkedObservation2)
        let checkedObservation3 = detector.evaluate([process(input: true, output: false)], configuration: config, at: now) == .waiting
        #expect(checkedObservation3)
        let checkedObservation4 = detector.evaluate([process(input: nil, output: true)], configuration: config, at: now).phase == .unavailable
        #expect(checkedObservation4)
        let checkedObservation5 = detector.evaluate([process("com.google.Chrome", input: true, output: true)], configuration: config, at: now) == .waiting
        #expect(checkedObservation5)
    }

    @Test func activationDebounceAndQuietCallGrace() {
        var detector = MeetingDetector()
        let now = ContinuousClock.now
        let both = [process(input: true, output: true)]
        let checkedObservation6 = detector.evaluate(both, configuration: config, at: now).phase == .candidate
        #expect(checkedObservation6)
        let checkedObservation7 = detector.evaluate(both, configuration: config, at: now.advanced(by: .milliseconds(1999))).phase == .candidate
        #expect(checkedObservation7)
        let active = detector.evaluate(both, configuration: config, at: now.advanced(by: .seconds(2)))
        #expect(active.phase == .active)
        #expect(active.appliesMix)
        #expect(active.bundleIDs == ["us.zoom.xos"])
        let quiet = detector.evaluate([process(input: true, output: false)], configuration: config, at: now.advanced(by: .seconds(3)))
        #expect(quiet.phase == .active)
        let checkedObservation8 = detector.evaluate([], configuration: config, at: now.advanced(by: .seconds(10))).phase == .ending
        #expect(checkedObservation8)
        let checkedObservation9 = detector.evaluate([], configuration: config, at: now.advanced(by: .seconds(11))) == .waiting
        #expect(checkedObservation9)
    }

    @Test func unknownDoesNotInventEvidenceAndAgesOut() {
        var detector = MeetingDetector()
        let now = ContinuousClock.now
        let both = [process(input: true, output: true)]
        let checkedObservation10 = detector.evaluate(nil, configuration: config, at: now).phase == .unavailable
        #expect(checkedObservation10)
        _ = detector.evaluate(both, configuration: config, at: now)
        let checkedObservation11 = detector.evaluate(both, configuration: config, at: now.advanced(by: .seconds(2))).appliesMix
        #expect(checkedObservation11)
        let unknown = detector.evaluate(nil, configuration: config, at: now.advanced(by: .seconds(3)))
        #expect(unknown.phase == .unavailable)
        #expect(unknown.appliesMix)
        let expired = detector.evaluate(nil, configuration: config, at: now.advanced(by: .seconds(10)))
        #expect(expired.phase == .unavailable)
        #expect(!expired.appliesMix)
    }

    @Test func candidateInterruptedByGapOrMissingSignal() {
        var detector = MeetingDetector()
        let now = ContinuousClock.now
        let both = [process(input: true, output: true)]
        _ = detector.evaluate(both, configuration: config, at: now)
        let checkedObservation12 = detector.evaluate(both, configuration: config, at: now.advanced(by: .seconds(4))).phase == .candidate
        #expect(checkedObservation12)
        let checkedObservation13 = detector.evaluate([], configuration: config, at: now.advanced(by: .seconds(5))) == .waiting
        #expect(checkedObservation13)
        let checkedObservation14 = detector.evaluate(both, configuration: config, at: now.advanced(by: .seconds(6))).phase == .candidate
        #expect(checkedObservation14)
        let checkedObservation15 = detector.evaluate(both, configuration: config, at: now.advanced(by: .seconds(8))).phase == .active
        #expect(checkedObservation15)
        detector.reset()
        let checkedObservation16 = detector.evaluate(both, configuration: config, at: now.advanced(by: .seconds(9))).phase == .candidate
        #expect(checkedObservation16)
    }

    @Test func sameBundleProcessesAndIndependentCalls() {
        var detector = MeetingDetector()
        let now = ContinuousClock.now
        let split = [process(input: true, output: false), process(input: false, output: true, id: 2)]
        let teams = process("com.microsoft.teams2", input: true, output: true, id: 3)
        _ = detector.evaluate(split, configuration: config, at: now)
        let checkedObservation17 = detector.evaluate(split + [teams], configuration: config, at: now.advanced(by: .seconds(2))).bundleIDs == ["us.zoom.xos"]
        #expect(checkedObservation17)
        let checkedObservation18 = detector.evaluate(split + [teams], configuration: config, at: now.advanced(by: .seconds(4))).bundleIDs == ["us.zoom.xos", "com.microsoft.teams2"]
        #expect(checkedObservation18)
        let checkedObservation19 = detector.evaluate([teams], configuration: config, at: now.advanced(by: .seconds(12))).bundleIDs == ["com.microsoft.teams2"]
        #expect(checkedObservation19)
    }

    @Test func customAndIgnoredAppsAndNoCrossBundleEvidence() {
        let now = ContinuousClock.now
        var detector = MeetingDetector()
        let custom = MeetingDetectionConfiguration(enabled: true, extraBundleIDs: ["example.meeting"], ignoredBundleIDs: ["us.zoom.xos"])
        let split = [process("example.meeting", input: true, output: false),
                     process("com.microsoft.teams2", input: false, output: true, id: 2),
                     process(input: true, output: true, id: 3)]
        let checkedObservation20 = detector.evaluate(split, configuration: custom, at: now) == .waiting
        #expect(checkedObservation20)
        let both = [process("example.meeting", input: true, output: true)]
        _ = detector.evaluate(both, configuration: custom, at: now)
        let checkedObservation21 = detector.evaluate(both, configuration: custom, at: now.advanced(by: .seconds(2))).bundleIDs == ["example.meeting"]
        #expect(checkedObservation21)
    }
}
