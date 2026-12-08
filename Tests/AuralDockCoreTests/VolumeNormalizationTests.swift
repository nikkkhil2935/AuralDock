import AudioDSP
import AuralDockCore
import Foundation
import Testing

struct VolumeNormalizationTests {
    private func render(_ amplitude: Float, enabled: Bool, target: Float = -20) throws -> Double {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_normalization(dsp, enabled, target))
        let input = (0..<240_000).flatMap { i -> [Float] in
            let x = amplitude * Float(sin(2 * Double.pi * 1000 * Double(i) / 48_000))
            return [x, x * 0.5]
        }
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
        let tail = output.suffix(96_000)
        return sqrt(tail.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(tail.count))
    }
    @Test func loudAndQuietConvergeWithBoundedBoost() throws {
        let loud = try render(0.7, enabled: true)
        let quiet = try render(0.08, enabled: true)
        let originalQuiet = try render(0.08, enabled: false)
        #expect(loud < 0.15)
        #expect(quiet > originalQuiet * 1.4)
        #expect(quiet < originalQuiet * 2.01)
        #expect(loud / quiet < 1.7)
    }
    @Test func silenceAndVeryQuietNoiseNotBoosted() throws {
        #expect(try render(0, enabled: true) == 0)
        let baseline = try render(0.001, enabled: false)
        #expect(abs(try render(0.001, enabled: true) - baseline) < 0.00001)
    }
    @Test func invalidTargetAndMute() throws {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        #expect(!ad_dsp_set_normalization(dsp, true, .nan))
        #expect(!ad_dsp_set_normalization(dsp, true, -31))
        #expect(!ad_dsp_set_normalization(dsp, true, -11))
        #expect(ad_dsp_set_normalization(dsp, true, -20))
        ad_dsp_set_gain(dsp, 0)
        let input = [Float](repeating: 0.3, count: 9600)
        var output = input
        ad_dsp_render(dsp, input, &output, 4800)
        #expect(output.allSatisfy { $0 == 0 })
        #expect(!VolumeNormalization(enabled: true, targetDBFS: .nan).isValid)
    }
}
