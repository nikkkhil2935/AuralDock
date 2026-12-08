import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct SpatialSimulationTests {
    private func signal(rate: Double = 48000, frequency: Double = 1000, left: Float = 0.1, right: Float = 0) -> [Float] {
        (0..<Int(rate)).flatMap { i -> [Float] in
            let wave = Float(sin(2 * Double.pi * frequency * Double(i) / rate))
            return [left * wave, right * wave]
        }
    }

    private func render(_ input: [Float], config: SpatialSimulation, rate: Double = 48000) throws -> [Float] {
        let dsp = try #require(ad_dsp_create(rate))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_spatial(dsp, config.enabled, Float(config.width), Float(config.crossfeed), Float(config.ambience)))
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }

    private func rms(_ input: [Float], channel: Int) -> Double {
        let start = input.count / 2 / 2 * 2
        let samples = stride(from: start + channel, to: input.count, by: 2).map { Double(input[$0]) }
        return sqrt(samples.reduce(0) { $0 + $1 * $1 } / Double(samples.count))
    }

    @Test func neutralIsTransparentAndOldSettingsDecode() throws {
        let input = signal()
        let off = try render(input, config: .off)
        let neutral = try render(input, config: SpatialPreset.natural.configuration)
        #expect(off == neutral)
        let legacy = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(legacy.spatial == nil)
        for preset in SpatialPreset.allCases {
            let mix = AppMix(spatial: preset.configuration)
            #expect(preset.configuration.isValid)
            #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(mix)) == mix)
        }
    }

    @Test func stereoWidthAndMonoSum() throws {
        let input = signal()
        let wide = try render(input, config: SpatialSimulation(enabled: true, width: 1.8))
        let narrow = try render(input, config: SpatialSimulation(enabled: true, width: 0.5))
        #expect(rms(wide, channel: 0) > rms(narrow, channel: 0) * 1.6)
        for i in stride(from: input.count / 2, to: input.count, by: 2) {
            let sum = wide[i] + wide[i + 1]
            #expect(abs(sum - input[i] - input[i+1]) < 0.00001)
        }
        let centered = signal(left: 0.1, right: 0.1)
        let original = try render(centered, config: .off)
        let simulated = try render(centered, config: SpatialPreset.cinema.configuration)
        #expect(original == simulated)
    }

    @Test func crossfeedIsFrequencyDependent() throws {
        let config = SpatialSimulation(enabled: true, crossfeed: 1)
        let bass = try render(signal(frequency: 100), config: config)
        let treble = try render(signal(frequency: 8000), config: config)
        #expect(rms(bass, channel: 1) > 0.01)
        #expect(rms(bass, channel: 1) > rms(treble, channel: 1) * 3)
        #expect(rms(bass, channel: 1) < rms(bass, channel: 0))
    }

    @Test func ambienceHasBoundedSideOnlyTail() throws {
        let rate = 48000.0
        let dsp = try #require(ad_dsp_create(rate))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_spatial(dsp, true, 1, 0, 1))
        var input = [Float](repeating: 0, count: 48000 * 2)
        let at = 24000
        input[at*2] = 0.5
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        let delayed = at + Int((rate * 0.012).rounded())
        #expect(abs(output[delayed*2]) > 0.02)
        #expect(abs(output[delayed*2] + output[delayed*2+1]) < 0.00001)
        #expect(output.suffix(2000).allSatisfy { abs($0) < 0.00001 })
    }

    @Test func boundsAndSmoothDisableAtSupportedRates() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            #expect(!ad_dsp_set_spatial(dsp, true, .nan, 0, 0))
            #expect(!ad_dsp_set_spatial(dsp, true, 1.81, 0, 0))
            #expect(!ad_dsp_set_spatial(dsp, true, 1, -0.1, 0))
            #expect(!ad_dsp_set_spatial(dsp, true, 1, 0, .infinity))
            #expect(ad_dsp_set_spatial(dsp, true, 1.8, 1, 1))
            ad_dsp_set_boosted_gain(dsp, 4)
            let malformed: [Float] = Array(repeating: [0.99, -0.99, .nan, .infinity], count: 5000).flatMap { $0 }
            var output = malformed
            ad_dsp_render(dsp, malformed, &output, malformed.count / 2)
            #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
            ad_dsp_set_gain(dsp, 0)
            ad_dsp_render(dsp, malformed, &output, malformed.count / 2)
            #expect(output.suffix(1024).allSatisfy { $0 == 0 })
            #expect(ad_dsp_set_spatial(dsp, false, 1, 0, 0))
            ad_dsp_set_gain(dsp, 1)
            let input = signal(rate: rate)
            output = input
            ad_dsp_render(dsp, input, &output, input.count / 2)
            #expect(Array(output.suffix(2000)) == Array(input.suffix(2000)))
        }
        #expect(!SpatialSimulation(enabled: true, width: .nan).isValid)
    }
}
