import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct StereoBalanceTests {
    @Test func positionAndIndependentLevels() {
        #expect(StereoBalance(position: -1) == StereoBalance(left: 1, right: 0))
        #expect(StereoBalance(position: 1) == StereoBalance(left: 0, right: 1))
        #expect(StereoBalance(position: 0) == .center)
        #expect(StereoBalance(position: .nan) == .center)
        #expect(StereoBalance(position: 2) == StereoBalance(left: 0, right: 1))
        #expect(StereoBalance(left: 0.25, right: 0.5).position == 0.5)
        #expect(StereoBalance(left: 0, right: 0).position == 0)
        #expect(!StereoBalance(left: .nan).isValid)
        #expect(!StereoBalance(right: 1.01).isValid)
        #expect(!StereoBalance(left: -0.1).isValid)
    }

    @Test func oldSettingsAndRoundTrip() throws {
        let old = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(old.stereoBalance == nil)
        let mix = AppMix(stereoBalance: StereoBalance(left: 0.3, right: 0.7))
        #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(mix)) == mix)
        var profile = Profile(name: "Balance")
        profile.appMixes["example.player"] = AppMix(stereoBalance: StereoBalance(left: 2))
        #expect(!profile.isValid)
    }

    private func render(_ dsp: OpaquePointer, _ input: [Float]) -> [Float] {
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }

    @Test func unityPreservesStereoAndIndependentAttenuation() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        let input = (0..<4800).flatMap { _ in [Float(0.4), Float(-0.2)] }
        let neutral = render(dsp, input)
        #expect(Array(neutral.suffix(1000)) == Array(input.suffix(1000)))
        #expect(ad_dsp_set_stereo_balance(dsp, 0.25, 0.75))
        let output = render(dsp, input)
        #expect(abs(output[output.count-2] - 0.1) < 0.00001)
        #expect(abs(output[output.count-1] + 0.15) < 0.00001)
        #expect(ad_dsp_set_stereo_balance(dsp, 1, 0))
        let left = render(dsp, input)
        #expect(left[left.count-2] == 0.4)
        #expect(left.last == 0)
        #expect(ad_dsp_set_stereo_balance(dsp, 0, 1))
        let right = render(dsp, input)
        #expect(right[right.count-2] == 0)
        #expect(right.last == -0.2)
    }

    @Test func smoothRampIsExactAtAllSupportedRates() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            ad_dsp_set_gain(dsp, 1)
            let ramp = Int(rate * 0.025)
            let input = [Float](repeating: 0.2, count: ramp * 2)
            _ = render(dsp, input)
            #expect(ad_dsp_set_stereo_balance(dsp, 0, 1))
            let output = render(dsp, input)
            #expect(output[0] > 0.19)
            #expect(output[2*(ramp-1)] == 0)
            #expect(stride(from: 1, to: output.count, by: 2).allSatisfy { abs(output[$0] - 0.2) < 0.00001 })
            #expect(ad_dsp_set_stereo_balance(dsp, 1, 1))
            let restored = render(dsp, input)
            #expect(restored[0] < 0.001)
            #expect(restored[restored.count-2] == 0.2)
        }
    }

    @Test func balanceFollowsSpatialAndNormalizationAndRespectsMute() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_boosted_gain(dsp, 4)
        #expect(ad_dsp_set_spatial(dsp, true, 1.8, 1, 1))
        #expect(ad_dsp_set_normalization(dsp, true, -20))
        #expect(ad_dsp_set_bass(dsp, true, 100, 9, 6))
        #expect(ad_dsp_set_stereo_balance(dsp, 1, 0))
        let input = (0..<48000).flatMap { i -> [Float] in
            let x = Float(sin(2 * Double.pi * 100 * Double(i) / 48000))
            return [x, x * 0.5]
        }
        let output = render(dsp, input)
        #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
        #expect(stride(from: 24001, to: output.count, by: 2).allSatisfy { output[$0] == 0 })
        #expect(output.suffix(12000).contains { abs($0) > 0.01 })
        ad_dsp_set_gain(dsp, 0)
        #expect(render(dsp, input).suffix(2000).allSatisfy { $0 == 0 })
    }

    @Test func invalidControlDoesNotChangeCurrentSetting() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_stereo_balance(dsp, 0, 1))
        #expect(!ad_dsp_set_stereo_balance(dsp, .nan, 1))
        #expect(!ad_dsp_set_stereo_balance(dsp, 1, .infinity))
        #expect(!ad_dsp_set_stereo_balance(dsp, -0.01, 1))
        #expect(!ad_dsp_set_stereo_balance(dsp, 1, 1.01))
        let output = render(dsp, [Float](repeating: 0.1, count: 9600))
        #expect(output[output.count-2] == 0)
        #expect(output.last == 0.1)
    }
}
