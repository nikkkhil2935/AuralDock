import Foundation
import Testing
import AuralDockCore
@testable import AuralDockPresentation

struct MicrophoneActivityTests {
    private func process(_ id: UInt32, _ bundle: String?, _ input: Bool?, output: Bool = false) -> AudioProcess {
        AudioProcess(id: id, pid: Int32(id), bundleID: bundle, isPlaying: output, isRunningInput: input)
    }

    @Test func inputOnlyAndGroupedProcesses() {
        let report = MicrophoneActivityReport(processes: [
            process(1, "example.call", true), process(2, "example.call", true),
            process(3, "example.call", false), process(4, "example.player", false, output: true)
        ])
        #expect(report.coverage == .observed)
        #expect(report.active.count == 1)
        #expect(report.active.first?.bundleID == "example.call")
        #expect(report.active.first?.pids == [1,2])
    }

    @Test func unidentifiedAndUnavailableAreDistinct() {
        let report = MicrophoneActivityReport(processes: [
            process(1, nil, true), process(2, "", true), process(3, "unknown", nil)
        ])
        #expect(report.coverage == .partial)
        #expect(report.active.count == 2)
        #expect(report.active.allSatisfy { $0.bundleID == nil })
        #expect(Set(report.active.map(\.id)).count == 2)
        #expect(MicrophoneActivityReport(processes: nil).coverage == .unavailable)
        #expect(MicrophoneActivityReport(processes: []).coverage == .observed)
        #expect(MicrophoneActivityReport(processes: []).active.isEmpty)
    }

    @Test func warningsDoNotRepeatOnUnknownRead() {
        let now = ContinuousClock.now
        var state = MicrophoneActivityWarningState()
        let active = MicrophoneActivityReport(processes: [process(1, "call", true)])
        #expect(state.observe(active, at: now).count == 1)
        #expect(state.observe(active, at: now.advanced(by: .seconds(20))).isEmpty)
        #expect(state.observe(.init(processes: nil), at: now.advanced(by: .seconds(21))).isEmpty)
        #expect(state.observe(.init(processes: [process(1, "call", nil)]), at: now.advanced(by: .seconds(22))).isEmpty)
        #expect(state.observe(active, at: now.advanced(by: .seconds(23))).isEmpty)
        #expect(state.observe(.init(processes: [process(1, "call", false)]), at: now.advanced(by: .seconds(24))).isEmpty)
        #expect(state.observe(active, at: now.advanced(by: .seconds(25))).count == 1)
    }

    @Test func warningsAggregateAndThrottleWithoutQueueing() {
        var state = MicrophoneActivityWarningState()
        let now = ContinuousClock.now
        let one = process(1, "first", true)
        let two = process(2, "second", true)
        let three = process(3, "third", true)
        #expect(state.observe(.init(processes: [one]), at: now).count == 1)
        #expect(state.observe(.init(processes: [one,two]), at: now.advanced(by: .seconds(2))).isEmpty)
        #expect(state.observe(.init(processes: [one,two]), at: now.advanced(by: .seconds(15))).isEmpty)
        #expect(state.observe(.init(processes: [one,two,three]), at: now.advanced(by: .seconds(16))).first?.bundleID == "third")
        state.reset()
        #expect(state.observe(.init(processes: [one,two,three]), at: now.advanced(by: .seconds(17))).count == 3)
    }

    @Test func disappearedProcessesRearmWarnings() {
        let now = ContinuousClock.now
        var state = MicrophoneActivityWarningState()
        let active = MicrophoneActivityReport(processes: [process(1, "call", true)])
        #expect(state.observe(active, at: now).count == 1)
        #expect(state.observe(.init(processes: []), at: now.advanced(by: .seconds(1))).isEmpty)
        #expect(state.observe(active, at: now.advanced(by: .seconds(20))).count == 1)
    }
}
