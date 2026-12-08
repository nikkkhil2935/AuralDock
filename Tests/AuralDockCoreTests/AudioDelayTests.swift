import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct AudioDelayTests {
    private func render(_ dsp: OpaquePointer, _ input: [Float]) -> [Float] {
        var output = input
        ad_dsp_render(dsp, input, &output, input.count / 2)
        return output
    }
    private func silence(_ dsp: OpaquePointer, _ frames: Int) -> [Float] {
        render(dsp, [Float](repeating: 0, count: frames * 2))
    }
    private func impulse(_ frames: Int) -> [Float] {
        var x = [Float](repeating: 0, count: frames * 2)
        x[0] = 0.4; x[1] = -0.2
        return x
    }
    @Test func legacyAndBounds() throws {
        let old = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(old.audioDelay == nil)
        for preset in AudioDelayPreset.allCases {
            let mix = AppMix(audioDelay: AudioDelay(milliseconds: preset.rawValue))
            #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(mix)) == mix)
        }
        #expect(!AudioDelay(milliseconds: -1).isValid)
        #expect(!AudioDelay(milliseconds: 1001).isValid)
    }
    @Test func exactImpulseOffsetAndChannels() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            ad_dsp_set_gain(dsp, 1)
            for ms: UInt32 in [1, 125, 1000] {
                #expect(ad_dsp_set_delay(dsp, ms))
                let frames = Int((rate * Double(ms) / 1000).rounded())
                _ = silence(dsp, frames + Int(rate * 0.03))
                let output = render(dsp, impulse(frames + 8))
                #expect(output.prefix(frames * 2).allSatisfy { $0 == 0 })
                #expect(output[frames * 2] == 0.4)
                #expect(output[frames * 2 + 1] == -0.2)
                #expect(output.suffix(14).allSatisfy { $0 == 0 })
            }
        }
    }
    @Test func invalidUpdateAndZeroDelay() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        _ = silence(dsp, 2000)
        #expect(render(dsp, impulse(8)) == impulse(8))
        #expect(ad_dsp_set_delay(dsp, 20))
        #expect(!ad_dsp_set_delay(dsp, 1001))
        _ = silence(dsp, 2000)
        #expect(render(dsp, impulse(968))[1920] == 0.4)
        #expect(ad_dsp_set_delay(dsp, 0))
        #expect(render(dsp, impulse(8)) == impulse(8))
    }
    @Test func irregularBlocksAndWrap() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_delay(dsp, 1000))
        _ = silence(dsp, 50000)
        let frames = 100000
        let input = (0..<frames).flatMap { i -> [Float] in
            let v = Float(i % 997) / 2000
            return [v, -v * 0.5]
        }
        var actual: [Float] = []
        for start in stride(from: 0, to: frames, by: 137) {
            actual += render(dsp, Array(input[start*2..<min(frames, start+137)*2]))
        }
        #expect(actual.prefix(96000).allSatisfy { $0 == 0 })
        #expect(Array(actual.dropFirst(96000)) == Array(input.prefix((frames-48000)*2)))
    }
    @Test func flushChangeAndMuteDiscardQueue() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_delay(dsp, 100))
        _ = silence(dsp, 7000)
        _ = render(dsp, impulse(100))
        ad_dsp_flush_delay(dsp)
        #expect(silence(dsp, 10000).allSatisfy { $0 == 0 })
        _ = render(dsp, impulse(100))
        #expect(ad_dsp_set_delay(dsp, 500))
        #expect(silence(dsp, 30000).allSatisfy { $0 == 0 })
        _ = render(dsp, impulse(100))
        ad_dsp_set_gain(dsp, 0)
        #expect(render(dsp, [Float](repeating: 0.5, count: 14000)).allSatisfy { $0 == 0 })
        ad_dsp_set_gain(dsp, 1)
        #expect(silence(dsp, 30000).allSatisfy { $0 == 0 })
        _ = render(dsp, impulse(100))
        #expect(ad_dsp_set_delay(dsp, 0))
        #expect(silence(dsp, 30000).allSatisfy { $0 == 0 })
    }
    @Test func muteToggleBetweenCallbacksStillFlushes() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_delay(dsp, 100))
        _ = silence(dsp, 7000)
        _ = render(dsp, impulse(100))
        ad_dsp_set_gain(dsp, 0)
        ad_dsp_set_gain(dsp, 1)
        #expect(silence(dsp, 10000).allSatisfy { $0 == 0 })
    }

    @Test func downstreamCeilingAppliesToQueuedAudio() throws {
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        ad_dsp_set_gain(dsp, 1)
        #expect(ad_dsp_set_delay(dsp, 100))
        _ = silence(dsp, 7000)
        _ = render(dsp, impulse(100))
        #expect(ad_dsp_set_listening_limit(dsp, true, -20))
        let output = silence(dsp, 4800)
        #expect(output.allSatisfy { $0.isFinite && abs($0) <= 0.100001 })
        #expect(abs(output[9400] - 0.1) < 0.00001)
    }
}
