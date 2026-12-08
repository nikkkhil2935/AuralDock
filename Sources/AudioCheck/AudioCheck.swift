import Foundation

#if os(macOS)
import AuralDockCore
import AuralDockMac

@main
struct AudioCheck {
    @MainActor
    static func main() async throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let command = arguments.first ?? "inventory"
        let mix = command == "mix"
        let runtime = try MacAudioRuntime(store: LocalStore(), allowExperimentalMixer: mix)
        let backend = runtime.backend
        switch command {
        case "inventory":
            let state = runtime.refresh()
            guard let inventory = state.inventory else { throw BackendError.verificationFailed }
            print("Default input:  \(inventory.routes.input ?? "unavailable")")
            print("Default output: \(inventory.routes.output ?? "unavailable")")
            for device in inventory.devices {
                print("\(device.id)  \(device.name)  \(device.transport.rawValue)  " +
                      "in=\(device.inputChannels) out=\(device.outputChannels) alive=\(device.isAlive)")
            }
            for app in state.processes?.filter(\.isPlaying) ?? [] {
                print("Playing: \(app.bundleID ?? "unknown") (PID \(app.pid))")
            }
        case "tone", "mic":
            guard arguments.count == 2 else { throw BackendError.invalidSettings }
            if command == "tone" {
                try await backend.playTestTone(on: arguments[1])
                print("Rendered test tone on the selected output.")
            } else {
                let peak = try await backend.runMicrophoneTest(on: arguments[1])
                print("Microphone test peak: \(peak)")
            }
        case "mix":
            guard arguments.count == 4, let gain = Double(arguments[3]), (0...1).contains(gain) else {
                throw BackendError.invalidSettings
            }
            var settings = backend.store.settings
            let bundle = arguments[1]
            settings.profiles[0].appMixes[bundle] = AppMix(gain: gain, outputUID: arguments[2])
            try backend.updateSettings(settings)
            try backend.enableMixing(for: bundle)
            runtime.start()
            let mixResult: Result<Void, Error>
            do {
                for _ in 0..<10 {
                    try await Task.sleep(for: .seconds(1))
                    let health = runtime.refresh().mixer[bundle] ?? .waitingForAudio
                    print("Mixer: \(health.rawValue)")
                    guard health != .failed else { throw BackendError.verificationFailed }
                }
                mixResult = .success(())
            } catch { mixResult = .failure(error) }
            try runtime.shutdown()
            try mixResult.get()
        default:
            print("Usage: auraldock-audio-check [inventory | tone OUTPUT_UID | mic INPUT_UID | mix BUNDLE_ID OUTPUT_UID GAIN]")
        }
    }
}
#else
@main
struct AudioCheck {
    static func main() { print("AuralDock hardware checks require macOS.") }
}
#endif
