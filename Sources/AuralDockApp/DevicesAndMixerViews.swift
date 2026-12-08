#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct DevicesTabView: View {
    @Bindable var viewModel: AuralDockViewModel

    var body: some View {
        VStack(spacing: AuralTokens.spacingM) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("Filter devices by name or transport", text: $viewModel.deviceSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !viewModel.deviceSearchQuery.isEmpty {
                    Button {
                        viewModel.deviceSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Output Devices")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if viewModel.outputDevices.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(viewModel.deviceSearchQuery.isEmpty
                                ? "No output devices detected."
                                : "No output devices match \"\(viewModel.deviceSearchQuery)\".")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            if !viewModel.deviceSearchQuery.isEmpty {
                                Button("Clear filter") {
                                    viewModel.deviceSearchQuery = ""
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    } else {
                        ForEach(viewModel.outputDevices) { device in
                            outputDeviceRow(device)
                        }
                    }
                }
            }

            if let selectedUID = viewModel.selectedControlOutputUID,
               let selectedDevice = viewModel.outputDevices.first(where: { $0.id == selectedUID }) ?? viewModel.currentOutputEndpoint {
                outputHardwareControlsCard(device: selectedDevice)
                EqualizerCardView(viewModel: viewModel, outputUID: selectedDevice.id, deviceName: selectedDevice.name)
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Input Devices")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if viewModel.inputDevices.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(viewModel.deviceSearchQuery.isEmpty
                                ? "No input devices detected."
                                : "No input devices match \"\(viewModel.deviceSearchQuery)\".")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            if !viewModel.deviceSearchQuery.isEmpty {
                                Button("Clear filter") {
                                    viewModel.deviceSearchQuery = ""
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    } else {
                        ForEach(viewModel.inputDevices) { device in
                            inputDeviceRow(device)
                        }
                    }
                }
            }
        }
    }

    private func outputDeviceRow(_ device: Endpoint) -> some View {
        let isDefault = viewModel.snapshot.inventory?.routes.output == device.id
        let isFavorite = viewModel.settings.favoriteOutputs.contains(device.id)
        let isApprovedFallback = viewModel.snapshot.profile.outputFallbacks.contains {
            $0.uid == device.id && $0.approvedForPrivateAudio
        }
        let isSelected = viewModel.selectedControlOutputUID == device.id

        return HStack(spacing: AuralTokens.spacingS) {
            Button {
                viewModel.selectControlOutput(device.id)
            } label: {
                HStack(spacing: AuralTokens.spacingS) {
                    Image(systemName: device.transport.symbolName(for: .output))
                        .foregroundStyle(isDefault ? Color.accentColor : .secondary)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(device.name)
                                .font(.system(size: 12, weight: isDefault ? .semibold : .regular))
                                .lineLimit(1)
                            if isDefault {
                                Text("Default")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                        }
                        Text("\(device.transport.displayName) • \(device.outputChannels) ch")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                viewModel.togglePrivateAudioFallback(device.id)
            } label: {
                Image(systemName: isApprovedFallback ? "lock.open.fill" : "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(isApprovedFallback ? .green : .secondary)
                    .frame(minWidth: 24, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(isApprovedFallback ? "Approved for private-audio fallback" : "Approve for private-audio fallback")
            .accessibilityLabel(isApprovedFallback ? "Revoke private audio fallback for \(device.name)" : "Approve \(device.name) for private audio fallback")

            Button {
                viewModel.toggleFavoriteOutput(device.id)
            } label: {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.system(size: 11))
                    .foregroundStyle(isFavorite ? .yellow : .secondary)
                    .frame(minWidth: 24, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Favorite output")
            .accessibilityLabel(isFavorite ? "Remove \(device.name) from favorites" : "Favorite \(device.name)")

            if !isDefault {
                Button("Use") {
                    viewModel.selectDefault(device.id, for: .output)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityLabel("Set \(device.name) as default output")
            }
        }
        .padding(6)
        .background(
            isSelected ? Color.accentColor.opacity(0.1) : Color.clear,
            in: RoundedRectangle(cornerRadius: AuralTokens.innerRadius, style: .continuous)
        )
    }

    private func inputDeviceRow(_ device: Endpoint) -> some View {
        let isDefault = viewModel.snapshot.inventory?.routes.input == device.id
        let isPreferred = viewModel.snapshot.profile.inputUID == device.id

        return HStack(spacing: AuralTokens.spacingS) {
            Image(systemName: device.transport.symbolName(for: .input))
                .foregroundStyle(isDefault ? Color.accentColor : .secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(device.name)
                        .font(.system(size: 12, weight: isDefault ? .semibold : .regular))
                        .lineLimit(1)
                    if isDefault {
                        Text("Default")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                    if isPreferred {
                        Text("Guarded")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text("\(device.transport.displayName) • \(device.inputChannels) ch")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(isPreferred ? "Preferred" : "Guard") {
                viewModel.setInputGuardEnabled(true, preferredInputUID: device.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            if !isDefault {
                Button("Use") {
                    viewModel.selectDefault(device.id, for: .input)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(6)
    }

    private func outputHardwareControlsCard(device: Endpoint) -> some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack {
                    Text("Hardware Controls • \(device.name)")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        viewModel.reloadOutputControls()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("Re-read hardware controls")
                }

                if let error = viewModel.outputControlsError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if let controls = viewModel.outputControls {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Volume")
                                .font(.system(size: 11))
                                .frame(width: 54, alignment: .leading)
                            if controls.canSetVolume {
                                Slider(
                                    value: Binding(
                                        get: { controls.volume ?? 0.5 },
                                        set: { viewModel.setOutputVolume($0, on: device.id) }
                                    ),
                                    in: 0...1
                                )
                                .controlSize(.small)
                                Text(controls.volume.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .frame(width: 38, alignment: .trailing)
                            } else {
                                Text("Hardware volume is not adjustable on this endpoint.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack {
                            Text("Balance")
                                .font(.system(size: 11))
                                .frame(width: 54, alignment: .leading)
                            if controls.canSetBalance {
                                Slider(
                                    value: Binding(
                                        get: { controls.balance ?? 0.5 },
                                        set: { viewModel.setOutputBalance($0, on: device.id) }
                                    ),
                                    in: 0...1
                                )
                                .controlSize(.small)
                                Text(controls.balance.map { String(format: "%.2f", $0) } ?? "—")
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .frame(width: 38, alignment: .trailing)
                            } else {
                                Text("Balance control unavailable.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack {
                            Text("Mute")
                                .font(.system(size: 11))
                                .frame(width: 54, alignment: .leading)
                            if controls.canSetMute {
                                Toggle(
                                    (controls.muted ?? false) ? "Muted" : "Active",
                                    isOn: Binding(
                                        get: { controls.muted ?? false },
                                        set: { viewModel.setOutputMute($0, on: device.id) }
                                    )
                                )
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            } else {
                                Text("Hardware mute unsupported.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct EqualizerCardView: View {
    @Bindable var viewModel: AuralDockViewModel
    let outputUID: String
    let deviceName: String

    var body: some View {
        let eq = viewModel.equalizer(for: outputUID)
        let activePreset = EQPreset.matchingPreset(for: eq)

        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("5-Band Output EQ")
                            .font(.system(size: 12, weight: .semibold))
                        Text(deviceName)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Menu(activePreset?.name ?? "Custom") {
                        ForEach(EQPreset.builtIn) { preset in
                            Button(preset.name) {
                                viewModel.applyEQPreset(preset, for: outputUID)
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)

                    Toggle("Bypass", isOn: Binding(
                        get: { eq.bypassed },
                        set: { nextBypass in
                            var updated = eq
                            updated.bypassed = nextBypass
                            viewModel.setEqualizer(updated, for: outputUID)
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                VStack(spacing: 6) {
                    ForEach(0..<5, id: \.self) { index in
                        let gain = eq.bandGains.indices.contains(index) ? eq.bandGains[index] : 0
                        HStack(spacing: 8) {
                            Text(EQPreset.bandLabels[index])
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .leading)

                            Slider(
                                value: Binding(
                                    get: { gain },
                                    set: { newValue in
                                        var updated = eq
                                        if updated.bandGains.count == 5 {
                                            updated.bandGains[index] = newValue.rounded()
                                            updated.bypassed = false
                                            viewModel.setEqualizer(updated, for: outputUID)
                                        }
                                    }
                                ),
                                in: -12...12,
                                step: 1
                            )
                            .controlSize(.small)
                            .disabled(eq.bypassed)
                            .accessibilityLabel("\(EQPreset.bandLabels[index]) band gain")

                            Text(String(format: "%+.0f dB", gain))
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(eq.bypassed ? .secondary : .primary)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }
}

struct MixerTabView: View {
    @Bindable var viewModel: AuralDockViewModel

    var body: some View {
        VStack(spacing: AuralTokens.spacingM) {
            if !viewModel.mixerAvailable {
                AuralSurfaceCard {
                    HStack(alignment: .top, spacing: AuralTokens.spacingS) {
                        Image(systemName: "wrench.and.screwdriver")
                            .foregroundStyle(.orange)
                            .font(.system(size: 14))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Experimental Tap Mixer Gated")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Per-app process taps stay disabled until physical Apple silicon hardware checks pass. You can still pin apps, configure mix levels, and set Meeting Mix caps in your profile.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Toggle(isOn: Binding(
                        get: { viewModel.snapshot.meetingMode },
                        set: { viewModel.setMeetingMode($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Meeting Mix")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Cap configured media apps while preserving manual slider changes.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    HStack {
                        Text("Managed ceiling")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { viewModel.snapshot.profile.managedGainCeiling },
                                set: { viewModel.setManagedGainCeiling($0) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.small)
                        Text("\(Int((viewModel.snapshot.profile.managedGainCeiling * 100).rounded()))%")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }

            if viewModel.mixerRows.isEmpty {
                AuralSurfaceCard {
                    VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                        Text("No active or pinned audio apps")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Start playback in another app or refresh to discover active audio streams.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Button("Refresh Processes") {
                            viewModel.refreshNow()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else {
                ForEach(viewModel.mixerRows) { row in
                    mixerAppRow(row)
                }
            }
        }
    }

    private func mixerAppRow(_ row: MixerProcessRow) -> some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack(spacing: AuralTokens.spacingS) {
                    if let icon = AppIconResolver.icon(for: row.bundleID) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "app.dashed")
                            .frame(width: 20, height: 20)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(row.displayName)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            Text(row.category.label)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                            if let health = row.health {
                                Text(health.rawValue)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(health == .failed ? .red : .green)
                            }
                        }
                        Text(row.bundleID ?? "Unknown bundle identifier — cannot persist settings")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    if let bundleID = row.bundleID {
                        Button {
                            viewModel.togglePinnedApp(bundleID)
                        } label: {
                            Image(systemName: row.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 11))
                                .foregroundStyle(row.isPinned ? Color.accentColor : .secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(row.isPinned ? "Unpin app" : "Pin app in mixer")

                        Button {
                            viewModel.toggleIgnoredApp(bundleID)
                        } label: {
                            Image(systemName: row.isIgnored ? "nosign" : "ear")
                                .font(.system(size: 11))
                                .foregroundStyle(row.isIgnored ? .orange : .secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(row.isIgnored ? "Ignored from tapping (click to allow)" : "Ignore app in mixer")
                    }
                }

                if let bundleID = row.bundleID {
                    HStack(spacing: AuralTokens.spacingS) {
                        Button {
                            viewModel.setAppMuted(!row.mix.muted, for: bundleID)
                        } label: {
                            Image(systemName: row.mix.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(row.mix.muted ? .red : .primary)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .accessibilityLabel(row.mix.muted ? "Unmute \(row.displayName)" : "Mute \(row.displayName)")

                        Slider(
                            value: Binding(
                                get: { row.mix.gain },
                                set: { viewModel.setAppGain($0, for: bundleID) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.small)

                        Text("\(Int((row.mix.gain * 100).rounded()))%")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }

                    HStack(spacing: AuralTokens.spacingS) {
                        Menu {
                            Button("Follow System Default") {
                                viewModel.setAppOutput(nil, for: bundleID)
                            }
                            ForEach(viewModel.outputDevices) { device in
                                Button(device.name) {
                                    viewModel.setAppOutput(device.id, for: bundleID)
                                }
                            }
                        } label: {
                            let routeName = row.mix.outputUID.flatMap { uid in
                                viewModel.outputDevices.first { $0.id == uid }?.name
                            } ?? "System Default"
                            Label(routeName, systemImage: "arrow.triangle.branch")
                                .font(.system(size: 11))
                                .lineLimit(1)
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.mini)

                        Spacer()

                        if row.isArmed {
                            Button("Release Tap") {
                                viewModel.disableMixing(for: bundleID)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        } else {
                            Button("Enable Mix") {
                                viewModel.enableMixing(for: bundleID)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .disabled(!row.canArm)
                        }
                    }

                    if row.category != .meeting {
                        HStack {
                            Text("Meeting cap")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Slider(
                                value: Binding(
                                    get: { row.meetingLevel ?? 1.0 },
                                    set: { viewModel.setMeetingLevel($0 >= 0.99 ? nil : $0, for: bundleID) }
                                ),
                                in: 0...1
                            )
                            .controlSize(.mini)
                            Text(row.meetingLevel.map { "\(Int(($0 * 100).rounded()))%" } ?? "Off")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .frame(width: 32, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }
}
#endif
