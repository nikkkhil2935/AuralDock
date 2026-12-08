#if os(macOS)
import Foundation
@preconcurrency import AVFoundation
import AudioToolbox
import AuralDockCore
import Darwin

@main
@MainActor
struct Probe {
    enum Failure: Error { case request, unsupported, parameter, render, invalidOutput }
    static func main() async {
        do {
            guard CommandLine.arguments.count == 2, CommandLine.arguments[1].utf8.count <= 65536,
                  let data = Data(base64Encoded: CommandLine.arguments[1]), data.count <= 49152 else { throw Failure.request }
            let chain = try JSONDecoder().decode(AudioUnitChain.self, from: data)
            guard chain.isValid, !chain.stages.isEmpty else { throw Failure.request }
            let result = try await render(chain)
            guard result.matches(chain) else { throw Failure.invalidOutput }
            FileHandle.standardOutput.write(try JSONEncoder().encode(result))
        } catch {
            // No plug-in error text, paths or proprietary state in stdout.
            exit(1)
        }
    }

    // Queue the buffer synchronously. Awaiting its consumption here would
    // deadlock manual rendering: consumption occurs in the render loop below.
    private static func scheduleSyntheticBuffer(_ buffer: AVAudioPCMBuffer, on player: AVAudioPlayerNode) {
        player.scheduleBuffer(buffer, completionHandler: nil)
    }

    static func render(_ chain: AudioUnitChain) async throws -> AudioUnitProbeResult {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512),
              let samples = input.floatChannelData else { throw Failure.render }
        input.frameLength = 48000
        // Synthetic low-level signal only. No file, microphone, tap or output device.
        for i in 0..<48000 {
            let t = Double(i)/48000
            samples[0][i] = Float(0.08*sin(2*Double.pi*440*t) + 0.04*sin(2*Double.pi*90*t))
            samples[1][i] = Float(0.08*sin(2*Double.pi*660*t) + 0.04*sin(2*Double.pi*90*t))
        }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        var previous: AVAudioNode = player
        var units: [(AudioUnitStage, AVAudioUnit)] = []
        for stage in chain.stages where !stage.bypassed {
            let id = stage.component
            let desc = AudioComponentDescription(componentType: id.type, componentSubType: id.subtype,
                componentManufacturer: id.manufacturer, componentFlags: 0, componentFlagsMask: 0)
            let unit = try await AVAudioUnit.instantiate(with: desc, options: .loadOutOfProcess)
            // Never intentionally fall back to in-process hosting.
            guard !unit.auAudioUnit.isLoadedInProcess,
                  unit.auAudioUnit.inputBusses.count == 1, unit.auAudioUnit.outputBusses.count == 1 else {
                throw Failure.unsupported
            }
            engine.attach(unit)
            engine.connect(previous, to: unit, format: format)
            previous = unit
            units.append((stage, unit))
        }
        engine.connect(previous, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        defer { player.stop(); engine.stop(); engine.disableManualRenderingMode() }
        try engine.start()

        var stageResults: [AudioUnitProbeStage] = []
        for (stage, unit) in units {
            let parameters = unit.auAudioUnit.parameterTree?.allParameters ?? []
            let writable = parameters.filter { $0.flags.contains(.flag_IsWritable) && $0.flags.contains(.flag_IsReadable) }
            for override in stage.parameters {
                let matches = writable.filter { $0.address == override.address }
                guard matches.count == 1, let parameter = matches.first,
                      parameter.minValue.isFinite, parameter.maxValue.isFinite,
                      override.value >= parameter.minValue, override.value <= parameter.maxValue else {
                    throw Failure.parameter
                }
                parameter.value = override.value
                guard parameter.value.isFinite else { throw Failure.parameter }
            }
            // Only expose finite readable/writable scalar parameters. Duplicate
            // addresses are omitted rather than editing an ambiguous target.
            let grouped = Dictionary(grouping: writable, by: \.address)
            let infos = grouped.values.filter { $0.count == 1 }.compactMap { group -> AUProbeParameterDescriptor? in
                guard let p = group.first else { return nil }
                let info = AUProbeParameterDescriptor(address: p.address, name: String(p.displayName.prefix(160)),
                    minimum: p.minValue, maximum: p.maxValue, value: p.value)
                return info.isValid ? info : nil
            }.sorted { $0.address < $1.address }
            stageResults.append(AudioUnitProbeStage(id: stage.id, latencySeconds: unit.auAudioUnit.latency,
                parameters: Array(infos.prefix(128))))
        }

        scheduleSyntheticBuffer(input, on: player)
        player.play()
        var frames = 0, attempts = 0
        var energy = 0.0, peak = 0.0
        while frames < 48000 && attempts < 256 {
            attempts += 1
            let count = AVAudioFrameCount(min(512, 48000-frames))
            let status = try engine.renderOffline(count, to: output)
            if status == .cannotDoInCurrentContext { continue }
            guard status == .success, output.frameLength > 0, output.frameLength <= count,
                  let channels = output.floatChannelData else { throw Failure.render }
            for c in 0..<2 {
                for i in 0..<Int(output.frameLength) {
                    let x = Double(channels[c][i])
                    guard x.isFinite, abs(x) <= 64 else { throw Failure.invalidOutput }
                    peak = max(peak, abs(x)); energy += x*x
                }
            }
            frames += Int(output.frameLength)
        }
        guard frames == 48000 else { throw Failure.render }
        return AudioUnitProbeResult(chain: chain, stages: stageResults, sampleRate: 48000,
            renderedFrames: frames, peak: peak, rms: min(peak, sqrt(energy/Double(frames*2))))
    }
}
#else
@main struct Probe { static func main() {} }
#endif
