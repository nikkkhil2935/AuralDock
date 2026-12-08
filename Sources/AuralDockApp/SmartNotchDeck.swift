#if os(macOS)
import AppKit
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct SmartNotchDeck: View {
    @Bindable var viewModel: AuralDockViewModel
    let media: NotchMediaController
    let peaks: [Double]
    let output: OutputControls?
    let micMuted: Bool?
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                artwork
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(media.track?.title ?? "Audio control")
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    Text(media.track.map { $0.artist.isEmpty ? (media.provider?.title ?? "") : $0.artist } ?? "Your Mac, in tune")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(media.provider?.title ?? "AuralDock")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                NotchPeakBars(peaks: peaks)
                    .frame(width: 54, height: 27)
            }
            if media.track != nil {
                HStack(spacing: 24) {
                    Spacer()
                    command(.previous, symbol: "backward.end.fill", label: "Previous track")
                    command(.toggle, symbol: media.track?.playing == true ? "pause.fill" : "play.fill",
                            label: media.track?.playing == true ? "Pause" : "Play", prominent: true)
                    command(.next, symbol: "forward.end.fill", label: "Next track")
                    Spacer()
                }
            } else if viewModel.preferences.smartNotchMediaEnabled != true {
                Button("Enable Music and Spotify controls", action: onOpenSettings)
                    .buttonStyle(.bordered)
            } else {
                Text(media.hasUnavailablePlayer ? "Player access unavailable. Review Automation permission in System Settings, then re-enable media controls." : "Open Music or Spotify to see playback controls.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Label(viewModel.currentOutputEndpoint?.name ?? "No output", systemImage: "speaker.wave.2.fill")
                    .lineLimit(1)
                Spacer()
                Menu {
                    ForEach(viewModel.outputDevices) { device in
                        Button {
                            viewModel.selectDefault(device.id, for: .output)
                        } label: {
                            if viewModel.currentOutputEndpoint?.id == device.id {
                                Label(device.name, systemImage: "checkmark")
                            } else { Text(device.name) }
                        }
                    }
                } label: { Image(systemName: "chevron.up.chevron.down") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Switch audio output")
                .disabled(viewModel.outputDevices.isEmpty)
            }
            .font(.system(size: 12, weight: .medium))
            HStack(spacing: 10) {
                Button {
                    _ = viewModel.toggleDefaultOutputMute()
                } label: {
                    Image(systemName: output?.muted == true ? "speaker.slash.fill" : "speaker.fill")
                        .frame(minWidth: AuralTokens.controlMinHeight, minHeight: AuralTokens.controlMinHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AuralPressableButtonStyle())
                .disabled(output?.canSetMute != true || output?.muted == nil)
                .accessibilityLabel(output?.muted == true ? "Unmute output" : "Mute output")
                Slider(value: Binding(
                    get: { output?.volume ?? 0 },
                    set: { value in
                        if let uid = viewModel.currentOutputEndpoint?.id { _ = viewModel.setOutputVolume(value, on: uid) }
                    }
                ), in: 0...1)
                .disabled(output?.canSetVolume != true || output?.volume == nil)
                .modifier(ScrollAdjustment(enabled: output?.canSetVolume == true && output?.volume != nil) { delta in
                    if let uid = viewModel.currentOutputEndpoint?.id {
                        _ = viewModel.adjustOutputVolume(delta, on: uid)
                    }
                })
                .accessibilityLabel("Output volume")
                Text(output?.volume.flatMap { $0.isFinite ? $0 : nil }.map { "\(Int((min(1, max(0, $0)) * 100).rounded()))%" } ?? "N/A")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
            }
            if output?.usesManagedVolume == true {
                Text("Volume applies to managed apps only.").font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button {
                    if let id = viewModel.currentInputEndpoint?.id, let micMuted {
                        viewModel.setMicrophoneMute(!micMuted, on: id)
                    }
                } label: {
                    Image(systemName: micMuted == true ? "mic.slash.fill" : "mic.fill")
                        .foregroundStyle(micMuted == true ? Color.orange : Color.secondary)
                        .frame(minWidth: AuralTokens.controlMinHeight, minHeight: AuralTokens.controlMinHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(AuralPressableButtonStyle())
                .disabled(micMuted == nil || viewModel.currentInputEndpoint.map { viewModel.backend.microphoneControls(on: $0.id).canSetMute } != true)
                .accessibilityLabel(micMuted == true ? "Unmute selected microphone" : "Mute selected microphone")
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.currentInputEndpoint?.name ?? "No microphone").lineLimit(1)
                    Text(micLabel).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    ForEach(viewModel.inputDevices) { device in
                        Button {
                            viewModel.selectDefault(device.id, for: .input)
                        } label: {
                            if viewModel.currentInputEndpoint?.id == device.id {
                                Label(device.name, systemImage: "checkmark")
                            } else { Text(device.name) }
                        }
                    }
                } label: { Image(systemName: "chevron.up.chevron.down") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(viewModel.inputDevices.isEmpty)
                .accessibilityLabel("Switch microphone")
            }
            .font(.system(size: 12, weight: .medium))
            if peaks.isEmpty {
                Text("Live levels appear when an existing managed audio stream is active.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var micLabel: String {
        guard viewModel.currentInputEndpoint != nil else { return "Unavailable" }
        if viewModel.isRunningMicTest { return "AuralDock microphone test running" }
        if micMuted == true { return "Hardware muted" }
        if micMuted == false { return "Hardware unmuted · usage unknown" }
        return "Mute and usage status unavailable"
    }

    @ViewBuilder private var artwork: some View {
        if let data = media.artwork, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill()
        } else if viewModel.preferences.smartNotchOnlineArtwork == true,
                  let url = media.track?.trustedArtworkURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { fallbackArtwork }
            }
        } else { fallbackArtwork }
    }

    private var fallbackArtwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11).fill(Color.accentColor.opacity(0.16))
            Image(systemName: "music.note")
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(Color.accentColor)
        }
    }

    private func command(_ action: NotchMediaCommand, symbol: String, label: String, prominent: Bool = false) -> some View {
        Button {
            Task { await media.send(action) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 21 : 15, weight: .semibold))
                .frame(width: 38, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(AuralPressableButtonStyle())
        .disabled(media.isBusy)
        .accessibilityLabel(label)
        .help(label)
    }
}

struct NotchPeakBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let peaks: [Double]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<9, id: \.self) { index in
                let values = Array(peaks.suffix(9))
                let offset = index - (9 - values.count)
                let level = offset >= 0 ? values[offset] : 0
                Capsule()
                    .fill(peaks.isEmpty ? Color.secondary.opacity(0.25) : Color.accentColor)
                    .frame(width: 3, height: max(3, 25 * CGFloat(level)))
                    .animation(reduceMotion ? nil : AuralMotion.microEaseOut, value: level)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Managed audio level")
        .accessibilityValue(peaks.last.map { "\(Int($0 * 100)) percent" } ?? "Unavailable")
    }
}
#endif
