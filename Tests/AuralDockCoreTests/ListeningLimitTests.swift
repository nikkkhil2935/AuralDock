import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct ListeningLimitTests {
    private func render(_ dsp: OpaquePointer, _ input: [Float]) -> [Float] {
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }

    @Test func settingsMigrationAndBounds() throws {
        let legacy = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(legacy.listeningLimit == nil)
        let config = AppMix(listeningLimit: ListeningLimit(enabled: true, peakDBFS: -18))
        #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(config)) == config)
        #expect(!ListeningLimit(enabled: true, peakDBFS: .nan).isValid)
        #expect(!ListeningLimit(enabled: true, peakDBFS: -31).isValid)
        #expect(!ListeningLimit(enabled: true, peakDBFS: 0).isValid)
        var profile = Profile(name: "Limit")
        profile.appMixes["app"] = AppMix(listeningLimit: ListeningLimit(enabled: true, peakDBFS: 1))
        #expect(!profile.isValid)
    }

    @Test func digitalCeilingAndCountersAcrossSupportedRates() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            var meter = ADListeningMeter()
            #expect(!ad_dsp_listening_meter(dsp, &meter))
            #expect(ad_dsp_set_listening_limit(dsp, true, -12))
            ad_dsp_set_boosted_gain(dsp, 4)
            let frames = Int(rate)
            let input = (0..<frames).flatMap { _ in [Float(0.8), Float(-0.4)] }
            let output = render(dsp, input)
            let ceiling = Float(pow(10.0, -12.0 / 20.0))
            #expect(output.allSatisfy { $0.isFinite && abs($0) <= ceiling + 0.000001 })
            #expect(abs(output[output.count-2] - ceiling) < 0.00001)
            #expect(abs(output[output.count-1] + ceiling/2) < 0.00001)
            #expect(ad_dsp_listening_meter(dsp, &meter))
            #expect(meter.frames == UInt64(frames))
            #expect(meter.activeFrames <= meter.frames)
            #expect(meter.limitedFrames > UInt64(frames * 9 / 10))
            #expect(abs(meter.blockPeak - ceiling) < 0.00001)
            let observedEnergy = output.reduce(0.0) { $0 + Double($1) * Double($1) } / 2
            #expect(abs(Double(meter.energyMicrounits) / 1_000_000 - observedEnergy) < 0.000002)
            ad_dsp_set_gain(dsp, 0)
            #expect(render(dsp, input).suffix(2000).allSatisfy { $0 == 0 })
            #expect(ad_dsp_listening_meter(dsp, &meter))
            #expect(meter.frames == UInt64(frames * 2))
            #expect(ad_dsp_set_listening_limit(dsp, false, -12))
            #expect(!ad_dsp_listening_meter(dsp, &meter))
        }
    }

    @Test func limitAppliesAfterEffectsAndRejectsInvalidChanges() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_boosted_gain(dsp, 4)
        #expect(ad_dsp_set_spatial(dsp, true, 1.8, 1, 1))
        #expect(ad_dsp_set_bass(dsp, true, 100, 9, 6))
        #expect(ad_dsp_set_normalization(dsp, true, -16))
        #expect(ad_dsp_set_listening_limit(dsp, true, -20))
        #expect(!ad_dsp_set_listening_limit(dsp, true, .nan))
        #expect(!ad_dsp_set_listening_limit(dsp, true, -31))
        #expect(!ad_dsp_set_listening_limit(dsp, true, -2))
        let input = (0..<48000).flatMap { i -> [Float] in
            let x = Float(sin(2 * Double.pi * 100 * Double(i) / 48000))
            return [x, x * 0.5]
        }
        let output = render(dsp, input)
        #expect(output.allSatisfy { $0.isFinite && abs($0) <= 0.100001 })
        #expect(output.suffix(2000).contains { abs($0) > 0.08 })
    }

    @Test func silenceDoesNotCountAsActiveOrLimited() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_listening_limit(dsp, true, -12))
        let output = render(dsp, [Float](repeating: 0, count: 96000))
        #expect(output.allSatisfy { $0 == 0 })
        var meter = ADListeningMeter()
        #expect(ad_dsp_listening_meter(dsp, &meter))
        #expect(meter.frames == 48000)
        #expect(meter.activeFrames == 0)
        #expect(meter.limitedFrames == 0)
        #expect(meter.energyMicrounits == 0)
    }

    @Test func observedHistoryUsesDeltasAndWarningsWithoutDoubleCounting() throws {
        var history = ListeningHistory()
        let id = UUID()
        func sample(_ frames: UInt64, limited: UInt64, energy: UInt64, session: UUID? = nil) -> ListeningMeterSample {
            ListeningMeterSample(sessionID: session ?? id, rate: 48000, frames: frames,
                                 activeFrames: frames, limitedFrames: limited, energyMicrounits: energy, blockPeak: 0.2)
        }
        let checkedObservation1 = !history.observe(sample(48000, limited: 0, energy: 480_000_000), for: "app")
        #expect(checkedObservation1)
        let checkedObservation2 = !history.observe(sample(72000, limited: 24000, energy: 720_000_000), for: "app")
        #expect(checkedObservation2)
        let checkedObservation3 = history.observe(sample(96000, limited: 48000, energy: 960_000_000), for: "app")
        #expect(checkedObservation3)
        let checkedObservation4 = !history.observe(sample(96000, limited: 48000, energy: 960_000_000), for: "app")
        #expect(checkedObservation4)
        let summary = try #require(history.summaries["app"])
        #expect(summary.observedSeconds == 1)
        #expect(summary.activeSeconds == 1)
        #expect(summary.limitedSeconds == 1)
        #expect(abs((summary.rmsDBFS ?? 0) + 20) < 0.00001)
        let checkedObservation5 = !history.observe(sample(12000, limited: 0, energy: 0, session: UUID()), for: "app")
        #expect(checkedObservation5)
        #expect(history.summaries["app"]?.observedSeconds == 1)
        let checkedObservation6 = !history.observe(nil, for: "app")
        #expect(checkedObservation6)
        #expect(history.summaries["app"]?.latestPeak == nil)
        history.retain([])
        #expect(history.summaries.isEmpty)
    }

    @Test func historyRejectsInvalidCountersAndResetDropsBaselines() {
        var history = ListeningHistory()
        let id = UUID()
        let invalid = ListeningMeterSample(sessionID: id, rate: 48000, frames: 5,
                                           activeFrames: 6, limitedFrames: 0, energyMicrounits: 0, blockPeak: 0)
        let checkedObservation7 = !history.observe(invalid, for: "app")
        #expect(checkedObservation7)
        #expect(history.summaries.isEmpty)
        let valid = ListeningMeterSample(sessionID: id, rate: 48000, frames: 48000,
                                         activeFrames: 48000, limitedFrames: 0, energyMicrounits: 0, blockPeak: 0.1)
        let checkedObservation8 = !history.observe(valid, for: "app")
        #expect(checkedObservation8)
        history.reset()
        #expect(history.summaries.isEmpty)
        let checkedObservation9 = !history.observe(valid, for: "app")
        #expect(checkedObservation9)
        #expect(history.summaries["app"]?.observedSeconds == 0)
    }
}
