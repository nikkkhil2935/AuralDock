#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct ListeningLimitControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var limit: ListeningLimit { viewModel.snapshot.profile.appMixes[bundleID]?.listeningLimit ?? .off }
    private var active: Bool {
        limit.enabled && viewModel.snapshot.mode != .bypassed && viewModel.snapshot.mixer[bundleID] == .rendering
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { limit.enabled }, set: { enabled in
                var next = limit; next.enabled = enabled
                viewModel.setListeningLimit(next, for: bundleID)
            })) {
                Label("Listening Level Limit", systemImage: "ear").font(.system(size: 12, weight: .semibold))
            }.accessibilityLabel("Digital listening limit for \(appName)")
            if limit.enabled {
                HStack {
                    Text("Peak ceiling").font(.caption)
                    Slider(value: Binding(get: { limit.peakDBFS }, set: { value in
                        var next = limit; next.peakDBFS = value
                        viewModel.setListeningLimit(next, for: bundleID)
                    }), in: -30 ... -3, step: 1)
                    .modifier(ScrollAdjustment(enabled: viewModel.mixerAvailable) { delta in
                        var next = limit
                        next.peakDBFS = min(-3, max(-30, (limit.peakDBFS + delta).rounded()))
                        viewModel.setListeningLimit(next, for: bundleID)
                    })
                    .accessibilityLabel("Digital peak ceiling in dBFS")
                    Text("\(limit.peakDBFS, specifier: "%.0f") dBFS").font(.caption.monospacedDigit())
                }
                Text(active ? "Ceiling requested for managed playback" : "Not active · managed playback required")
                    .font(.caption2).foregroundStyle(active ? Color.secondary : Color.orange)
                if active, let data = viewModel.listeningHistory.summaries[bundleID] {
                    if let peak = data.peakDBFS {
                        Text("Latest sample peak: \(peak, specifier: "%.1f") dBFS").font(.caption.monospacedDigit())
                    }
                    Text("Ceiling exceeded before limiting: \(data.limitedSeconds, specifier: "%.1f") s of samples").font(.caption2)
                }
                Text("Digital sample ceiling only, not a hearing-safe volume. Physical loudness depends on output volume, headphones and calibration. Other apps are not limited.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            .disabled(!viewModel.mixerAvailable)
    }
}

@MainActor
struct ListeningHistoryCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Estimated listening exposure", systemImage: "ear").font(.headline)
                    Spacer()
                    Button("Reset history") { viewModel.resetListeningHistory() }.buttonStyle(.borderless)
                }
                Text("Session-only digital playback statistics from explicitly enabled managed apps. Not sound pressure (dBA), total listening time or a medical dose estimate.")
                    .font(.caption).foregroundStyle(.secondary)
                if viewModel.listeningHistory.summaries.isEmpty {
                    Text("Enable Listening Level Limit for a managed app to see observed levels.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(viewModel.listeningHistory.summaries.keys.sorted(), id: \.self) { bundle in
                    if let data = viewModel.listeningHistory.summaries[bundle] {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(viewModel.mixerRows.first(where: { $0.bundleID == bundle })?.displayName ?? bundle)
                                .font(.caption.weight(.semibold)).lineLimit(1)
                            HStack {
                                Text("Active signal: \(data.activeSeconds / 60, specifier: "%.1f") min")
                                Spacer()
                                if let rms = data.rmsDBFS { Text("RMS \(rms, specifier: "%.1f") dBFS") }
                                else { Text("RMS —") }
                            }.font(.caption.monospacedDigit())
                            ProgressView(value: data.observedSeconds > 0 ? min(1, data.limitedSeconds / data.observedSeconds) : 0)
                                .accessibilityLabel("Fraction of observed samples above the digital ceiling before limiting")
                            Text("Observed: \(data.observedSeconds / 60, specifier: "%.1f") min · Ceiling exceeded: \(data.limitedSeconds, specifier: "%.1f") s")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("No audio recordings or persistent exposure history are created by this feature. Disabling a limit clears its history. Mixed applications, hardware gain, and unobserved periods are not represented.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
