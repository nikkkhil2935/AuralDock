#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct MonoAudioControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var config: MonoAudio { viewModel.snapshot.profile.appMixes[bundleID]?.monoAudio ?? .off }
    private var balance: StereoBalance { viewModel.snapshot.profile.appMixes[bundleID]?.stereoBalance ?? .center }
    private var active: Bool {
        config.mode != .stereo && viewModel.snapshot.mode != .bypassed &&
        viewModel.snapshot.mixer[bundleID] == .rendering
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Mono Audio", systemImage: "ear").font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker("Mono audio mode", selection: Binding(get: { config.mode }, set: { mode in
                    update { $0.mode = mode }
                })) {
                    ForEach(MonoAudioMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden().pickerStyle(.menu)
                .accessibilityLabel("Mono audio mode for \(appName)")
            }
            if config.mode != .stereo {
                if config.mode == .mix {
                    HStack {
                        Text("L").font(.caption)
                        Slider(value: Binding(get: { config.rightWeight }, set: { weight in
                            update { $0.rightWeight = weight }
                        }), in: 0...1, step: 0.05)
                        .accessibilityLabel("Right channel contribution to mono mix")
                        Text("R").font(.caption)
                    }
                    Text("Left \(Int(((1-config.rightWeight)*100).rounded()))% · Right \(Int((config.rightWeight*100).rounded()))%")
                        .font(.caption.monospacedDigit())
                    Button("Equal mix") { update { $0.rightWeight = 0.5 } }.buttonStyle(.borderless)
                }
                HStack {
                    Text(active ? "Processing managed playback" : "Saved · requires active managed playback")
                        .font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset") { viewModel.setMonoAudio(.off, for: bundleID) }.buttonStyle(.borderless)
                }
                Text("Sends the selected mix to both channels. Useful for single-ear listening or recordings with speech on only one side.")
                    .font(.caption).foregroundStyle(.secondary)
                if balance.left != balance.right {
                    Text("Your app balance is asymmetric and remains applied after mono conversion.")
                        .font(.caption2).foregroundStyle(.orange)
                }
                Text("Managed playback only, not the macOS system-wide Mono Audio setting. Opposite-phase signals can cancel in an equal mix. Left/right options select the post-effects channel.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .disabled(!viewModel.mixerAvailable)
    }
    private func update(_ transform: (inout MonoAudio) -> Void) {
        var next = config
        transform(&next)
        viewModel.setMonoAudio(next, for: bundleID)
    }
}
#endif
