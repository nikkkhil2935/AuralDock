#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct MainPanelView: View {
    @Bindable var viewModel: AuralDockViewModel
    let isNotchHosted: Bool
    let onOpenSettings: (SettingsSection) -> Void
    let onClose: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RecordingStatusBanner(viewModel: viewModel)
            MicrophoneNoiseBanner(viewModel: viewModel)
            panelHeader
                .padding(.horizontal, AuralTokens.spacingL)
                .padding(.top, AuralTokens.spacingM)
                .padding(.bottom, AuralTokens.spacingS)

            if let error = viewModel.lastError {
                errorBanner(error)
                    .padding(.horizontal, AuralTokens.spacingL)
                    .padding(.bottom, AuralTokens.spacingS)
            }

            if let toast = viewModel.toast {
                toastBanner(toast)
                    .padding(.horizontal, AuralTokens.spacingL)
                    .padding(.bottom, AuralTokens.spacingS)
            }

            tabBar
                .padding(.horizontal, AuralTokens.spacingL)
                .padding(.bottom, AuralTokens.spacingS)

            Divider()

            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: AuralTokens.spacingM) {
                        switch viewModel.selectedPanelTab {
                        case .overview:
                            OverviewTabView(viewModel: viewModel, onOpenSettings: onOpenSettings)
                        case .devices:
                            DevicesTabView(viewModel: viewModel)
                        case .mixer:
                            MixerTabView(viewModel: viewModel) { id in reader.scrollTo(id, anchor: .center) }
                        case .profiles:
                            ProfilesTabView(viewModel: viewModel)
                        case .diagnostics:
                            DiagnosticsTabView(viewModel: viewModel, onOpenSettings: onOpenSettings)
                        }
                    }
                    .padding(AuralTokens.spacingL)
                }
            }
            .frame(maxHeight: isNotchHosted ? 460 : 520)

            Divider()

            panelFooter
                .padding(.horizontal, AuralTokens.spacingL)
                .padding(.vertical, AuralTokens.spacingS)
        }
        .frame(width: isNotchHosted ? AuralTokens.notchExpandedWidth : popupWidth)
        .onExitCommand(perform: onClose)
    }

    private var popupWidth: CGFloat {
        switch viewModel.preferences.popupDensity ?? .comfortable {
        case .compact: 330
        case .comfortable: AuralTokens.popoverWidth
        case .spacious: 428
        }
    }

    private var panelHeader: some View {
        HStack(spacing: AuralTokens.spacingS) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(AuralTokens.color(for: viewModel.readiness.state).opacity(0.16))
                    .frame(width: 28, height: 28)
                Image(systemName: viewModel.readiness.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AuralTokens.color(for: viewModel.readiness.state))
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("AuralDock")
                        .font(.system(size: 14, weight: .semibold))
                    Text(viewModel.snapshot.profile.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                Text(viewModel.readiness.headline)
                    .font(.system(size: 11))
                    .foregroundStyle(AuralTokens.color(for: viewModel.readiness.state))
            }

            Spacer()

            Button {
                if viewModel.snapshot.mode == .bypassed {
                    viewModel.exitBypass()
                } else {
                    viewModel.emergencyBypass()
                }
            } label: {
                Label(
                    viewModel.snapshot.mode == .bypassed ? "Exit Bypass" : "Bypass",
                    systemImage: viewModel.snapshot.mode == .bypassed ? "arrow.uturn.backward.circle" : "bolt.slash.fill"
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(viewModel.snapshot.mode == .bypassed ? .orange : .primary)
            }
            .buttonStyle(.bordered)
            .tint(viewModel.snapshot.mode == .bypassed ? .orange : .secondary)
            .controlSize(.small)
            .help("Immediately release all managed taps and return audio to macOS")
            .accessibilityLabel(viewModel.snapshot.mode == .bypassed ? "Exit emergency bypass" : "Emergency bypass")

            Button {
                onOpenSettings(.general)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .frame(minWidth: AuralTokens.controlMinHeight, minHeight: AuralTokens.controlMinHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Open AuralDock Settings")
            .accessibilityLabel("Open settings")
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(viewModel.availablePanelTabs) { tab in
                let selected = viewModel.selectedPanelTab == tab
                Button {
                    viewModel.selectedPanelTab = tab
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 12))
                        Text(tab.title)
                            .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .padding(.vertical, 4)
                    .background(
                        selected ? Color.accentColor.opacity(0.16) : Color.clear,
                        in: RoundedRectangle(cornerRadius: AuralTokens.innerRadius, style: .continuous)
                    )
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(AuralPressableButtonStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: AuralTokens.spacingS) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.system(size: 13))
            Text(message)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                viewModel.clearError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
                    .frame(minWidth: 24, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss error")
        }
        .padding(AuralTokens.spacingS)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func toastBanner(_ toast: ToastFeedback) -> some View {
        HStack(spacing: AuralTokens.spacingS) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Color.accentColor)
                .font(.system(size: 12))
            VStack(alignment: .leading, spacing: 1) {
                Text(toast.title)
                    .font(.system(size: 12, weight: .medium))
                if let detail = toast.detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if toast.allowsProfileUndo && viewModel.canUndoProfile {
                Button("Undo") {
                    viewModel.undoLastProfile()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            Button {
                viewModel.dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .frame(minWidth: 24, minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss notice")
        }
        .padding(AuralTokens.spacingS)
        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var panelFooter: some View {
        HStack(spacing: AuralTokens.spacingS) {
            if let last = viewModel.incidents.first {
                Button {
                    viewModel.selectedPanelTab = .diagnostics
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11))
                        Text(DiagnosticsCopy.title(for: last.code))
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } else {
                Text("Local-first • Recording is opt-in")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Quit") {
                onQuit()
            }
            .font(.system(size: 11))
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
            .accessibilityLabel("Quit AuralDock")
        }
    }
}

struct OverviewTabView: View {
    @Bindable var viewModel: AuralDockViewModel
    let onOpenSettings: (SettingsSection) -> Void
    @State private var showCameraPreview = false

    var body: some View {
        VStack(spacing: AuralTokens.spacingM) {
            statusCard

            if viewModel.isInCallContext && viewModel.preferences.compactInCallMode {
                inCallCard
            }

            ForEach(viewModel.readiness.banners) { banner in
                diagnosticBannerCard(banner)
            }

            endpointsCard
            protectionsCard
            preflightTestsCard
        }
    }

    private var statusCard: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack(alignment: .center) {
                    AuralStatusBadge(
                        symbolName: viewModel.readiness.symbolName,
                        label: viewModel.readiness.isVerified ? "Verified" : (viewModel.readiness.isInferred ? "Inferred" : viewModel.readiness.headline),
                        tint: AuralTokens.color(for: viewModel.readiness.state)
                    )
                    Spacer()
                    if let verifiedAt = viewModel.snapshot.lastVerifiedAt {
                        Text("Checked \(verifiedAt.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Text(viewModel.readiness.explanation)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)

                if let disclosure = viewModel.readiness.bypassDisclosure {
                    Text(disclosure)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !viewModel.readiness.checkedSignals.isEmpty {
                    DisclosureGroup("Checked signals (\(viewModel.readiness.checkedSignals.count))") {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(viewModel.readiness.checkedSignals, id: \.self) { signal in
                                Text("• \(signal)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .font(.system(size: 11, weight: .medium))
                }
            }
        }
    }

    private var inCallCard: some View {
        AuralSurfaceCard {
            HStack(spacing: AuralTokens.spacingS) {
                Image(systemName: "phone.connection.fill")
                    .foregroundStyle(.green)
                    .font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.activeMeetingAppLabel ?? "Meeting app audio")
                        .font(.system(size: 13, weight: .semibold))
                    Text(viewModel.snapshot.meetingMode ? "Meeting Mix is on" : "Meeting app audio detected")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.mixerAvailable {
                    Toggle("", isOn: Binding(
                        get: { viewModel.snapshot.meetingMode },
                        set: { viewModel.setMeetingMode($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel("Meeting Mix")
                }
            }
        }
    }

    private func diagnosticBannerCard(_ banner: DiagnosticBanner) -> some View {
        AuralSurfaceCard {
            HStack(alignment: .top, spacing: AuralTokens.spacingS) {
                Image(systemName: banner.isInferred ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(AuralTokens.color(for: banner.code))
                    .font(.system(size: 14))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(banner.title)
                            .font(.system(size: 12, weight: .semibold))
                        Text(banner.isInferred ? "Inferred" : "Observed")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                    Text(banner.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let fix = banner.fixAction, let label = banner.fixButtonTitle {
                        Button(label) {
                            viewModel.applyDiagnosticFix(fix)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    private var endpointsCard: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                endpointPickerRow(
                    title: "Microphone",
                    direction: .input,
                    current: viewModel.currentInputEndpoint,
                    options: viewModel.inputDevices
                )

                endpointPickerRow(
                    title: "Output",
                    direction: .output,
                    current: viewModel.currentOutputEndpoint,
                    options: viewModel.outputDevices
                )

                if let controls = viewModel.outputControls,
                   let output = viewModel.currentOutputEndpoint,
                   controls.canSetVolume {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Master volume")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let vol = controls.volume {
                                Text("\(Int((vol * 100).rounded()))%")
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            if controls.canSetMute {
                                Button {
                                    viewModel.setOutputMute(!(controls.muted ?? false), on: output.id)
                                } label: {
                                    Image(systemName: (controls.muted ?? false) ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 11))
                                        .frame(minWidth: 24, minHeight: 24)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel((controls.muted ?? false) ? "Unmute output" : "Mute output")
                            }
                        }
                        Slider(
                            value: Binding(
                                get: { controls.volume ?? 0.5 },
                                set: { viewModel.setOutputVolume($0, on: output.id) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.small)
                        .modifier(ScrollAdjustment(enabled: true) { delta in
                            viewModel.adjustOutputVolume(delta, on: output.id)
                        })
                        .accessibilityLabel("Master output volume")
                    }
                }
            }
        }
    }

    private func endpointPickerRow(
        title: String,
        direction: Direction,
        current: Endpoint?,
        options: [Endpoint]
    ) -> some View {
        HStack(spacing: AuralTokens.spacingS) {
            Image(systemName: current?.transport.symbolName(for: direction) ?? "questionmark.circle")
                .font(.system(size: 14))
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(current?.name ?? "Unavailable")
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .help(current?.name ?? "Unavailable")
            }

            Spacer()

            Menu {
                ForEach(options) { device in
                    Button {
                        viewModel.selectDefault(device.id, for: direction)
                    } label: {
                        HStack {
                            Text("\(device.name) (\(device.transport.displayName))")
                            if device.id == current?.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text("Switch")
                    .font(.system(size: 11, weight: .medium))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
        }
    }

    private var protectionsCard: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                Text("Protections")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                Toggle(isOn: Binding(
                    get: { viewModel.snapshot.profile.guardInput },
                    set: { viewModel.setInputGuardEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Preferred Microphone Guard")
                            .font(.system(size: 12, weight: .medium))
                        Text("Restore chosen mic if macOS or Bluetooth switches it.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: AuralTokens.spacingS) {
                    if viewModel.snapshot.mode == .active {
                        Menu("Pause Guard") {
                            ForEach(PauseDurationPreset.allCases) { preset in
                                Button(preset.title) {
                                    viewModel.pause(preset: preset)
                                }
                            }
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                    } else if viewModel.snapshot.mode != .bypassed {
                        Button("Resume Guard") {
                            viewModel.resumeGuard()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button("Fallback Rules") {
                        onOpenSettings(.devices)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var preflightTestsCard: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack {
                    Text("Call Ready Checks")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh") {
                        viewModel.refreshNow()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
                }

                HStack(spacing: AuralTokens.spacingS) {
                    Button {
                        guard let uid = viewModel.currentInputEndpoint?.id else { return }
                        Task { await viewModel.runMicTest(on: uid) }
                    } label: {
                        Label(
                            viewModel.isRunningMicTest ? "Listening…" : "Test Mic",
                            systemImage: "mic.badge.plus"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.currentInputEndpoint == nil || viewModel.isRunningMicTest || viewModel.isRunningToneTest || viewModel.snapshot.mode == .bypassed)

                    Button {
                        guard let uid = viewModel.currentOutputEndpoint?.id else { return }
                        Task { await viewModel.playTestTone(on: uid) }
                    } label: {
                        Label(
                            viewModel.isRunningToneTest ? "Playing…" : "Test Speaker",
                            systemImage: "speaker.wave.2.circle"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.currentOutputEndpoint == nil || viewModel.isRunningMicTest || viewModel.isRunningToneTest || viewModel.snapshot.mode == .bypassed)

                    if viewModel.preferences.cameraPreviewOptIn {
                        Button {
                            showCameraPreview.toggle()
                        } label: {
                            Image(systemName: showCameraPreview ? "video.fill" : "video")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Toggle local camera preview thumbnail")
                        .accessibilityLabel("Toggle camera preview")
                    }
                }

                if let peak = viewModel.micTestPeak {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(peak > 0.02 ? "Mic signal detected" : "Very low or silent mic peak")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(peak > 0.02 ? .green : .orange)
                            Spacer()
                            Text("\(Int((peak * 100).rounded()))% peak")
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        AuralLevelBar(level: peak, tint: peak > 0.02 ? .green : .orange)
                    }
                }

                if let toneAt = viewModel.toneTestCheckedAt {
                    Text("Test tone rendered cleanly at \(toneAt.formatted(date: .omitted, time: .shortened)).")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if showCameraPreview && viewModel.preferences.cameraPreviewOptIn {
                    CameraPreviewView()
                        .frame(height: 112)
                        .onDisappear { showCameraPreview = false }
                }
            }
        }
    }
}
#endif
