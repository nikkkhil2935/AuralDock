#if os(macOS)
import SwiftUI
import Charts
import AuralDockPresentation

@MainActor
struct AudioUsageStatisticsCard: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var period = 7
    @State private var confirmReset = false
    @State private var confirmDisable = false
    private var history: AudioUsageHistory { viewModel.audioUsage.history }
    private var keys: [String] { AudioUsageHistory.recentKeys(days: period, at: .now) }
    private var total: Double { keys.reduce(0) { $0 + (history.days[$1]?.observedSeconds ?? 0) } }
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Audio Usage Statistics", isOn: Binding(
                    get: { viewModel.preferences.audioUsageEnabled == true },
                    set: { enabled in
                        if enabled { viewModel.updatePreferences { $0.audioUsageEnabled = true } }
                        else { confirmDisable = true }
                    }
                )).font(.system(size: 13, weight: .semibold))
                Text("Optional local estimates of playback-stream activity. No audio samples, track names, microphone activity or uploaded analytics.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = viewModel.audioUsage.error {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
                if viewModel.preferences.audioUsageEnabled == true {
                    Picker("Keep history", selection: Binding(
                        get: { viewModel.preferences.audioUsageRetentionDays == 7 ? 7 : 30 },
                        set: { value in viewModel.updatePreferences { $0.audioUsageRetentionDays = value } }
                    )) {
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                    }
                    Picker("Report", selection: $period) {
                        Text("Today").tag(1)
                        Text("Last 7 days").tag(7)
                    }.pickerStyle(.segmented)
                    Text(duration(total))
                        .font(.system(size: 26, weight: .semibold))
                        .monospacedDigit()
                    Text("Observed playback time · overlapping apps counted once").font(.caption).foregroundStyle(.secondary)
                    Chart(keys, id: \.self) { key in
                        BarMark(x: .value("Local day", String(key.suffix(5))),
                                y: .value("Minutes", (history.days[key]?.observedSeconds ?? 0)/60))
                    }.frame(height: 120)
                    .accessibilityLabel("Observed playback minutes by day")
                    .chartYAxisLabel("Minutes")
                    rows("Applications", history.total(for: keys, entries: \.apps))
                    rows("Default output during observed playback", history.total(for: keys, entries: \.defaultOutputs))
                    rows("Managed output destinations", history.total(for: keys, entries: \.managedOutputs))
                    Text("Apps may play simultaneously. Device totals overlap; the default route does not prove the app used that device. Silent or muted streams may count. Missing observations, sleep and long gaps are omitted.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Button("Reset usage history…", role: .destructive) { confirmReset = true }
                    .buttonStyle(.bordered)
                Text("Disabling tracking deletes saved history. Data stays in a private local file and is not included in MCP or Raycast exports.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("Delete all audio usage history?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Delete History", role: .destructive) { viewModel.resetAudioUsage() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Turn off tracking and delete history?", isPresented: $confirmDisable, titleVisibility: .visible) {
            Button("Disable and Delete", role: .destructive) { viewModel.updatePreferences { $0.audioUsageEnabled = false } }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private func rows(_ title: String, _ data: [String: AudioUsageEntry]) -> some View {
        Text(title).font(.caption.weight(.semibold))
        if data.isEmpty {
            Text("No observations").font(.caption2).foregroundStyle(.secondary)
        }
        let sorted = data.sorted { $0.value.seconds > $1.value.seconds }
        let maxSeconds = max(1, sorted.first?.value.seconds ?? 0)
        ForEach(Array(sorted.prefix(10)), id: \.key) { pair in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(pair.value.label).lineLimit(1)
                    Spacer()
                    Text(duration(pair.value.seconds)).monospacedDigit()
                }.font(.caption)
                ProgressView(value: pair.value.seconds/maxSeconds).accessibilityLabel(pair.value.label)
            }
        }
        if sorted.count > 10 { Text("Top 10 by observed duration").font(.caption2).foregroundStyle(.secondary) }
    }
    private func duration(_ seconds: Double) -> String {
        let minutes = Int(max(0, seconds)/60)
        return minutes >= 60 ? "\(minutes/60)h \(minutes%60)m" : "\(minutes)m"
    }
}
#endif
