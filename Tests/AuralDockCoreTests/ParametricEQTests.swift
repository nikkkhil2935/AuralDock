import Foundation
import Testing
import AudioDSP
@testable import AuralDockCore

struct ParametricEQTests {
    @Test func oldSettingsDecodeAndModeSwitchPreservesLayers() throws {
        let data = Data(#"{"bandGains":[1,2,3,4,5],"bypassed":false}"#.utf8)
        var eq = try JSONDecoder().decode(Equalizer.self, from: data)
        let old = eq.bandGains
        eq.setParametricEnabled(true)
        #expect(eq.parametricBands?.count == 31)
        #expect(eq.isValid)
        eq.applyParametricPreset(.vocal)
        let custom = eq.parametricBands
        let correction = Equalizer(bypassed: false, correction: [EQFilter(kind: .peak, frequency: 1000, gain: -2, quality: 1)], preamp: -3)
        eq.applyCorrectionLayer(correction)
        #expect(eq.parametricBands == custom)
        #expect(eq.correction == correction.correction)
        eq.setParametricEnabled(false)
        #expect(eq.bandGains == old)
        eq.setParametricEnabled(true)
        #expect(eq.parametricBands == custom)
        #expect(try JSONDecoder().decode(Equalizer.self, from: JSONEncoder().encode(eq)) == eq)
    }

    @Test func presetsAndInvalidBands() {
        for preset in ParametricPreset.allCases {
            let eq = Equalizer(bypassed: false, parametricBands: preset.bands(), parametricEnabled: true)
            #expect(eq.isValid)
        }
        var eq = Equalizer(bypassed: false, parametricBands: ParametricPreset.flat.bands(), parametricEnabled: true)
        eq.parametricBands?.removeLast()
        #expect(!eq.isValid)
        eq.parametricBands = Array(repeating: ParametricPreset.flat.bands()[0], count: 31)
        #expect(!eq.isValid)
        eq.parametricBands = nil
        #expect(!eq.isValid)
    }

    @Test func responseMatchesSteadyStateDSP() throws {
        var eq = Equalizer(bypassed: false, preamp: 0, parametricBands: ParametricPreset.flat.bands(), parametricEnabled: true)
        eq.parametricBands?[17].filter = EQFilter(kind: .peak, frequency: 1000, gain: -9, quality: 2)
        eq.parametricBands?[0].enabled = false
        let response = try #require(eq.responseDB(at: 1000, sampleRate: 48000))
        #expect(abs(response + 9) < 0.01)
        let dsp = try #require(ad_dsp_create(48000))
        defer { ad_dsp_destroy(dsp) }
        let filters = eq.filters.map { ADEQFilter(kind: $0.kind.rawValue, frequency: $0.frequency, gain: $0.gain, quality: $0.quality) }
        #expect(filters.withUnsafeBufferPointer { ad_dsp_set_filters(dsp, $0.baseAddress, $0.count, eq.effectivePreamp, false) })
        ad_dsp_set_gain(dsp, 1)
        let signal = (0..<48000).flatMap { index -> [Float] in
            let x = Float(0.1 * sin(2 * Double.pi * 1000 * Double(index) / 48000))
            return [x,x]
        }
        var output = signal
        ad_dsp_render(dsp, signal, &output, signal.count / 2)
        func energy(_ x: [Float]) -> Double { x.suffix(24000).reduce(0) { $0 + Double($1) * Double($1) } }
        let measured = 10 * log10(energy(output) / energy(signal))
        #expect(abs(measured - response) < 0.1)
        eq.bypassed = true
        #expect(eq.responseDB(at: 1000, sampleRate: 48000) == 0)
        #expect(eq.responseDB(at: 24000, sampleRate: 48000) == nil)
    }

    @Test func maximumCapacityAndHighRateStability() throws {
        for rate in [32000.0, 44100, 48000, 96000, 192000] {
            let dsp = try #require(ad_dsp_create(rate))
            defer { ad_dsp_destroy(dsp) }
            var filters = (0..<49).map { i in
                ADEQFilter(kind: 0, frequency: 20 + Double(i)*60, gain: i.isMultiple(of: 2) ? 3 : -3, quality: 18)
            }
            #expect(filters.withUnsafeBufferPointer { ad_dsp_set_filters(dsp, $0.baseAddress, $0.count, -24, false) })
            ad_dsp_set_gain(dsp, 1)
            let input: [Float] = Array(repeating: [0.9, -0.9, .nan, .infinity], count: 10000).flatMap { $0 }
            var output = input
            ad_dsp_render(dsp, input, &output, input.count / 2)
            #expect(output.allSatisfy { $0.isFinite && (-1...1).contains($0) })
            filters.append(filters[0])
            #expect(!filters.withUnsafeBufferPointer { ad_dsp_set_filters(dsp, $0.baseAddress, $0.count, -24, false) })
        }
    }
}
