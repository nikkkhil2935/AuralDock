#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct NormalizationControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var config: VolumeNormalization { viewModel.snapshot.profile.appMixes[bundleID]?.normalization ?? .off }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { config.enabled }, set: { enabled in
                var next = config
                next.enabled = enabled
                viewModel.setVolumeNormalization(next, for: bundleID)
            })) {
                Label("Smart Volume", systemImage: "waveform.path")
                    .font(.system(size: 12, weight: .semibold))
            }
            .accessibilityLabel("Smart Volume for \(appName)")
            if config.enabled {
                HStack {
                    Text("Target").font(.caption)
                    Picker("Target loudness", selection: Binding(get: { config.targetDBFS }, set: { level in
                        var next = config
                        next.targetDBFS = level
                        viewModel.setVolumeNormalization(next, for: bundleID)
                    })) {
                        Text("Quiet · −24 dBFS").tag(-24.0)
                        Text("Balanced · −20 dBFS").tag(-20.0)
                        Text("Strong · −16 dBFS").tag(-16.0)
                        if ![-24.0, -20, -16].contains(config.targetDBFS) {
                            Text("\(config.targetDBFS, specifier: "%.1f") dBFS").tag(config.targetDBFS)
                        }
                    }.labelsHidden().pickerStyle(.menu)
                    Spacer()
                    Button("Reset") { viewModel.setVolumeNormalization(.off, for: bundleID) }
                        .buttonStyle(.borderless).font(.caption)
                }
                Text(viewModel.snapshot.mixer[bundleID] == .rendering && viewModel.snapshot.mode != .bypassed
                     ? "Adaptive RMS leveling · managed audio" : "Saved · active only during managed playback")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Reduces sudden loudness differences and gently raises quieter passages. No boost during silence; your volume and mute still apply.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .disabled(!viewModel.mixerAvailable)
    }
}
#endif
