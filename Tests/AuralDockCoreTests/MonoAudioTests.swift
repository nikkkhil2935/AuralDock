import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct MonoAudioTests {
    private func render(_ dsp: OpaquePointer, _ input: [Float]) -> [Float] {
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }
    private func stereo(_ left: Float, _ right: Float, frames: Int = 4800) -> [Float] {
        (0..<frames).flatMap { _ in [left, right] }
    }

    @Test func legacyAndValidatedSettingsRoundTrip() throws {
        let legacy = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(legacy.monoAudio == nil)
        for mode in MonoAudioMode.allCases {
            let mix = AppMix(monoAudio: MonoAudio(mode: mode, rightWeight: 0.7))
            #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(mix)) == mix)
        }
        #expect(!MonoAudio(mode: .mix, rightWeight: .nan).isValid)
        #expect(!MonoAudio(mode: .mix, rightWeight: -0.1).isValid)
        #expect(!MonoAudio(mode: .mix, rightWeight: 1.1).isValid)
        var profile = Profile(name: "Mono")
        profile.appMixes["example.player"] = AppMix(monoAudio: MonoAudio(mode: .mix, rightWeight: 2))
        #expect(!profile.isValid)
    }

    @Test func fourModesAndWeightedMix() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        let input = stereo(0.4, -0.2)
        let neutral = render(dsp, input)
        #expect(Array(neutral.suffix(1000)) == Array(input.suffix(1000)))
        #expect(ad_dsp_set_mono(dsp, 1, 0.5))
        #expect(render(dsp, input).suffix(1000).allSatisfy { abs($0 - 0.1) < 0.00001 })
        #expect(ad_dsp_set_mono(dsp, 1, 0.75))
        #expect(render(dsp, input).suffix(1000).allSatisfy { abs($0 + 0.05) < 0.00001 })
        #expect(ad_dsp_set_mono(dsp, 2, 0.5))
        #expect(render(dsp, input).suffix(1000).allSatisfy { $0 == 0.4 })
        #expect(ad_dsp_set_mono(dsp, 3, 0.5))
        #expect(render(dsp, input).suffix(1000).allSatisfy { $0 == -0.2 })
        #expect(ad_dsp_set_mono(dsp, 0, 0.5))
        #expect(Array(render(dsp, input).suffix(1000)) == Array(input.suffix(1000)))
    }

    @Test func equalMixDoesNotBoostCorrelatedAudioAndCancelsOppositePhase() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_mono(dsp, 1, 0.5))
        #expect(render(dsp, stereo(0.9, 0.9)).suffix(1000).allSatisfy { abs($0 - 0.9) < 0.00001 })
        #expect(render(dsp, stereo(0.8, -0.8)).suffix(1000).allSatisfy { $0 == 0 })
        #expect(ad_dsp_set_mono(dsp, 2, 0.5))
        #expect(render(dsp, stereo(0.8, -0.8)).suffix(1000).allSatisfy { $0 == 0.8 })
    }

    @Test func rampIsContinuousAndExactAtSupportedRates() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            ad_dsp_set_gain(dsp, 1)
            let frames = Int(rate * 0.025)
            let input = stereo(0.4, 0, frames: frames)
            _ = render(dsp, input)
            #expect(ad_dsp_set_mono(dsp, 2, 0.5))
            let output = render(dsp, input)
            #expect(output[1] > 0 && output[1] < 0.001)
            #expect(output.last == 0.4)
            #expect(stride(from: 1, to: output.count-2, by: 2).allSatisfy { output[$0] <= output[$0+2] })
            #expect(ad_dsp_set_mono(dsp, 0, 0.5))
            let restored = render(dsp, input)
            #expect(restored[1] > 0.39)
            #expect(restored.last == 0)
        }
    }

    @Test func combinedEffectsBalanceAndMute() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_boosted_gain(dsp, 4)
        #expect(ad_dsp_set_spatial(dsp, true, 1.8, 1, 1))
        #expect(ad_dsp_set_bass(dsp, true, 100, 9, 6))
        #expect(ad_dsp_set_normalization(dsp, true, -20))
        #expect(ad_dsp_set_mono(dsp, 1, 0.5))
        let input = (0..<48000).flatMap { i -> [Float] in
            let x = Float(sin(2 * Double.pi * 100 * Double(i) / 48000))
            return [x, x * 0.5]
        }
        let output = render(dsp, input)
        #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
        #expect(stride(from: 24000, to: output.count, by: 2).allSatisfy { output[$0] == output[$0+1] })
        #expect(ad_dsp_set_stereo_balance(dsp, 0, 1))
        let balanced = render(dsp, input)
        #expect(stride(from: 24000, to: balanced.count, by: 2).allSatisfy { balanced[$0] == 0 })
        #expect(balanced.suffix(2000).contains { abs($0) > 0.01 })
        ad_dsp_set_gain(dsp, 0)
        #expect(render(dsp, input).suffix(2000).allSatisfy { $0 == 0 })
    }

    @Test func invalidControlsRetainPreviousMode() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_mono(dsp, 2, 0.5))
        #expect(!ad_dsp_set_mono(dsp, 4, 0.5))
        #expect(!ad_dsp_set_mono(dsp, 1, .nan))
        #expect(!ad_dsp_set_mono(dsp, 1, .infinity))
        #expect(!ad_dsp_set_mono(dsp, 1, -0.1))
        #expect(!ad_dsp_set_mono(dsp, 1, 1.1))
        #expect(render(dsp, stereo(0.2, -0.3)).suffix(1000).allSatisfy { $0 == 0.2 })
    }
}
