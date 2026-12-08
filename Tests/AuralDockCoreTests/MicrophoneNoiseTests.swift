import AudioDSP
import AuralDockCore
import Foundation
import Testing

struct MicrophoneNoiseTests {
    private func tone(_ amplitude: Float, _ frequency: Double, rate: Double = 48000) -> [Float] {
        (0..<Int(rate * 2)).map { amplitude * Float(sin(2 * Double.pi * frequency * Double($0) / rate)) }
    }
    private func rms(_ x: [Float]) -> Double {
        let tail = x.suffix(x.count / 4)
        return sqrt(tail.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(tail.count))
    }
    private func processed(_ input: [Float], strength: Float, rate: Double = 48000) throws -> [Float] {
        let dsp = try #require(ad_mic_create(rate))
        defer { ad_mic_destroy(dsp) }
        #expect(ad_mic_set_strength(dsp, strength))
        var output = input
        ad_mic_render(dsp, input, &output, input.count)
        return output
    }
    @Test func attenuatesQuietNoiseAndPreservesLouderSpeechBand() throws {
        let noise = tone(0.002, 1000)
        let voice = tone(0.2, 1000)
        #expect(rms(try processed(noise, strength: 1)) < rms(noise) * 0.5)
        #expect(rms(try processed(voice, strength: 1)) > rms(voice) * 0.8)
        let rumble = tone(0.2, 30)
        #expect(rms(try processed(rumble, strength: 1)) < rms(rumble) * 0.5)
    }
    @Test func zeroStrengthAndSanitizedSamples() throws {
        let voice = tone(0.2, 1000)
        #expect(try processed(voice, strength: 0) == voice)
        #expect(try processed([.nan,.infinity,-4,4], strength: 1).allSatisfy { $0.isFinite && (-1...1).contains($0) })
        #expect(ad_mic_create(.nan) == nil)
        let dsp = try #require(ad_mic_create(48000))
        defer { ad_mic_destroy(dsp) }
        #expect(!ad_mic_set_strength(dsp, .nan))
        #expect(!ad_mic_set_strength(dsp, 1.1))
    }
    @Test func routingRequiresSeparateVirtualLoopback() {
        let mic = Endpoint(id: "mic", name: "Mic", transport: .usb, inputChannels: 1, outputChannels: 0)
        let loop = Endpoint(id: "loop", name: "Loopback", transport: .virtual, inputChannels: 2, outputChannels: 2)
        let speaker = Endpoint(id: "speaker", name: "Speaker", transport: .builtIn, inputChannels: 0, outputChannels: 2)
        #expect(MicrophoneNoisePolicy.allows(source: mic, destination: loop, routes: Routes(output: "speaker")))
        #expect(!MicrophoneNoisePolicy.allows(source: mic, destination: loop, routes: Routes(output: "loop")))
        #expect(!MicrophoneNoisePolicy.allows(source: mic, destination: speaker, routes: Routes()))
        #expect(!MicrophoneNoisePolicy.allows(source: loop, destination: loop, routes: Routes()))
    }
}
