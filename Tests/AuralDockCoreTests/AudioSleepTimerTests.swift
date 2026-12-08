import Foundation
import Testing
@testable import AuralDockCore

struct AudioSleepTimerTests {
    @Test func validatesDurationFadeAndIdentity() throws {
        var book = AudioSleepTimerBook()
        let now = ContinuousClock.now
        for config in [
            AudioSleepTimerConfiguration(durationSeconds: 0),
            AudioSleepTimerConfiguration(durationSeconds: 59),
            AudioSleepTimerConfiguration(durationSeconds: 43201),
            AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: -1),
            AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: 61),
            AudioSleepTimerConfiguration(durationSeconds: 600, fadeSeconds: 301)
        ] {
            #expect(!config.isValid)
            #expect(throws: BackendError.self) { try book.start(for: "app", configuration: config, at: now) }
        }
        let valid = AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: 60)
        #expect(valid.isValid)
        #expect(throws: BackendError.self) { try book.start(for: "", configuration: valid, at: now) }
        try book.start(for: "app", configuration: valid, at: now)
        #expect(throws: BackendError.self) { try book.start(for: "app", configuration: valid, at: now) }
    }

    @Test func monotonicDeadlineFadeAndHold() throws {
        var book = AudioSleepTimerBook()
        let now = ContinuousClock.now
        try book.start(for: "app", configuration: AudioSleepTimerConfiguration(durationSeconds: 120, fadeSeconds: 30), at: now)
        #expect(book.multiplier(for: "app", at: now) == 1)
        #expect(book.statuses(at: now.advanced(by: .seconds(90)))["app"]?.phase == .countingDown)
        #expect(book.multiplier(for: "app", at: now.advanced(by: .seconds(105))) == 0.5)
        let fractional = now.advanced(by: .milliseconds(119500))
        #expect(abs(book.multiplier(for: "app", at: fractional) - 1.0/60) < 0.000001)
        #expect(book.statuses(at: fractional)["app"]?.phase == .fading)
        #expect(book.multiplier(for: "app", at: now.advanced(by: .seconds(120))) == 0)
        #expect(book.statuses(at: now.advanced(by: .seconds(3600)))["app"]?.phase == .held)
        #expect(book.multiplier(for: "app", at: now.advanced(by: .seconds(3600))) == 0)
        book.cancel(for: "app")
        #expect(book.multiplier(for: "app", at: now.advanced(by: .seconds(3600))) == 1)
    }

    @Test func independentTimersAndInstantMute() throws {
        var book = AudioSleepTimerBook()
        let now = ContinuousClock.now
        try book.start(for: "first", configuration: AudioSleepTimerConfiguration(durationSeconds: 60, fadeSeconds: 0), at: now)
        try book.start(for: "second", configuration: AudioSleepTimerConfiguration(durationSeconds: 120, fadeSeconds: 60), at: now)
        #expect(book.multiplier(for: "first", at: now.advanced(by: .milliseconds(59999))) == 1)
        #expect(book.multiplier(for: "first", at: now.advanced(by: .seconds(60))) == 0)
        #expect(book.multiplier(for: "second", at: now.advanced(by: .seconds(90))) == 0.5)
        #expect(book.multiplier(for: "unknown", at: now) == 1)
        book.cancel(for: "first")
        #expect(book.statuses(at: now).count == 1)
        book.reset()
        #expect(book.statuses(at: now).isEmpty)
    }

    @Test func maximumConcurrentEntries() throws {
        var book = AudioSleepTimerBook()
        let now = ContinuousClock.now
        let config = AudioSleepTimerConfiguration(durationSeconds: 60)
        for index in 0..<64 {
            try book.start(for: "app\(index)", configuration: config, at: now)
        }
        #expect(throws: BackendError.self) { try book.start(for: "overflow", configuration: config, at: now) }
        book.cancel(for: "app0")
        try book.start(for: "overflow", configuration: config, at: now)
        #expect(book.statuses(at: now).count == 64)
    }
}
