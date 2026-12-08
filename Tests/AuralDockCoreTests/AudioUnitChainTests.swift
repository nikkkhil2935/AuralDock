import Foundation
import Testing
@testable import AuralDockCore

struct AudioUnitChainTests {
    private let effect = AudioUnitIdentity(type: 0x61756678, subtype: 0x64656c79, manufacturer: 0x6170706c)

    @Test func legacyAndOrderedChainRoundTrip() throws {
        let legacy = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(legacy.audioUnitChain == nil)
        let first = AudioUnitStage(component: effect, parameters: [.init(address: 4, value: 0.2)])
        let second = AudioUnitStage(component: effect, bypassed: true)
        let chain = AudioUnitChain(stages: [first,second])
        #expect(chain.isValid)
        let mix = AppMix(audioUnitChain: chain)
        #expect(try JSONDecoder().decode(AppMix.self, from: JSONEncoder().encode(mix)) == mix)
        #expect(chain != AudioUnitChain(stages: [second,first]))
    }

    @Test func invalidComponentAndStageBounds() {
        let valid = AudioUnitStage(component: effect)
        #expect(!AudioUnitIdentity(type: 0x61756d75, subtype: 1, manufacturer: 1).isValid)
        #expect(!AudioUnitIdentity(type: effect.type, subtype: 0, manufacturer: 1).isValid)
        #expect(!AudioUnitChain(stages: [valid,valid]).isValid)
        #expect(!AudioUnitChain(stages: (0..<5).map { _ in AudioUnitStage(component: effect) }).isValid)
        #expect(!AudioUnitStage(component: effect, parameters: [.init(address: 1, value: .nan)]).isValid)
        #expect(!AudioUnitStage(component: effect, parameters: [.init(address: 1, value: 1), .init(address: 1, value: 2)]).isValid)
        #expect(!AudioUnitStage(component: effect, parameters: (0..<65).map { .init(address: UInt64($0), value: 1) }).isValid)
        #expect(AudioUnitChain(stages: []).isValid)
    }

    @Test func parameterMetadataBounds() {
        let info = AUProbeParameterDescriptor(address: 1, name: "Mix", minimum: 0, maximum: 1, value: 0.5)
        #expect(info.isValid)
        #expect(info.permits(0))
        #expect(info.permits(1))
        #expect(!info.permits(1.01))
        #expect(!info.permits(.infinity))
        #expect(!AUProbeParameterDescriptor(address: 1, name: "Mix", minimum: 1, maximum: 0, value: 0).isValid)
        #expect(!AUProbeParameterDescriptor(address: 1, name: "Mix", minimum: 0, maximum: 1, value: 2).isValid)
        #expect(!AUProbeParameterDescriptor(address: 1, name: "", minimum: 0, maximum: 1, value: 0).isValid)
    }

    @Test func probeMatchesOnlyExactChainAndNonBypassedStages() throws {
        let first = AudioUnitStage(component: effect)
        let bypassed = AudioUnitStage(component: effect, bypassed: true)
        let chain = AudioUnitChain(stages: [first,bypassed])
        let stage = AudioUnitProbeStage(id: first.id, latencySeconds: 0.01,
            parameters: [.init(address: 1, name: "Mix", minimum: 0, maximum: 1, value: 0.5)])
        let result = AudioUnitProbeResult(chain: chain, stages: [stage], sampleRate: 48000,
            renderedFrames: 48000, peak: 0.2, rms: 0.1)
        #expect(result.matches(chain))
        #expect(!result.matches(AudioUnitChain(stages: [bypassed,first])))
        #expect(!result.matches(AudioUnitChain(stages: [first])))
        let roundTrip = try JSONDecoder().decode(AudioUnitProbeResult.self, from: JSONEncoder().encode(result))
        #expect(roundTrip.matches(chain))
        let wrongStage = AudioUnitProbeStage(id: bypassed.id, latencySeconds: 0, parameters: [])
        #expect(!AudioUnitProbeResult(chain: chain, stages: [wrongStage], sampleRate: 48000,
            renderedFrames: 48000, peak: 0.2, rms: 0.1).matches(chain))
    }

    @Test func rejectsBadProbeOutput() {
        let first = AudioUnitStage(component: effect)
        let chain = AudioUnitChain(stages: [first])
        let stage = AudioUnitProbeStage(id: first.id, latencySeconds: 0, parameters: [])
        func result(rate: Double = 48000, frames: Int = 48000, peak: Double = 0.2, rms: Double = 0.1,
                    stages: [AudioUnitProbeStage]? = nil) -> AudioUnitProbeResult {
            AudioUnitProbeResult(chain: chain, stages: stages ?? [stage], sampleRate: rate,
                renderedFrames: frames, peak: peak, rms: rms)
        }
        #expect(!result(rate: 44100).matches(chain))
        #expect(!result(frames: 47999).matches(chain))
        #expect(!result(peak: .nan).matches(chain))
        #expect(!result(rms: 0.3).matches(chain))
        #expect(!result(peak: 65).matches(chain))
        #expect(!result(stages: [.init(id: first.id, latencySeconds: .infinity, parameters: [])]).matches(chain))
        #expect(!result(stages: []).matches(chain))
    }
}
