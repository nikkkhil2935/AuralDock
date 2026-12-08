#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct AudioDelayControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    @State private var expanded = false
    private var delay: Int { viewModel.snapshot.profile.appMixes[bundleID]?.audioDelay?.milliseconds ?? 0 }
    private var active: Bool {
        guard viewModel.snapshot.mixer[bundleID] == .rendering,
              viewModel.snapshot.mode != .bypassed else { return false }
        if case .paused = viewModel.snapshot.mode { return false }
        return true
    }
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Added delay").font(.caption)
                    Spacer()
                    Text("\(delay) ms")
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                }
                Slider(value: Binding(get: { Double(delay) }, set: { update(Int($0.rounded())) }),
                       in: 0...1000, step: 1)
                    .modifier(ScrollAdjustment(enabled: viewModel.mixerAvailable) { delta in
                        update(delay + Int((delta * 10).rounded()))
                    })
                    .accessibilityLabel("Added audio delay for \(appName) in milliseconds")
                Stepper("Fine adjustment: \(delay) ms", value: Binding(get: { delay }, set: update), in: 0...1000)
                    .font(.caption)
                HStack {
                    Menu("Presets") {
                        ForEach(AudioDelayPreset.allCases) { preset in
                            Button(preset.title) { update(preset.rawValue) }
                        }
                    }
                    Spacer()
                    Button("Reset") { update(0) }.buttonStyle(.borderless)
                }
                Text(active ? "Requested added DSP latency: \(delay) ms" : "Saved · requires active managed playback")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Use when sound leads the picture. If sound already lags behind video, reduce this delay or adjust the video player. This cannot advance audio or remove Bluetooth latency.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Changing delay discards buffered audio and may create a brief gap. Reported delay excludes hardware, Bluetooth, system and other processing latency. One delay applies to all outputs of this app.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(.top, 6)
        } label: {
            HStack {
                Label("Audio Delay / Lip Sync", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(delay == 0 ? "Off" : "+\(delay) ms").font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .disabled(!viewModel.mixerAvailable)
    }
    private func update(_ milliseconds: Int) {
        viewModel.setAudioDelay(AudioDelay(milliseconds: min(1000, max(0, milliseconds))), for: bundleID)
    }
}
#endif
