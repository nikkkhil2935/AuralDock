import AudioDSP
import Foundation
import Testing

struct AudioDSPTests {
    @Test func explicitBoostLimitsPeaksAndPreservesStereoBalance() throws {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_boosted_gain(dsp, 4)
        let input: [Float] = Array(repeating: [0.5, 0.125], count: 3_000).flatMap { $0 }
        var output = input
        ad_dsp_render(dsp, input, &output, 3_000)
        #expect(abs(output[4_000] - 1) < 0.001)
        #expect(abs(output[4_001] - 0.25) < 0.001)
    }
    @Test func gainRampsAndNeverBoosts() throws {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 4)
        let input = [Float](repeating: 0.5, count: 6_000)
        var output = input
        ad_dsp_render(dsp, input, &output, 3_000)
        #expect(output[0] < 0.01)
        #expect(output[1_000] > output[0])
        #expect(output[4_000] == 0.5)
        #expect(output.allSatisfy { (0...0.5).contains($0) })
        ad_dsp_set_gain(dsp, 0)
        ad_dsp_render(dsp, input, &output, 3_000)
        #expect(output[0] > 0.49)
        #expect(output[4_000] == 0)
    }

    @Test func eqAttenuatesItsBandAndBypassRestoresSignal() throws {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        let gains: [Double] = [0, 0, -12, 0, 0]
        #expect(ad_dsp_set_eq(dsp, gains, false))
        let input = (0..<9_600).flatMap { frame -> [Float] in
            let sample = Float(sin(2 * Double.pi * Double(frame) / 48))
            return [sample, sample]
        }
        var output = input
        ad_dsp_render(dsp, input, &output, 9_600)
        #expect(output.suffix(4_800).map(abs).max() ?? 1 < 0.27)
        #expect(ad_dsp_set_eq(dsp, gains, true))
        ad_dsp_render(dsp, input, &output, 9_600)
        #expect(Array(output.suffix(4_800)) == Array(input.suffix(4_800)))
    }

    @Test func overlappingBoostsAndNonfiniteSamplesStayBounded() throws {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_eq(dsp, [12, 12, 12, 12, 12], false))
        #expect(!ad_dsp_set_eq(dsp, [12, 12, .nan, 12, 12], false))
        let input: [Float] = Array(repeating: [4, .infinity, -4, .nan], count: 2_000).flatMap { $0 }
        var output = input
        ad_dsp_render(dsp, input, &output, 4_000)
        #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
    }
}
