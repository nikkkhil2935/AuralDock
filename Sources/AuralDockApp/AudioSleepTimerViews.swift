#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct AudioSleepTimerControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    @State private var minutes = 30
    @State private var fade = 30
    @State private var expanded = false
    private var status: AudioSleepTimerStatus? { viewModel.snapshot.sleepTimers[bundleID] }
    private var canStart: Bool {
        guard viewModel.snapshot.mode != .bypassed,
              viewModel.snapshot.mixer[bundleID] == .rendering else { return false }
        if case .paused = viewModel.snapshot.mode { return false }
        return true
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if let status {
                    SleepTimerStatusView(viewModel: viewModel, bundleID: bundleID, status: status)
                } else {
                    Picker("Quick duration", selection: $minutes) {
                        ForEach(Array(Set([5, 15, 30, 60, 90, 120, minutes])).sorted(), id: \.self) { value in
                            Text("\(value) min").tag(value)
                        }
                    }.pickerStyle(.menu)
                    Stepper("Custom: \(minutes) min", value: $minutes, in: 1...720)
                    Picker("Fade out", selection: $fade) {
                        ForEach([0, 10, 30, 60, 120, 300].filter { $0 <= minutes * 60 }, id: \.self) { value in
                            Text(value == 0 ? "Instant mute" : "\(value) seconds").tag(value)
                        }
                    }.onChange(of: minutes) { _, next in
                        if fade > next * 60 { fade = 0 }
                    }
                    Button("Start timer") {
                        viewModel.startSleepTimer(for: bundleID, configuration: AudioSleepTimerConfiguration(
                            durationSeconds: minutes * 60, fadeSeconds: fade))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canStart)
                    if !canStart {
                        Text("Enable mixing and play audio to start a timer.").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("Fades only managed playback, then holds it muted until canceled. Saved app volume is not changed. Does not pause the player or put your Mac to sleep.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(.top, 6)
        } label: {
            HStack {
                Label("Audio Sleep Timer", systemImage: "timer").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(status.map { $0.phase == .held ? "Mute hold" : timerText($0.remainingSeconds) } ?? "Off")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .onChange(of: status != nil) { _, running in if running { expanded = true } }
        .accessibilityLabel("Audio sleep timer for \(appName)")
    }
}

@MainActor
private struct SleepTimerStatusView: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let status: AudioSleepTimerStatus
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(status.phase == .held ? "Mute hold" : timerText(status.remainingSeconds))
                    .font(.system(size: 18, weight: .semibold))
                    .monospacedDigit()
                Spacer()
                Text(status.phase == .held ? "Ended" : status.phase == .fading ? "Fading out" : "Counting down")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: 1 - status.remainingSeconds / Double(status.durationSeconds))
                .accessibilityLabel("Timer progress")
            if status.phase == .fading {
                Text("Timer gain: \(Int((status.multiplier * 100).rounded()))% of current app gain")
                    .font(.caption.monospacedDigit())
            }
            if viewModel.snapshot.mixer[bundleID] != .rendering {
                Text("Playback is not currently verified as rendering. The timer remains in effect for managed playback when available.")
                    .font(.caption2).foregroundStyle(.orange)
            }
            if case .paused = viewModel.snapshot.mode {
                Text("Guard paused: gradual updates are suspended; the deadline still requests silence.")
                    .font(.caption2).foregroundStyle(.orange)
            }
            Button(status.phase == .held ? "Release mute hold" : "Cancel timer") {
                viewModel.cancelSleepTimer(for: bundleID)
            }.buttonStyle(.bordered)
        }
    }
}

@MainActor
struct AudioSleepTimerSettings: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var selectedBundle = ""
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Audio Sleep Timers", systemImage: "timer").font(.headline)
                Text("Independent timers for managed apps. Timers continue across profile changes and Mac sleep; a completed timer stays muted until released.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(viewModel.snapshot.sleepTimers.keys.sorted(), id: \.self) { bundle in
                    if let status = viewModel.snapshot.sleepTimers[bundle] {
                        Text(name(bundle)).font(.caption.weight(.semibold))
                        SleepTimerStatusView(viewModel: viewModel, bundleID: bundle, status: status)
                        Divider()
                    }
                }
                let available = viewModel.mixerRows.filter {
                    $0.isArmed && !$0.isIgnored && $0.bundleID != nil &&
                    $0.bundleID.map { viewModel.snapshot.sleepTimers[$0] == nil } == true
                }
                if let first = available.first, let bundle = available.first(where: { $0.bundleID == selectedBundle })?.bundleID ?? first.bundleID {
                    Picker("New timer for", selection: Binding(get: { bundle }, set: { selectedBundle = $0 })) {
                        ForEach(available) { row in
                            if let id = row.bundleID { Text(row.displayName).tag(id) }
                        }
                    }
                    AudioSleepTimerControls(viewModel: viewModel, bundleID: bundle, appName: name(bundle)).id(bundle)
                } else if viewModel.snapshot.sleepTimers.isEmpty {
                    Text("No managed apps ready. Enable mixing in the Mixer first.").font(.caption).foregroundStyle(.secondary)
                }
                Text("Session only. Disabling mixing, emergency bypass or quitting ends timer control and may restore ordinary playback. No OS-wide mute guarantee.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func name(_ bundle: String) -> String {
        viewModel.mixerRows.first(where: { $0.bundleID == bundle })?.displayName ?? bundle
    }
}

private func timerText(_ seconds: Double) -> String {
    let whole = max(0, Int(ceil(seconds)))
    if whole >= 3600 { return String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60) }
    return String(format: "%02d:%02d", whole / 60, whole % 60)
}
#endif
