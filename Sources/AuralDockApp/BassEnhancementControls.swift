#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct BassEnhancementControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var config: BassEnhancement {
        viewModel.snapshot.profile.appMixes[bundleID]?.bassEnhancement ?? .off
    }
    private var active: Bool {
        config.enabled && viewModel.snapshot.mode != .bypassed &&
        viewModel.snapshot.mixer[bundleID] == .rendering
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { config.enabled }, set: { next in update { $0.enabled = next } })) {
                Label("Bass Enhancement", systemImage: "waveform").font(.system(size: 12, weight: .semibold))
            }.accessibilityLabel("Bass enhancement for \(appName)")
            if config.enabled {
                HStack {
                    Menu(BassPreset.allCases.first(where: { $0.configuration == config })?.title ?? "Custom") {
                        ForEach(BassPreset.allCases) { preset in
                            Button(preset.title) { viewModel.setBassEnhancement(preset.configuration, for: bundleID) }
                        }
                    }.menuStyle(.borderedButton)
                    Spacer()
                    Button("Reset") { viewModel.setBassEnhancement(.off, for: bundleID) }.buttonStyle(.borderless)
                }
                slider("Bass cutoff", value: config.frequency, range: 60...180, step: 5,
                       display: String(format: "%.0f Hz", config.frequency)) { next in update { $0.frequency = next } }
                slider("Bass boost", value: config.bassDB, range: 0...9, step: 0.5,
                       display: String(format: "+%.1f dB", config.bassDB)) { next in update { $0.bassDB = next } }
                slider("Sub-bass", value: config.subDB, range: 0...6, step: 0.5,
                       display: String(format: "+%.1f dB", config.subDB)) { next in update { $0.subDB = next } }
                Text(active ? "Processing managed playback" : "Saved · requires active managed playback")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Sub-bass focuses on frequencies below approximately 45 Hz. Enhancement is reduced near digital full scale; the final limiter still applies.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Boosts existing low frequencies, not generated subharmonics. Combined effects and speaker capability affect the result. Start with moderate levels.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .disabled(!viewModel.mixerAvailable)
    }

    private func update(_ transform: (inout BassEnhancement) -> Void) {
        var next = config
        transform(&next)
        viewModel.setBassEnhancement(next, for: bundleID)
    }

    private func slider(_ label: String, value: Double, range: ClosedRange<Double>, step: Double,
                        display: String, change: @escaping @MainActor @Sendable (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).frame(width: 72, alignment: .leading)
            Slider(value: Binding(get: { value }, set: change), in: range, step: step)
                .accessibilityLabel("\(label) for \(appName)")
            Text(display).font(.caption.monospacedDigit()).frame(width: 68, alignment: .trailing)
        }
    }
}
#endif
