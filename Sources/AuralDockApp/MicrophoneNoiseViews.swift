#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct MicrophoneNoiseControls: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var source = ""
    @State private var destination = ""
    @State private var strength = 0.65
    @State private var confirm = false

    private var inputs: [Endpoint] {
        (viewModel.snapshot.inventory?.devices ?? []).filter {
            $0.supports(.input) && [.builtIn, .usb, .wired, .bluetooth].contains($0.transport)
        }
    }
    private var destinations: [Endpoint] {
        (viewModel.snapshot.inventory?.devices ?? []).filter {
            $0.transport == .virtual && $0.supports(.input) && $0.supports(.output) && $0.id != VirtualDevicePolicy.cableUID &&
            $0.id != viewModel.snapshot.inventory?.routes.output
        }
    }
    private var active: Bool { viewModel.microphoneNoiseStatus?.capturesAudio == true }
    private var cleanup: Bool { viewModel.microphoneNoiseStatus?.state == .cleanupPending }

    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Microphone Noise Cancellation", systemImage: "mic.badge.plus")
                    .font(.system(size: 13, weight: .semibold))
                Text("Local noise suppression for outgoing microphone audio. Requires a dedicated virtual loopback device that you select as the microphone in your meeting app.")
                    .font(.caption).foregroundStyle(.secondary)
                if active, let status = viewModel.microphoneNoiseStatus {
                    Label("Microphone forwarding enabled", systemImage: "mic.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    Text("Input: \(name(status.sourceUID)) → \(name(status.destinationUID))")
                        .font(.caption2).lineLimit(2)
                    meter("Original", status.rawPeak)
                    meter("Processed", status.cleanPeak)
                } else {
                    Picker("Physical microphone", selection: $source) {
                        Text("Choose a microphone").tag("")
                        ForEach(inputs) { device in Text(device.name).tag(device.id) }
                    }.disabled(viewModel.isStartingMicrophoneNoise || cleanup)
                    Picker("Virtual loopback", selection: $destination) {
                        Text("Choose a dedicated virtual device").tag("")
                        ForEach(destinations) { device in Text(device.name).tag(device.id) }
                    }.disabled(viewModel.isStartingMicrophoneNoise || cleanup)
                    if destinations.isEmpty {
                        Text("No compatible virtual loopback detected. The AuralDock driver requires separate installation and native validation. You can also use a trusted external loopback.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Text("Strength").font(.caption)
                    Slider(value: Binding(get: { active ? viewModel.microphoneNoiseStrength : strength }, set: { next in
                        if active { viewModel.setMicrophoneNoiseStrength(next) }
                        else { strength = next }
                    }), in: 0...1, step: 0.05)
                        .accessibilityLabel("Microphone noise suppression strength")
                    Text("\(Int(((active ? viewModel.microphoneNoiseStrength : strength) * 100).rounded()))%").font(.caption.monospacedDigit())
                }
                if active || viewModel.isStartingMicrophoneNoise || cleanup {
                    Button(cleanup ? "Retry cleanup" : "Stop microphone processing") { viewModel.stopMicrophoneNoise() }
                        .buttonStyle(.bordered)
                } else {
                    Button("Start noise suppression…") { confirm = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(!inputs.contains(where: { $0.id == source }) ||
                                  !destinations.contains(where: { $0.id == destination }) ||
                                  viewModel.snapshot.mode == .bypassed || viewModel.isRunningMicTest || viewModel.isRunningToneTest)
                }
                if let detail = viewModel.microphoneNoiseStatus?.detail {
                    Text(detail).font(.caption).foregroundStyle(.orange)
                }
                Text("Reduces low-level background noise and rumble. Not AI speaker separation or acoustic echo cancellation. Your receiving app can record or transmit the forwarded audio.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Forward microphone audio?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Start Microphone Processing") {
                let mic = source, loop = destination, amount = strength
                Task { await viewModel.startMicrophoneNoise(source: mic, destination: loop, strength: amount) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Audio from \(name(source)) will be sent to \(name(destination)) until stopped. Any application listening to that device may receive your microphone. Use a dedicated trusted loopback; do not use it as your speakers.")
        }
        .onAppear {
            if source.isEmpty, let first = inputs.first { source = first.id }
            if destination.isEmpty, destinations.contains(where: { $0.id == VirtualDevicePolicy.microphoneUID }) { destination = VirtualDevicePolicy.microphoneUID }
        }
    }

    private func name(_ uid: String) -> String {
        viewModel.snapshot.inventory?.devices.first(where: { $0.id == uid })?.name ?? "Disconnected device"
    }
    private func meter(_ label: String, _ peak: Double) -> some View {
        HStack {
            Text(label).font(.caption).frame(width: 66, alignment: .leading)
            ProgressView(value: min(1, max(0, peak))).accessibilityLabel("\(label) microphone level")
        }
    }
}

struct MicrophoneNoiseBanner: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        if viewModel.microphoneNoiseStatus?.capturesAudio == true {
            HStack {
                Label("MIC · Processing input", systemImage: "mic.fill").foregroundStyle(.orange).font(.caption)
                Spacer()
                Button("Stop") { viewModel.stopMicrophoneNoise() }.buttonStyle(.bordered)
            }.padding(.horizontal, 12).padding(.vertical, 5)
        }
    }
}
#endif
