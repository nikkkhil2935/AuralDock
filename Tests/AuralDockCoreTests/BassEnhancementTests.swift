import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct BassEnhancementTests {
    private func signal(_ frequency: Double, amplitude: Float = 0.1, rate: Double = 48000, right: Float = 1) -> [Float] {
        (0..<Int(rate)).flatMap { i -> [Float] in
            let x = amplitude * Float(sin(2 * Double.pi * frequency * Double(i) / rate))
            return [x, x * right]
        }
    }
    private func rms(_ values: [Float]) -> Double {
        let tail = values.suffix(values.count / 4)
        return sqrt(tail.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(tail.count))
    }
    private func render(_ input: [Float], _ config: BassEnhancement, rate: Double = 48000) throws -> [Float] {
        let dsp = try #require(ad_dsp_create(rate))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_bass(dsp, config.enabled, Float(config.frequency), Float(config.bassDB), Float(config.subDB)))
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }

    @Test func legacySettingsAndPresetRoundTrip() throws {
        let mix = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(mix.bassEnhancement == nil)
        for preset in BassPreset.allCases {
            let next = AppMix(bassEnhancement: preset.configuration)
            #expect(preset.configuration.isValid)
            #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(next)) == next)
        }
        #expect(!BassEnhancement(enabled: true, frequency: .nan).isValid)
        #expect(!BassEnhancement(enabled: true, bassDB: 10).isValid)
        #expect(!BassEnhancement(enabled: true, subDB: -1).isValid)
    }

    @Test func bypassAndZeroBoostAreTransparent() throws {
        let input = signal(83)
        let off = try render(input, .off)
        #expect(try render(input, BassEnhancement(enabled: true, bassDB: 0, subDB: 0)) == off)
        #expect(try render(input, BassEnhancement(enabled: false, bassDB: 9, subDB: 6)) == off)
    }

    @Test func bassIsFrequencySelectiveAndSubBassIsIndependent() throws {
        let config = BassEnhancement(enabled: true, frequency: 100, bassDB: 9)
        let low = signal(30)
        let high = signal(4000)
        #expect(rms(try render(low, config)) > rms(low) * 1.8)
        #expect(abs(rms(try render(high, config)) / rms(high) - 1) < 0.02)
        let sub = BassEnhancement(enabled: true, bassDB: 0, subDB: 6)
        let deep = signal(20)
        let upper = signal(200)
        #expect(rms(try render(deep, sub)) > rms(deep) * 1.3)
        #expect(abs(rms(try render(upper, sub)) / rms(upper) - 1) < 0.08)
    }

    @Test func cutoffChangesTheEnhancementAndDoesNotCrossChannels() throws {
        let input = signal(80, right: 0)
        let low = try render(input, BassEnhancement(enabled: true, frequency: 60, bassDB: 6))
        let high = try render(input, BassEnhancement(enabled: true, frequency: 180, bassDB: 6))
        #expect(rms(high) > rms(low) * 1.2)
        #expect(stride(from: 1, to: high.count, by: 2).allSatisfy { high[$0] == 0 })
    }

    @Test func peakProtectionMuteAndDisableAcrossSampleRates() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            #expect(!ad_dsp_set_bass(dsp, true, .nan, 6, 3))
            #expect(!ad_dsp_set_bass(dsp, true, 59, 6, 3))
            #expect(!ad_dsp_set_bass(dsp, true, 100, 9.1, 3))
            #expect(!ad_dsp_set_bass(dsp, true, 100, 6, .infinity))
            #expect(ad_dsp_set_bass(dsp, true, 180, 9, 6))
            ad_dsp_set_boosted_gain(dsp, 4)
            var input = signal(40, amplitude: 0.99, rate: rate, right: -0.5)
            input[100] = .nan
            input[101] = .infinity
            var output = input
            ad_dsp_render(dsp, input, &output, input.count / 2)
            #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
            ad_dsp_set_gain(dsp, 0)
            ad_dsp_render(dsp, input, &output, input.count / 2)
            #expect(output.suffix(1024).allSatisfy { $0 == 0 })
            #expect(ad_dsp_set_bass(dsp, false, 100, 0, 0))
            ad_dsp_set_gain(dsp, 1)
            input = signal(100, rate: rate)
            output = input
            ad_dsp_render(dsp, input, &output, input.count / 2)
            // Earlier limiter attenuation decays asymptotically.
            #expect(zip(output.suffix(1024), input.suffix(1024)).allSatisfy { abs($0.0 - $0.1) < 0.00001 })
        }
    }

    @Test func enhancementLimitsNearFullScaleWithoutChangingUserGain() throws {
        let input = signal(25, amplitude: 0.95)
        let output = try render(input, BassEnhancement(enabled: true, frequency: 180, bassDB: 9, subDB: 6))
        #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
        #expect(rms(output) > rms(input) * 0.9)
        #expect(rms(output) < rms(input) * 1.5)
    }
}
