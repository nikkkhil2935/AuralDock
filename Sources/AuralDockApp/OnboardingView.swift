#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct OnboardingView: View {
    @Bindable var viewModel: AuralDockViewModel
    let onClose: () -> Void

    @State private var step = 0
    @State private var selectedInputUID: String?
    @State private var selectedOutputUID: String?
    @State private var guardInput = true
    @State private var approvedFallbacks: Set<String> = []
    @State private var activateGuardNow = true

    private let totalSteps = 4

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
                    switch step {
                    case 0: welcomeStep
                    case 1: permissionsStep
                    case 2: devicesAndFallbacksStep
                    default: preflightCheckStep
                    }
                }
                .padding(AuralTokens.spacingXL)
            }
            Divider()
            footer
        }
        .frame(width: 540, height: 500)
        .onAppear {
            selectedInputUID = viewModel.snapshot.profile.inputUID ?? viewModel.snapshot.inventory?.routes.input
            selectedOutputUID = viewModel.snapshot.profile.outputUID ?? viewModel.snapshot.inventory?.routes.output
            approvedFallbacks = Set(
                viewModel.snapshot.profile.outputFallbacks
                    .filter(\.approvedForPrivateAudio)
                    .map(\.uid)
            )
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome to AuralDock")
                    .font(.system(size: 18, weight: .semibold))
                Text("Step \(step + 1) of \(totalSteps)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Skip for now") {
                viewModel.skipOnboarding()
                onClose()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
        }
        .padding(.horizontal, AuralTokens.spacingXL)
        .padding(.vertical, AuralTokens.spacingL)
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
            Text("Keep calls clear, routes safe, and per-app audio local.")
                .font(.system(size: 15, weight: .semibold))

            featureRow(
                symbol: "checkmark.shield",
                title: "Verified route guard",
                detail: "Protects your chosen microphone from Bluetooth call-mode takeovers while honoring manual switches."
            )
            featureRow(
                symbol: "lock.shield",
                title: "Private-audio fallback safety",
                detail: "Never sends private audio to built-in speakers unless you explicitly approve that output."
            )
            featureRow(
                symbol: "hand.raised",
                title: "Local-first privacy",
                detail: "No audio is recorded, stored, or uploaded. Incident exports exclude device names, UIDs, and PIDs."
            )
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
            Text("Just-in-time permissions")
                .font(.system(size: 15, weight: .semibold))
            Text("macOS asks for permissions only when you run a check or feature. Denying optional permissions leaves device monitoring usable.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            AuralSurfaceCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Microphone (Explicit Tests)")
                            .font(.system(size: 13, weight: .medium))
                        Text("Used only when you click Test Mic to measure transient input peak levels.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(viewModel.preflight.microphonePermission.rawValue.capitalized)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(viewModel.preflight.microphonePermission == .authorized ? .green : .orange)
                    Button("Settings") {
                        SystemSettingsOpener.openMicrophonePrivacy()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            AuralSurfaceCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Camera Preview (Optional)")
                            .font(.system(size: 13, weight: .medium))
                        Text("Enable only if you want a local camera thumbnail inside preflight.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { viewModel.preferences.cameraPreviewOptIn },
                        set: { enabled in viewModel.updatePreferences { $0.cameraPreviewOptIn = enabled } }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
        }
    }

    private var devicesAndFallbacksStep: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
            Text("Preferred Devices & Safe Fallbacks")
                .font(.system(size: 15, weight: .semibold))

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Picker("Preferred Microphone", selection: Binding(
                        get: { selectedInputUID ?? "" },
                        set: { selectedInputUID = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("None").tag("")
                        ForEach(viewModel.inputDevices) { device in
                            Text("\(device.name) (\(device.transport.displayName))").tag(device.id)
                        }
                    }

                    Toggle("Guard preferred microphone automatically", isOn: $guardInput)
                        .disabled(selectedInputUID == nil)

                    Picker("Preferred Output", selection: Binding(
                        get: { selectedOutputUID ?? "" },
                        set: { selectedOutputUID = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("None").tag("")
                        ForEach(viewModel.outputDevices) { device in
                            Text("\(device.name) (\(device.transport.displayName))").tag(device.id)
                        }
                    }
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Outputs approved for private audio fallback")
                        .font(.system(size: 12, weight: .semibold))
                    Text("If your headset disconnects mid-call, AuralDock will only fall back to outputs checked below.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    ForEach(viewModel.outputDevices) { device in
                        Toggle(isOn: Binding(
                            get: { approvedFallbacks.contains(device.id) },
                            set: { checked in
                                if checked { approvedFallbacks.insert(device.id) }
                                else { approvedFallbacks.remove(device.id) }
                            }
                        )) {
                            Text("\(device.name) (\(device.transport.displayName))")
                                .font(.system(size: 12))
                        }
                    }
                }
            }
        }
    }

    private var preflightCheckStep: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
            Text("First Call Ready Check")
                .font(.system(size: 15, weight: .semibold))
            Text("Run optional explicit checks on your chosen devices, then finish setup.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    HStack {
                        Button {
                            guard let uid = selectedInputUID ?? viewModel.currentInputEndpoint?.id else { return }
                            Task { await viewModel.runMicTest(on: uid) }
                        } label: {
                            Label(viewModel.isRunningMicTest ? "Listening…" : "Test Mic", systemImage: "mic.badge.plus")
                        }
                        .buttonStyle(.bordered)
                        .disabled((selectedInputUID ?? viewModel.currentInputEndpoint?.id) == nil || viewModel.isRunningMicTest)

                        Button {
                            guard let uid = selectedOutputUID ?? viewModel.currentOutputEndpoint?.id else { return }
                            Task { await viewModel.playTestTone(on: uid) }
                        } label: {
                            Label(viewModel.isRunningToneTest ? "Playing…" : "Test Speaker", systemImage: "speaker.wave.2.circle")
                        }
                        .buttonStyle(.bordered)
                        .disabled((selectedOutputUID ?? viewModel.currentOutputEndpoint?.id) == nil || viewModel.isRunningToneTest)
                    }

                    if let peak = viewModel.micTestPeak {
                        AuralLevelBar(level: peak, tint: peak > 0.02 ? .green : .orange)
                        Text("Measured transient peak: \(Int((peak * 100).rounded()))%")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    if let err = viewModel.lastError {
                        Text(err)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }
                }
            }

            Toggle("Activate route guard immediately after setup", isOn: $activateGuardNow)
                .font(.system(size: 13))
        }
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
        AuralSurfaceCard {
            HStack(alignment: .top, spacing: AuralTokens.spacingM) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            if step > 0 {
                Button("Back") {
                    step -= 1
                }
                .buttonStyle(.bordered)
            }
            Spacer()
            if step < totalSteps - 1 {
                Button("Continue") {
                    step += 1
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Finish Setup") {
                    viewModel.completeOnboarding(
                        preferredInputUID: selectedInputUID,
                        preferredOutputUID: selectedOutputUID,
                        guardInput: guardInput,
                        approvedOutputUIDs: approvedFallbacks,
                        activateGuardNow: activateGuardNow
                    )
                    onClose()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, AuralTokens.spacingXL)
        .padding(.vertical, AuralTokens.spacingL)
    }
}
#endif
