import AudioDSP
import AuralDockCore
import Foundation
import Testing

struct VoiceClarityTests {
    private func tone(_ hz: Double, amplitude: Float, rate: Double = 48_000, antiPhase: Bool = false) -> [Float] {
        (0..<Int(rate)).flatMap { i -> [Float] in
            let x = amplitude * Float(sin(2 * Double.pi * hz * Double(i) / rate))
            return [x, antiPhase ? -x : x]
        }
    }
    private func rms(_ values: [Float]) -> Double {
        let tail = values.suffix(values.count / 4)
        return sqrt(tail.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(tail.count))
    }
    private func render(_ input: [Float], mode: UInt32, strength: Float) throws -> [Float] {
        let dsp = try #require(ad_dsp_create(48_000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_voice_clarity(dsp, mode, strength))
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }
    @Test func offAndZeroStrengthAreTransparent() throws {
        let input = tone(1000, amplitude: 0.25)
        let original = try render(input, mode: 0, strength: 0)
        #expect(try render(input, mode: 0, strength: 1) == original)
        #expect(try render(input, mode: 2, strength: 0) == original)
    }
    @Test func speechEnhancesMidbandAndReducesRumble() throws {
        let speech = tone(1500, amplitude: 0.2)
        let rumble = tone(60, amplitude: 0.2)
        let speechRatio = rms(try render(speech, mode: 1, strength: 1)) / rms(speech)
        let rumbleRatio = rms(try render(rumble, mode: 1, strength: 1)) / rms(rumble)
        #expect(speechRatio > 1.03)
        #expect(rumbleRatio < 0.85)
        #expect(speechRatio > rumbleRatio * 1.3)
    }
    @Test func noisyAudioAttenuatesQuietNoise() throws {
        let quiet = tone(1000, amplitude: 0.001)
        let speech = tone(1000, amplitude: 0.2)
        #expect(rms(try render(quiet, mode: 3, strength: 1)) < rms(quiet) * 0.65)
        #expect(rms(try render(speech, mode: 3, strength: 1)) > rms(speech) * 0.8)
    }
    @Test func dialoguePrefersCenter() throws {
        let center = tone(1500, amplitude: 0.2)
        let side = tone(1500, amplitude: 0.2, antiPhase: true)
        #expect(rms(try render(center, mode: 2, strength: 1)) > rms(try render(side, mode: 2, strength: 1)) * 1.2)
    }
    @Test func validationAndMute() throws {
        for rate in [32_000.0, 44_100, 48_000, 96_000, 192_000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            #expect(!ad_dsp_set_voice_clarity(dsp, 4, 0.5))
            #expect(!ad_dsp_set_voice_clarity(dsp, 1, .nan))
            #expect(!ad_dsp_set_voice_clarity(dsp, 1, -1))
            #expect(!ad_dsp_set_voice_clarity(dsp, 1, 1.1))
            #expect(ad_dsp_set_voice_clarity(dsp, 3, 1))
            ad_dsp_set_boosted_gain(dsp, 4)
            let input: [Float] = Array(repeating: [0.9, -0.9, .nan, .infinity], count: 4000).flatMap { $0 }
            var output = input
            ad_dsp_render(dsp, input, &output, input.count / 2)
            #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
            ad_dsp_set_gain(dsp, 0)
            ad_dsp_render(dsp, input, &output, input.count / 2)
            #expect(output.suffix(512).allSatisfy { $0 == 0 })
        }
    }
    @Test func olderMixDecodesAndInvalidStrengthRejected() throws {
        let legacy = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(legacy.voiceClarity == nil)
        var profile = Profile(name: "Test")
        profile.appMixes["example.player"] = AppMix(voiceClarity: VoiceClarity(mode: .speech, strength: 2))
        #expect(!profile.isValid)
    }
}
