import Testing
@testable import AuralDockCore

struct VirtualDevicePolicyTests {
    private func process(_ input: Bool?) -> AudioProcess {
        AudioProcess(id: 1, pid: 2, bundleID: "example.app", isPlaying: true, isRunningInput: input)
    }
    @Test func separateOwnedBusesAndFeedbackPolicy() {
        let mic = VirtualDevicePolicy.microphoneUID
        let cable = VirtualDevicePolicy.cableUID
        #expect(mic != cable)
        #expect(VirtualDevicePolicy.isOwned(mic))
        #expect(!VirtualDevicePolicy.isOwned("physical"))
        #expect(!VirtualDevicePolicy.allowsPlayback(destinations: [mic], explicitPrimary: mic, defaultOutput: "physical", processes: [process(false)]))
        #expect(!VirtualDevicePolicy.allowsPlayback(destinations: [cable], explicitPrimary: nil, defaultOutput: cable, processes: [process(false)]))
        #expect(!VirtualDevicePolicy.allowsPlayback(destinations: [cable], explicitPrimary: cable, defaultOutput: "physical", processes: [process(true)]))
        #expect(!VirtualDevicePolicy.allowsPlayback(destinations: [cable], explicitPrimary: cable, defaultOutput: "physical", processes: [process(nil)]))
        #expect(VirtualDevicePolicy.allowsPlayback(destinations: [cable], explicitPrimary: cable, defaultOutput: "physical", processes: [process(false)]))
        #expect(VirtualDevicePolicy.allowsPlayback(destinations: ["physical"], explicitPrimary: nil, defaultOutput: "physical", processes: [process(nil)]))
    }

    @Test func microphoneForwardingReservedBus() {
        let physical = Endpoint(id: "mic", name: "Physical mic", transport: .usb, inputChannels: 1, outputChannels: 0)
        let mic = Endpoint(id: VirtualDevicePolicy.microphoneUID, name: "Virtual mic", transport: .virtual, inputChannels: 2, outputChannels: 2)
        let cable = Endpoint(id: VirtualDevicePolicy.cableUID, name: "Virtual cable", transport: .virtual, inputChannels: 2, outputChannels: 2)
        #expect(VirtualDevicePolicy.isCompatible(mic, uid: VirtualDevicePolicy.microphoneUID))
        #expect(!VirtualDevicePolicy.isCompatible(cable, uid: VirtualDevicePolicy.microphoneUID))
        #expect(MicrophoneNoisePolicy.allows(source: physical, destination: mic, routes: Routes(output: "speaker")))
        #expect(!MicrophoneNoisePolicy.allows(source: physical, destination: cable, routes: Routes(output: "speaker")))
        #expect(!MicrophoneNoisePolicy.allows(source: physical, destination: mic, routes: Routes(output: mic.id)))
    }
}
