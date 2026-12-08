#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AuralDockCore
import AuralDockPresentation

@MainActor
struct EngineHealthCard: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var message: String?
    private var snapshot: BackendSnapshot { viewModel.snapshot }
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Audio Engine Health", systemImage: "waveform.path.ecg").font(.headline)
                Text("Managed playback diagnostics · current session counters").font(.caption).foregroundStyle(.secondary)
                status("Mixer available", viewModel.mixerAvailable)
                status("Device inventory", snapshot.inventory != nil)
                status("Process inventory", snapshot.processes != nil)
                status("Default input", snapshot.preflight.inputAvailable)
                status("Default output", snapshot.preflight.outputAvailable)
                if snapshot.mode == .bypassed {
                    Text("Emergency bypass active").font(.caption).foregroundStyle(.orange)
                }
                if snapshot.mixer.isEmpty {
                    Text("No armed playback sessions. Monitoring does not arm audio capture.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(snapshot.mixer.keys.sorted(), id: \.self) { bundle in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(AudioAppCatalog.displayName(for: bundle)).font(.caption.weight(.semibold))
                            Spacer()
                            Text(snapshot.mixer[bundle]?.rawValue ?? "Unknown").font(.caption)
                                .foregroundStyle(snapshot.mixer[bundle] == .failed ? Color.orange : Color.secondary)
                        }
                        if let sample = snapshot.engineHealth[bundle], sample.valid {
                            metric("Session sample rate", "\(Int(sample.sampleRate)) Hz")
                            metric("Configured added delay", "\(sample.configuredDelayMS) ms")
                            metric("Rendered frames", String(sample.frames))
                            metric("Active callbacks", String(sample.callbacks))
                            metric("Invalid buffers", String(sample.invalidBuffers))
                            metric("Timestamp discontinuities", String(sample.timestampGaps))
                            metric("Estimated short forward-gap frames", String(sample.estimatedMissingFrames))
                            metric("Over-budget callbacks", "\(sample.overBudget) / \(sample.timedCallbacks)")
                            metric("Peak callback time", sample.peakRenderMS.map { String(format: "%.3f ms", $0) } ?? "Unavailable")
                            metric("Recording ring dropped frames (last recording)", String(sample.recordingDroppedFrames))
                            if sample.watchdogTriggered {
                                Text("Watchdog detected a stalled session.").font(.caption).foregroundStyle(.orange)
                            }
                        } else { Text("Session telemetry unavailable.").font(.caption2).foregroundStyle(.secondary) }
                        if snapshot.mixer[bundle] == .failed {
                            Text("Review the route and audio settings, then re-enable mixing explicitly in the Mixer. No automatic restart or permission changes.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }.padding(8).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
                Button("Export Sanitized Engine Report…") {
                    do {
                        let data = try EngineHealthReport(snapshot: snapshot).encode()
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [.json]
                        panel.nameFieldStringValue = "AuralDock-engine-health.json"
                        if panel.runModal() == .OK, let url = panel.url {
                            try data.write(to: url, options: .atomic)
                            message = "Report saved."
                        }
                    } catch { message = "Report could not be saved." }
                }.buttonStyle(.bordered)
                if let message { Text(message).font(.caption2) }
                Text("Timestamp gaps and callback budgets are diagnostic proxies, not measured hardware underruns or CPU utilization. Configured delay is not end-to-end latency. Counters may reset when a session is replaced; paused or failed sessions may show historical counters. Reports omit app/device identifiers and audio.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func status(_ label: String, _ state: Bool?) -> some View {
        metric(label, state.map { $0 ? "Available" : "Unavailable" } ?? "Unknown")
    }
    private func metric(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }.font(.caption2)
    }
}
#endif
