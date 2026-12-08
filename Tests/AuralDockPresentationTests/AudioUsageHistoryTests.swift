import Foundation
import Testing
@testable import AuralDockPresentation

struct AudioUsageHistoryTests {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private func sample(_ ids: [String], defaultOutput: String? = "speaker",
                        managed: [String] = [], available: Bool = true) -> AudioUsageObservation {
        .init(apps: Dictionary(uniqueKeysWithValues: ids.map { ($0,$0) }),
              defaultOutput: defaultOutput.map { [$0:$0] } ?? [:],
              managedOutputs: Dictionary(uniqueKeysWithValues: managed.map { ($0,$0) }), available: available)
    }

    @Test func overlappingAppsCountOnceAndDeviceTransitionsAreConservative() {
        var history = AudioUsageHistory()
        var accumulator = AudioUsageAccumulator()
        let start = ContinuousClock.now
        let day = AudioUsageHistory.dayKey(date, calendar: utc)
        func observe(_ value: AudioUsageObservation, seconds: Int) {
            accumulator.observe(value, at: date.addingTimeInterval(Double(seconds)),
                                monotonic: start.advanced(by: .seconds(seconds)),
                                calendar: utc, history: &history)
        }
        observe(sample(["music","browser"], managed: ["speaker"]), seconds: 0)
        observe(sample(["music","browser"], managed: ["speaker"]), seconds: 1)
        observe(sample(["music"], defaultOutput: "headphones", managed: ["headphones"]), seconds: 2)
        observe(sample(["music"], defaultOutput: "headphones", managed: ["headphones"]), seconds: 3)
        #expect(history.days[day]?.observedSeconds == 3)
        #expect(history.days[day]?.apps["music"]?.seconds == 3)
        #expect(history.days[day]?.apps["browser"]?.seconds == 1)
        #expect(history.days[day]?.defaultOutputs["speaker"]?.seconds == 1)
        #expect(history.days[day]?.defaultOutputs["headphones"]?.seconds == 1)
        #expect(history.days[day]?.managedOutputs["headphones"]?.seconds == 1)
    }

    @Test func missingObservationsSleepAndClockJumpsAreNotCounted() {
        var history = AudioUsageHistory()
        var accumulator = AudioUsageAccumulator()
        let start = ContinuousClock.now
        let day = AudioUsageHistory.dayKey(date, calendar: utc)
        func observe(_ value: AudioUsageObservation, wall: Int, elapsed: Int) {
            accumulator.observe(value, at: date.addingTimeInterval(Double(wall)),
                                monotonic: start.advanced(by: .seconds(elapsed)),
                                calendar: utc, history: &history)
        }
        let playing = sample(["music"])
        observe(playing, wall: 0, elapsed: 0)
        observe(playing, wall: 1, elapsed: 1)
        observe(sample([], available: false), wall: 2, elapsed: 2)
        observe(playing, wall: 3, elapsed: 3)
        observe(playing, wall: 60, elapsed: 60)
        observe(playing, wall: 500, elapsed: 61)
        observe(playing, wall: 501, elapsed: 62)
        observe(playing, wall: 502, elapsed: 62)
        #expect(history.days[day]?.observedSeconds == 2)
    }

    @Test func midnightAndTimezoneChangesResetInterval() {
        let midnight = utc.startOfDay(for: date)
        let start = ContinuousClock.now
        var history = AudioUsageHistory()
        var accumulator = AudioUsageAccumulator()
        let playing = sample(["music"])
        accumulator.observe(playing, at: midnight.addingTimeInterval(-1), monotonic: start,
                            calendar: utc, history: &history)
        accumulator.observe(playing, at: midnight, monotonic: start.advanced(by: .seconds(1)),
                            calendar: utc, history: &history)
        #expect(history.days.isEmpty)
        accumulator.observe(playing, at: midnight.addingTimeInterval(1), monotonic: start.advanced(by: .seconds(2)),
                            calendar: utc, history: &history)
        #expect(history.days.values.first?.observedSeconds == 1)
        var other = utc
        other.timeZone = TimeZone(secondsFromGMT: 3600)!
        accumulator.observe(playing, at: midnight.addingTimeInterval(2), monotonic: start.advanced(by: .seconds(3)),
                            calendar: other, history: &history)
        #expect(history.days.values.first?.observedSeconds == 1)
    }

    @Test func retentionAndRoundTrip() throws {
        var history = AudioUsageHistory()
        for key in AudioUsageHistory.recentKeys(days: 30, at: date, calendar: utc) {
            history.add(2, day: key, apps: ["app":"App"], defaults: [:], managed: [:])
        }
        #expect(history.days.count == 30)
        history.prune(days: 7, at: date, calendar: utc)
        #expect(history.days.count == 7)
        let keys = AudioUsageHistory.recentKeys(days: 7, at: date, calendar: utc)
        #expect(history.total(for: keys, entries: \.apps)["app"]?.seconds == 14)
        #expect(history.isValid)
        #expect(try JSONDecoder().decode(AudioUsageHistory.self, from: JSONEncoder().encode(history)) == history)
    }

    @Test func cardinalityAndInvalidDeltasAreBounded() {
        var history = AudioUsageHistory()
        let day = AudioUsageHistory.dayKey(date, calendar: utc)
        let apps = Dictionary(uniqueKeysWithValues: (0..<100).map { ("app\($0)","App \($0)") })
        history.add(.infinity, day: day, apps: apps, defaults: [:], managed: [:])
        history.add(4, day: day, apps: apps, defaults: [:], managed: [:])
        #expect(history.days.isEmpty)
        history.add(1, day: day, apps: apps, defaults: apps, managed: apps)
        #expect(history.days[day]?.apps.count == 64)
        #expect(history.days[day]?.defaultOutputs.count == 32)
        #expect(history.days[day]?.managedOutputs.count == 32)
        #expect(history.isValid)
    }

    @Test @MainActor func optInPersistenceResetAndDisable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("usage-v1.json")
        let session = AudioUsageSession(file: file)
        session.configure(enabled: false, retentionDays: 30, at: date)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        session.configure(enabled: true, retentionDays: 30, at: date)
        let start = ContinuousClock.now
        session.observe(sample(["app"]), at: date, monotonic: start)
        session.observe(sample(["app"]), at: date.addingTimeInterval(1), monotonic: start.advanced(by: .seconds(1)))
        session.flush()
        #expect(FileManager.default.fileExists(atPath: file.path))
        let loaded = AudioUsageSession(file: file)
        loaded.configure(enabled: true, retentionDays: 30, at: date)
        #expect(loaded.history.days.values.first?.observedSeconds == 1)
        #expect(loaded.error == nil)
        loaded.configure(enabled: false, retentionDays: 30, at: date)
        #expect(loaded.history.days.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        loaded.configure(enabled: true, retentionDays: 30, at: date)
        #expect(loaded.history.days.isEmpty)
        loaded.reset()
        #expect(loaded.error == nil)
    }

    @Test @MainActor func corruptFilePausesInsteadOfReplacingHistory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = root.appendingPathComponent("usage-v1.json")
        try Data("invalid".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let session = AudioUsageSession(file: file)
        session.configure(enabled: true, retentionDays: 30, at: date)
        #expect(session.error != nil)
        session.flush()
        #expect(try Data(contentsOf: file) == Data("invalid".utf8))
        session.reset()
        #expect(session.error == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
