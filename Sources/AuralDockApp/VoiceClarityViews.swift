#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct VoiceClarityControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var clarity: VoiceClarity { viewModel.snapshot.profile.appMixes[bundleID]?.voiceClarity ?? .off }
    private var health: MixerHealth? { viewModel.snapshot.mixer[bundleID] }
    private var status: String {
        if clarity.mode == .off || clarity.strength == 0 { return "Off" }
        if viewModel.snapshot.mode == .bypassed { return "Bypassed" }
        switch health {
        case .rendering: return "Processing managed audio"
        case .waitingForAudio: return "Waiting for audio"
        case .paused: return "Paused"
        case .failed: return "Audio engine error"
        case nil: return "Saved · enable app mixing to apply"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Voice Clarity", systemImage: "waveform.and.mic").font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker("Voice Clarity", selection: Binding(get: { clarity.mode }, set: { mode in
                    var next = clarity
                    next.mode = mode
                    viewModel.setVoiceClarity(next, for: bundleID)
                })) {
                    ForEach(VoiceClarityMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }
                .labelsHidden().pickerStyle(.menu).fixedSize()
                .accessibilityLabel("Voice Clarity preset for \(appName)")
            }
            if clarity.mode != .off {
                HStack {
                    Text("Intensity").font(.caption)
                    Slider(value: Binding(get: { clarity.strength }, set: { value in
                        var next = clarity
                        next.strength = value
                        viewModel.setVoiceClarity(next, for: bundleID)
                    }), in: 0...1, step: 0.05)
                    .accessibilityLabel("Voice Clarity intensity for \(appName)")
                    Text("\(Int((clarity.strength * 100).rounded()))%").font(.caption.monospacedDigit())
                }
                Text(description).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(status).font(.caption2).foregroundStyle(health == .failed ? Color.orange : Color.secondary)
                    Spacer()
                    Button("Reset") { viewModel.setVoiceClarity(.off, for: bundleID) }
                        .buttonStyle(.borderless).font(.caption)
                }
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .disabled(!viewModel.mixerAvailable)
    }
    private var description: String {
        switch clarity.mode {
        case .off: return "Original audio."
        case .speech: return "Reduce rumble and emphasize speech frequencies."
        case .dialogue: return "Emphasize center dialogue and reduce stereo-side speech-band content."
        case .noisyAudio: return "Reduce rumble, high-frequency noise and quiet background sound. Loud overlapping noise may remain."
        }
    }
}

struct VoiceClaritySettings: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var selectedBundle = ""
    var body: some View {
        let rows = viewModel.mixerRows.filter { $0.bundleID != nil && !$0.isIgnored }
        let selected = rows.first { $0.bundleID == selectedBundle } ?? rows.first
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Voice Clarity", systemImage: "waveform.and.mic").font(.system(size: 14, weight: .semibold))
                Text("Local speech enhancement on managed playback. Does not isolate speakers or process your microphone.")
                    .font(.caption).foregroundStyle(.secondary)
                if let selected, let bundle = selected.bundleID {
                    Picker("Application", selection: Binding(get: { bundle }, set: { selectedBundle = $0 })) {
                        ForEach(rows) { row in
                            if let id = row.bundleID { Text(row.displayName).tag(id) }
                        }
                    }
                    VoiceClarityControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    NormalizationControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    SpatialSimulationControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    BassEnhancementControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    StereoBalanceControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    MonoAudioControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    ListeningLimitControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    AudioSleepTimerControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    AudioDelayControls(viewModel: viewModel, bundleID: bundle, appName: selected.displayName)
                    AudioUnitChainControls(viewModel: viewModel, bundleID: bundle).id(bundle)
                    if !selected.isArmed {
                        Button("Enable mixing for \(selected.displayName)") { viewModel.enableMixing(for: bundle) }
                            .buttonStyle(.borderedProminent)
                            .disabled(!selected.canArm || !viewModel.mixerAvailable)
                    }
                } else {
                    Text("Play audio or pin an app in Mixer to configure this effect.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
#endif
