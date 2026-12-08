#if os(macOS)
import SwiftUI
import Observation
import AuralDockCore
import AuralDockPresentation

@MainActor
@Observable
final class NotchPanelState {
    var expanded = false
    var visible = false
    var fullControls = false
}

@MainActor
struct NotchHostView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Bindable var viewModel: AuralDockViewModel
    @Bindable var panelState: NotchPanelState
    @State private var media = NotchMediaController()
    @State private var peaks: [Double] = []
    @State private var output: OutputControls?
    @State private var micMuted: Bool?
    @State private var sampledOutputUID: String?
    @State private var sampledInputUID: String?
    private var isExpanded: Bool { panelState.expanded }
    private var mediaActive: Bool { panelState.visible && viewModel.preferences.smartNotchMediaEnabled == true }
    let onSetExpanded: (Bool) -> Void
    let onSetFullControls: (Bool) -> Void
    let onHoverChanged: (Bool) -> Void
    let onOpenSettings: (SettingsSection) -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            collapsedBar
                .frame(height: 36)

            if isExpanded {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Button("Audio") { onSetFullControls(false) }
                            .buttonStyle(AuralPressableButtonStyle())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                !panelState.fullControls ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06),
                                in: Capsule()
                            )
                            .foregroundStyle(!panelState.fullControls ? Color.accentColor : Color.secondary)
                            .font(.system(size: 11, weight: !panelState.fullControls ? .semibold : .medium))
                            .accessibilityAddTraits(!panelState.fullControls ? .isSelected : [])

                        Button("Full controls") { onSetFullControls(true) }
                            .buttonStyle(AuralPressableButtonStyle())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                panelState.fullControls ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06),
                                in: Capsule()
                            )
                            .foregroundStyle(panelState.fullControls ? Color.accentColor : Color.secondary)
                            .font(.system(size: 11, weight: panelState.fullControls ? .semibold : .medium))
                            .accessibilityAddTraits(panelState.fullControls ? .isSelected : [])

                        Spacer()
                        Button { onOpenSettings(.notch) } label: {
                            Image(systemName: "gearshape")
                                .frame(minWidth: AuralTokens.controlMinHeight, minHeight: AuralTokens.controlMinHeight)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Open notch settings")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    if panelState.fullControls {
                        MainPanelView(viewModel: viewModel, isNotchHosted: true,
                                      onOpenSettings: onOpenSettings, onClose: { onSetExpanded(false) }, onQuit: onQuit)
                    } else {
                        ScrollView {
                            VStack(spacing: 4) {
                                SmartNotchDeck(viewModel: viewModel, media: media, peaks: peaks,
                                               output: sampledOutputUID == viewModel.currentOutputEndpoint?.id ? output : nil,
                                               micMuted: sampledInputUID == viewModel.currentInputEndpoint?.id ? micMuted : nil,
                                               onOpenSettings: { onOpenSettings(.notch) })
                                if viewModel.showMicrophoneActivity {
                                    MicrophoneActivitySummary(viewModel: viewModel, compact: true).padding(.horizontal, 14).padding(.vertical, 4)
                                }
                                if viewModel.preferences.airPodsBatteryEnabled == true, let device = viewModel.activeAirPodsBattery {
                                    AirPodsBatteryRow(device: device).padding(.horizontal, 14).padding(.vertical, 4)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                )
            }
        }
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                    }
            } else {
                RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                    .fill(.ultraThickMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    }
            }
        }
        .shadow(color: Color.black.opacity(0.24), radius: isExpanded ? 18 : 8, y: 4)
        .onHover(perform: onHoverChanged)
        .onExitCommand { onSetExpanded(false) }
        .onChange(of: viewModel.preferences.smartNotchMediaEnabled) { _, _ in
            media.reset(clearUnavailable: true)
        }
        .task(id: mediaActive) {
            media.reset(clearUnavailable: false)
            guard mediaActive else { return }
            while !Task.isCancelled {
                await media.poll()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
        .task(id: panelState.visible) {
            peaks = []
            output = nil
            micMuted = nil
            sampledOutputUID = nil
            sampledInputUID = nil
            guard panelState.visible else { return }
            var cycle = 0
            while !Task.isCancelled {
                let active = (viewModel.snapshot.processes ?? []).filter { $0.isPlaying }
                let preferred = media.provider?.rawValue
                let ids = Set(active.compactMap(\.bundleID))
                let chosen = preferred.flatMap { ids.contains($0) ? $0 : nil }
                let candidates = chosen.map { [$0] } ?? ids.sorted()
                let level = candidates.compactMap { viewModel.backend.managedPlaybackPeak(for: $0) }.max()
                if let level = SmartNotchPolicy.normalizedPeak(level) {
                    peaks = Array((peaks + [level]).suffix(9))
                } else { peaks = [] }
                if cycle % 4 == 0 {
                    let out = viewModel.currentOutputEndpoint
                    let input = viewModel.currentInputEndpoint
                    output = out.flatMap { try? viewModel.backend.outputControls(on: $0.id) }
                    micMuted = input.flatMap { viewModel.backend.observedInputMute(on: $0.id) }
                    sampledOutputUID = out?.id
                    sampledInputUID = input?.id
                }
                cycle = (cycle + 1) % 4
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            }
        }
        .auralAsymmetricTransitionAnimation(isExpanded: isExpanded, reduceMotion: reduceMotion)
    }

    private var collapsedBar: some View {
        HStack(spacing: 8) {
            Button {
                onSetExpanded(!isExpanded)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.recordingStatus?.state == .recording ? "record.circle.fill" : viewModel.showMicrophoneActivity ? "mic.fill" : viewModel.readiness.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(viewModel.recordingStatus?.state == .recording ? Color.red : viewModel.showMicrophoneActivity ? Color.orange : AuralTokens.color(for: viewModel.readiness.state))
                    Text(collapsedStatusLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(minHeight: AuralTokens.controlMinHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(AuralPressableButtonStyle())
            .help("AuralDock status: \(collapsedStatusLabel)")
            .accessibilityLabel("AuralDock notch status: \(collapsedStatusLabel). Press to \(isExpanded ? "collapse" : "expand").")

            Spacer(minLength: 4)
            if let track = media.track, track.playing, viewModel.snapshot.mode != .bypassed {
                NotchPeakBars(peaks: peaks)
                    .frame(width: 44, height: 25)
                    .accessibilityHidden(true)
                Button {
                    Task { await media.send(.toggle) }
                } label: {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(minWidth: 24, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AuralPressableButtonStyle())
                .disabled(media.isBusy)
                .accessibilityLabel("Pause playback")
            }

            if let battery = viewModel.activeAirPodsBattery?.lowestEarbudPercent {
                Label("\(battery)%", systemImage: "battery.50percent")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(battery <= 20 ? Color.orange : Color.secondary)
                    .accessibilityLabel("Lowest reported headphone battery \(battery) percent")
                    .help("Lowest reported headphone battery; not charging case")
            }
            if viewModel.snapshot.mode == .bypassed {
                Button("Exit Bypass") {
                    viewModel.exitBypass()
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .controlSize(.mini)
            } else {
                Button {
                    viewModel.emergencyBypass()
                } label: {
                    Image(systemName: "bolt.slash.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .frame(minWidth: 24, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AuralPressableButtonStyle())
                .help("Emergency Bypass")
                .accessibilityLabel("Emergency bypass")
            }

            Button {
                onSetExpanded(!isExpanded)
            } label: {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 24, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .padding(.trailing, 4)
            .accessibilityLabel(isExpanded ? "Collapse notch panel" : "Expand notch panel")
        }
        .padding(.horizontal, 6)
    }

    private var collapsedStatusLabel: String {
        if viewModel.recordingStatus?.state == .recording && viewModel.showMicrophoneActivity { return "REC · MIC" }
        if viewModel.recordingStatus?.state == .recording { return "REC · Audio recording" }
        if viewModel.microphoneNoiseStatus?.capturesAudio == true { return "MIC · Noise suppression" }
        if viewModel.isRunningMicTest { return "MIC · Input test" }
        if viewModel.showMicrophoneActivity { return "MIC · Input active" }
        if viewModel.snapshot.mode == .bypassed { return "Bypass" }
        if viewModel.isInCallContext {
            return viewModel.activeMeetingAppLabel ?? "Meeting Mix"
        }
        if viewModel.readiness.state == .verified, let track = media.track, track.playing { return track.title }
        switch viewModel.readiness.state {
        case .verified: return "Ready"
        case .inferred: return "BT Risk"
        case .attention: return "Attention"
        case .paused: return "Paused"
        case .unknown: return "Unknown"
        }
    }
}

struct TransientHUDView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let message: TransientHUDMessage
    var style: VolumeHUDStyle = .tahoe

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: message.symbolName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text(message.title)
                .font(.system(size: 13, weight: .medium))
            if let value = message.valueText {
                Text(value)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background {
            if style == .classic {
                RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor))
            } else if reduceTransparency {
                Capsule().fill(Color(nsColor: .controlBackgroundColor))
            } else {
                Capsule().fill(.regularMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: style == .classic ? 12 : 30)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}
#endif
