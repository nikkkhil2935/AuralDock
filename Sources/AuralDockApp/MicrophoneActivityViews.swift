#if os(macOS)
import SwiftUI
import AuralDockPresentation

@MainActor
struct MicrophoneActivitySummary: View {
    @Bindable var viewModel: AuralDockViewModel
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if viewModel.localMicrophoneActive {
                Label(viewModel.isRunningMicTest ? "AuralDock microphone test" : "AuralDock microphone processing",
                      systemImage: "mic.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
            if viewModel.preferences.microphoneActivityIndicator == true {
                let report = viewModel.microphoneActivity
                if !report.active.isEmpty {
                    Label("Observed audio input · \(report.active.count)", systemImage: "mic.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    ForEach(compact ? Array(report.active.prefix(6)) : report.active) { item in
                        Text(item.bundleID.map { AudioAppCatalog.displayName(for: $0) } ?? "Unknown process (PID \(item.pids.first ?? 0))")
                            .font(.caption).lineLimit(1)
                    }
                    if compact && report.active.count > 6 { Text("And \(report.active.count - 6) more · see Devices").font(.caption2) }
                } else {
                    Text(report.coverage == .observed ? "No active input streams observed" : "Input activity unavailable or incomplete")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if report.coverage == .partial {
                    Text("Some process input readings unavailable.").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Button("Mute supported microphones") { viewModel.muteAllConnectedMicrophones() }
                .buttonStyle(.bordered).controlSize(.small)
            if let report = viewModel.microphoneMuteReport {
                Text("Last mute attempt: \(report.muted.count) verified, \(report.unsupported.count) unsupported, \(report.failed.count) failed.")
                    .font(.caption2).foregroundStyle(report.allVerified ? Color.secondary : Color.orange)
            }
            Text("Mute depends on device support. Input activity is not proof of recording.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

@MainActor
struct MicrophoneActivityCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 9) {
                Toggle("Microphone Usage Indicator", isOn: Binding(
                    get: { viewModel.preferences.microphoneActivityIndicator == true },
                    set: { enabled in viewModel.updatePreferences { $0.microphoneActivityIndicator = enabled } }
                )).font(.system(size: 13, weight: .semibold))
                if viewModel.preferences.microphoneActivityIndicator == true {
                    Toggle("Warn when new audio input activity is observed", isOn: Binding(
                        get: { viewModel.preferences.microphoneActivityWarnings == true },
                        set: { enabled in viewModel.updatePreferences { $0.microphoneActivityWarnings = enabled } }
                    )).font(.caption)
                }
                if viewModel.preferences.microphoneActivityIndicator == true || viewModel.localMicrophoneActive {
                    MicrophoneActivitySummary(viewModel: viewModel)
                }
                Text("Uses existing Core Audio process metadata, not audio samples. Includes virtual input streams and may miss apps or helper processes. Cannot verify which physical microphone is used, whether audio is saved, or whether it is transmitted.")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("No activity history is saved. The macOS privacy indicator remains the authoritative system indicator.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
