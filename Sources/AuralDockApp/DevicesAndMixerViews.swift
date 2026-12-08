#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AuralDockCore
import AuralDockPresentation

struct DevicesTabView: View {
    @Bindable var viewModel: AuralDockViewModel
    private enum DeviceGroup: Hashable { case output, input }
    @FocusState private var focusedGroup: DeviceGroup?

    var body: some View {
        VStack(spacing: AuralTokens.spacingM) {
            MicrophoneMuteCard(viewModel: viewModel)
            MicrophoneActivityCard(viewModel: viewModel)
            VirtualDevicesCard(viewModel: viewModel)
            MicrophoneNoiseControls(viewModel: viewModel)
            AirPodsBatteryCard(viewModel: viewModel)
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
                    HStack {
                        Text("Output Devices")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        PairedBluetoothButton()
                    }
                    .focusable()
                    .focused($focusedGroup, equals: .output)
                    .onKeyPress(.tab, phases: .down) { press in
                        guard !press.modifiers.contains(.shift) else { return .ignored }
                        focusedGroup = .input
                        return .handled
                    }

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
                        .focusable()
                        .focused($focusedGroup, equals: .input)
                        .onKeyPress(.tab, phases: .down) { press in
                            guard !press.modifiers.contains(.shift) else { return .ignored }
                            focusedGroup = .output
                            return .handled
                        }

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
                                .help(device.name)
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
            DeviceInfoButton(viewModel: viewModel, device: device, direction: .output)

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
                        .help(device.name)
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
            DeviceInfoButton(viewModel: viewModel, device: device, direction: .input)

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
                    Text("Output Controls • \(device.name)")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        viewModel.reloadOutputControls()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                            .frame(minWidth: 24, minHeight: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help("Re-read hardware controls")
                    .accessibilityLabel("Refresh hardware controls")
                }

                if let error = viewModel.outputControlsError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else if let controls = viewModel.outputControls {
                    if controls.usesManagedVolume {
                        Text("Software volume changes managed apps on this output.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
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
                                .modifier(ScrollAdjustment(enabled: true) { delta in
                                    viewModel.adjustOutputVolume(delta, on: device.id)
                                })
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
                                .modifier(ScrollAdjustment(enabled: true) { delta in
                                    let current = controls.balance ?? 0.5
                                    let step = (viewModel.preferences.volumeStep ?? .normal).amount * delta
                                    viewModel.setOutputBalance(current + step, on: device.id)
                                })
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

private struct DeviceInfoButton: View {
    @Bindable var viewModel: AuralDockViewModel
    let device: Endpoint
    let direction: Direction
    @State private var isOpen = false
    @State private var details: DeviceInspection?
    @State private var errorMessage: String?

    var body: some View {
        Button {
            readDetails { try viewModel.backend.inspectDevice(device.id, direction: direction) }
            isOpen = true
        } label: {
            Image(systemName: "info.circle")
                .frame(minWidth: 24, minHeight: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help("Inspect \(device.name) details")
        .accessibilityLabel("Details for \(device.name)")
        .popover(isPresented: $isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                Text(device.name).font(.headline)
                LabeledContent("Transport", value: device.transport.displayName)
                Button("Copy Device UID") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(device.id, forType: .string)
                }
                if let details {
                    if details.hogPID != nil {
                        Label("Another app has exclusive control of this device.", systemImage: "lock.fill")
                    }
                    if let current = details.sampleRate {
                        Picker("Sample Rate", selection: Binding(
                            get: { current },
                            set: { rate in readDetails {
                                try viewModel.backend.setSampleRate(rate, on: device.id, direction: direction)
                            } }
                        )) {
                            ForEach(Set(details.supportedRates + [current]).sorted(), id: \.self) { rate in
                                Text("\(rate.formatted()) Hz").tag(rate)
                            }
                        }
                        .disabled(!details.canSetSampleRate)
                    }
                    if direction == .input {
                        if let inputGain = details.inputGain {
                            Slider(value: Binding(
                                get: { inputGain },
                                set: { gain in readDetails { try viewModel.backend.setInputGain(gain, on: device.id) } }
                            ), in: 0...1) { Text("Input Gain") }
                            .disabled(!details.canSetInputGain)
                        }
                        Button(viewModel.isRunningMicTest ? "Measuring…" : "Check Input Level") {
                            Task { await viewModel.runMicTest(on: device.id) }
                        }
                        .disabled(viewModel.isRunningMicTest || viewModel.isRunningToneTest)
                        if let peak = viewModel.micTestPeak {
                            AuralLevelBar(level: peak, tint: .accentColor)
                        }
                    } else if viewModel.mixerAvailable {
                        Toggle("Use managed software volume", isOn: Binding(
                            get: { viewModel.snapshot.profile.softwareOutputLevels?[device.id] != nil },
                            set: { viewModel.setManagedSoftwareVolume($0, for: device.id) }
                        ))
                        Text("Applies to managed apps using this as their primary output.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
            }
            .frame(width: 300)
            .padding(14)
        }
    }

    private func readDetails(_ read: () throws -> DeviceInspection) {
        do {
            details = try read()
            errorMessage = nil
        } catch {
            errorMessage = DiagnosticsCopy.message(for: error)
        }
    }
}

struct EqualizerCardView: View {
    @Bindable var viewModel: AuralDockViewModel
    let outputUID: String
    let deviceName: String
    var bundleID: String? = nil
    @State private var importing = false
    @State private var browsingProfiles = false
    @State private var naming = false
    @State private var savedName = ""
    @State private var renamedPreset: UUID?
    @State private var importError: String?

    var body: some View {
        let eq = viewModel.equalizer(for: outputUID, bundleID: bundleID)
        let gains = eq.graphicGains
        let activePreset = eq.parametricEnabled == true ? nil : EQPreset.matchingPreset(for: eq)

        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(eq.parametricEnabled == true ? (bundleID == nil ? "31-Band Output EQ" : "31-Band App EQ") : (bundleID == nil ? "10-Band Output EQ" : "10-Band App EQ"))
                            .font(.system(size: 12, weight: .semibold))
                        Text(deviceName)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Menu(eq.parametricEnabled == true ? "Parametric" : activePreset?.name ?? "Custom") {
                        ForEach(EQPreset.categories, id: \.self) { category in
                            Menu(category) {
                                ForEach(EQPreset.builtIn.filter { $0.category == category }) { preset in
                                    Button(preset.name) {
                                        var next = eq
                                        next.bandGains = preset.equalizer.bandGains
                                        next.bypassed = preset.equalizer.bypassed
                                        next.parametricEnabled = false
                                        viewModel.setEqualizer(next, for: outputUID, bundleID: bundleID)
                                    }
                                }
                            }
                        }
                        ForEach(viewModel.settings.savedEqualizers ?? []) { preset in
                            Menu(preset.name) {
                                Button("Apply") {
                                    viewModel.setEqualizer(preset.equalizer, for: outputUID, bundleID: bundleID)
                                }
                                Button("Rename") {
                                    renamedPreset = preset.id
                                    savedName = preset.name
                                    naming = true
                                }
                                Button("Delete", role: .destructive) { viewModel.deleteEqualizer(preset.id) }
                            }
                        }
                        Divider()
                        Button("Save Current EQ…") {
                            renamedPreset = nil
                            savedName = ""
                            naming = true
                        }
                        Button("Import Parametric EQ…") { importing = true }
                        Button("Search AutoEQ Profiles…") { browsingProfiles = true }
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)

                    Toggle("Bypass", isOn: Binding(
                        get: { eq.bypassed },
                        set: { nextBypass in
                            var updated = eq
                            updated.bypassed = nextBypass
                            viewModel.setEqualizer(updated, for: outputUID, bundleID: bundleID)
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                ParametricEQControls(viewModel: viewModel, outputUID: outputUID, bundleID: bundleID)
                if eq.parametricEnabled != true {
                VStack(spacing: 6) {
                    ForEach(gains.indices, id: \.self) { index in
                        let gain = gains[index]
                        HStack(spacing: 8) {
                            Text(EQPreset.bandLabels[index])
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .leading)

                            Slider(
                                value: Binding(
                                    get: { gain },
                                    set: { setBand(index, to: $0) }
                                ),
                                in: -12...12,
                                step: 1
                            )
                            .controlSize(.small)
                            .disabled(eq.bypassed)
                            .modifier(ScrollAdjustment(enabled: !eq.bypassed) { delta in
                                let current = viewModel.equalizer(for: outputUID, bundleID: bundleID).graphicGains[index]
                                setBand(index, to: current + delta)
                            })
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
                if let importError { Text(importError).font(.footnote).foregroundStyle(.red) }
                if let bundleID {
                    Toggle("Low-volume loudness compensation", isOn: Binding(
                        get: { viewModel.snapshot.profile.appMixes[bundleID]?.loudnessCompensation == true },
                        set: { viewModel.setAppLoudnessCompensation($0, for: bundleID) }
                    ))
                    .font(.footnote)
                    .help("Uses ISO 226:2023 contours and estimates loudness from the volume controls.")
                }
            }
        }
        .alert("Name EQ Preset", isPresented: $naming) {
            TextField("Preset name", text: $savedName)
            Button("Save") {
                if let renamedPreset { viewModel.renameEqualizer(renamedPreset, to: savedName) }
                else { viewModel.saveEqualizer(eq, named: savedName) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText]) { result in
            do {
                importError = nil
                let url = try result.get()
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let data = try file.read(upToCount: 65_537) ?? Data()
                viewModel.importHeadphoneCorrection(data, for: outputUID, bundleID: bundleID)
                importError = viewModel.lastError
            } catch { importError = error.localizedDescription }
        }
        .sheet(isPresented: $browsingProfiles) {
            AutoEQBrowser { correction in
                viewModel.applyHeadphoneCorrection(correction, for: outputUID, bundleID: bundleID)
            }
        }
    }

    private func setBand(_ index: Int, to value: Double) {
        var updated = viewModel.equalizer(for: outputUID, bundleID: bundleID)
        updated.bandGains = updated.graphicGains
        updated.bandGains[index] = min(12, max(-12, value.rounded()))
        viewModel.setEqualizer(updated, for: outputUID, bundleID: bundleID)
    }
}

struct MixerTabView: View {
    @Bindable var viewModel: AuralDockViewModel
    var scrollTo: (String) -> Void = { _ in }
    @State private var equalizerAppID: String?
    @FocusState private var focusedRow: String?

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
                        .modifier(ScrollAdjustment(enabled: true) { delta in
                            let step = (viewModel.preferences.volumeStep ?? .normal).amount * delta
                            viewModel.setManagedGainCeiling(viewModel.snapshot.profile.managedGainCeiling + step)
                        })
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
                        .id(row.id)
                        .focusable()
                        .focused($focusedRow, equals: row.id)
                        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, "m", "M", .return, .space],
                                    phases: [.down, .repeat]) { press in
                            handleKey(press, row: row)
                        }
                }
            }
        }
    }

    private func handleKey(_ press: KeyPress, row: MixerProcessRow) -> KeyPress.Result {
        if press.key == .upArrow || press.key == .downArrow {
            let rows = viewModel.mixerRows
            guard let index = rows.firstIndex(where: { $0.id == row.id }) else { return .ignored }
            let next = index + (press.key == .upArrow ? -1 : 1)
            if rows.indices.contains(next) {
                focusedRow = rows[next].id
                scrollTo(rows[next].id)
            }
            return .handled
        }
        guard let bundleID = row.bundleID, !row.isIgnored else { return .ignored }
        if press.key == .leftArrow || press.key == .rightArrow {
            let steps: Double = press.modifiers.contains(.shift) ? 2 : 1
            viewModel.adjustAppVolume(press.key == .leftArrow ? -steps : steps, for: bundleID)
        } else if press.phase == .down {
            if press.characters.lowercased() == "m" {
                viewModel.setAppMuted(!row.mix.muted, for: bundleID)
            } else if row.isArmed {
                viewModel.disableMixing(for: bundleID)
            } else {
                viewModel.enableMixing(for: bundleID)
            }
        }
        return .handled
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
                                .help(row.displayName)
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
                                .frame(minWidth: 24, minHeight: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .help(row.isPinned ? "Unpin app" : "Pin app in mixer")
                        .accessibilityLabel(row.isPinned ? "Unpin \(row.displayName)" : "Pin \(row.displayName)")

                        Button {
                            viewModel.toggleIgnoredApp(bundleID)
                        } label: {
                            Image(systemName: row.isIgnored ? "nosign" : "ear")
                                .font(.system(size: 11))
                                .foregroundStyle(row.isIgnored ? .orange : .secondary)
                                .frame(minWidth: 24, minHeight: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .help(row.isIgnored ? "Ignored from tapping (click to allow)" : "Ignore app in mixer")
                        .accessibilityLabel(row.isIgnored ? "Allow mixing for \(row.displayName)" : "Ignore \(row.displayName) in mixer")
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
                        .modifier(ScrollAdjustment(enabled: !row.isIgnored) { delta in
                            viewModel.adjustAppVolume(delta, for: bundleID)
                        })

                        Text("\(Int((row.mix.gain * 100).rounded()))%")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }

                    HStack(spacing: AuralTokens.spacingS) {
                        Picker("Boost", selection: Binding(
                            get: { row.mix.boost ?? .normal },
                            set: { viewModel.setAppBoost($0, for: bundleID) }
                        )) {
                            ForEach(GainBoost.allCases, id: \.self) { boost in
                                Text("\(boost.rawValue)×").tag(boost)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.mini)
                        .accessibilityLabel("Gain boost for \(row.displayName)")
                        Menu {
                            Button("Follow System Default") {
                                viewModel.setAppOutput(nil, for: bundleID)
                            }
                            ForEach(viewModel.outputDevices) { device in
                                Button(device.name) {
                                    viewModel.setAppOutput(device.id, for: bundleID)
                                }
                            }
                            Menu("Also Play On") {
                                ForEach(viewModel.outputDevices) { device in
                                    let primary = row.mix.outputUID ?? viewModel.snapshot.inventory?.routes.output
                                    Toggle(device.name, isOn: Binding(
                                        get: { row.mix.additionalOutputUIDs?.contains(device.id) == true },
                                        set: { _ in viewModel.toggleAdditionalAppOutput(device.id, for: bundleID) }
                                    ))
                                    .disabled(primary == device.id)
                                }
                            }
                        } label: {
                            let routeName = row.mix.outputUID.flatMap { uid in
                                viewModel.outputDevices.first { $0.id == uid }?.name
                            } ?? (row.mix.outputUID == nil ? "System Default" : "Output unavailable")
                            Label(routeName, systemImage: "arrow.triangle.branch")
                                .font(.system(size: 11))
                                .lineLimit(1)
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.mini)
                        Button("EQ") { equalizerAppID = bundleID }
                            .controlSize(.mini)
                            .popover(isPresented: Binding(
                                get: { equalizerAppID == bundleID },
                                set: { if !$0 { equalizerAppID = nil } }
                            )) {
                                EqualizerCardView(viewModel: viewModel, outputUID: row.mix.outputUID ?? "",
                                                  deviceName: row.displayName, bundleID: bundleID)
                                    .frame(width: 352)
                                    .padding(12)
                            }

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

                    if !(row.mix.additionalOutputUIDs ?? []).isEmpty {
                        Toggle("Experimental mixed-rate routing", isOn: Binding(
                            get: { row.mix.experimentalMixedRates == true },
                            set: { viewModel.setExperimentalMixedRates($0, for: bundleID) }
                        )).font(.caption)
                        Text("Uses Core Audio aggregate-device synchronization if the OS negotiates one common callback format. Hardware rates may change during aggregate negotiation. Unsupported routes are stopped or rejected. Actual output alignment is not guaranteed.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    VoiceClarityControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    NormalizationControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    SpatialSimulationControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    BassEnhancementControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    StereoBalanceControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    MonoAudioControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    ListeningLimitControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    AudioSleepTimerControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    AudioDelayControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
                    PlaybackRecordingControls(viewModel: viewModel, bundleID: bundleID, appName: row.displayName)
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
                            .modifier(ScrollAdjustment(enabled: true) { delta in
                                let current = row.meetingLevel ?? 1.0
                                let step = (viewModel.preferences.volumeStep ?? .normal).amount * delta
                                let next = min(1, max(0, current + step))
                                viewModel.setMeetingLevel(next >= 0.99 ? nil : next, for: bundleID)
                            })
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
