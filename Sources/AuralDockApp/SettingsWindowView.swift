#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct SettingsWindowView: View {
    @Bindable var viewModel: AuralDockViewModel
    let onApplyShortcuts: () -> Void
    let onApplyDockVisibility: () -> Void
    let onOpenOnboarding: () -> Void

    @State private var newExtraMeetingBundle = ""
    @State private var licenseInput = ""
    @State private var selectedProfileID: String = "work"
    @State private var selectedEQOutputUID: String = ""
    @State private var confirmClearIncidents = false

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: Binding(
                get: { viewModel.selectedSettingsSection },
                set: { viewModel.selectedSettingsSection = $0 ?? .general }
            )) { section in
                Label(section.title, systemImage: section.symbolName)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 220)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
                    if let error = viewModel.lastError {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(error)
                                .font(.system(size: 12))
                            Spacer()
                            Button("Dismiss") { viewModel.clearError() }
                                .buttonStyle(.borderless)
                        }
                        .padding(10)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }

                    detailBody
                }
                .padding(AuralTokens.spacingXL)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(viewModel.selectedSettingsSection.title)
        }
        .frame(minWidth: 700, minHeight: 500)
        .onAppear {
            selectedProfileID = viewModel.settings.activeProfileID
            selectedEQOutputUID = viewModel.currentOutputEndpoint?.id ?? viewModel.outputDevices.first?.id ?? ""
        }
    }

    @ViewBuilder
    private var detailBody: some View {
        switch viewModel.selectedSettingsSection {
        case .general: generalSection
        case .devices: devicesSection
        case .profiles: profilesSection
        case .mixer: mixerSection
        case .effects: effectsSection
        case .automation: automationSection
        case .notch: notchSection
        case .diagnostics: diagnosticsSection
        case .privacy: privacySection
        case .license: licenseSection
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Toggle("Launch AuralDock at login", isOn: Binding(
                        get: { LaunchAtLoginManager.isEnabled || viewModel.preferences.launchAtLoginRequested },
                        set: { enabled in
                            do {
                                try LaunchAtLoginManager.setEnabled(enabled)
                                viewModel.updatePreferences { $0.launchAtLoginRequested = enabled }
                            } catch {
                                viewModel.updatePreferences { $0.launchAtLoginRequested = enabled }
                            }
                        }
                    ))

                    Toggle("Show Dock icon while Settings window is open", isOn: Binding(
                        get: { viewModel.preferences.showDockIconWithSettings },
                        set: { enabled in
                            viewModel.updatePreferences { $0.showDockIconWithSettings = enabled }
                            onApplyDockVisibility()
                        }
                    ))

                    Toggle("Compact in-call banner when a meeting app is active", isOn: Binding(
                        get: { viewModel.preferences.compactInCallMode },
                        set: { enabled in viewModel.updatePreferences { $0.compactInCallMode = enabled } }
                    ))
                }
            }

            AuralSurfaceCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Setup Assistant")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Re-run onboarding to update preferred endpoints, permissions, or fallbacks.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Onboarding") {
                        onOpenOnboarding()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Text("Active Profile Routing Policy (\(viewModel.snapshot.profile.name))")
                        .font(.system(size: 13, weight: .semibold))

                    Picker("Preferred Input", selection: Binding(
                        get: { viewModel.snapshot.profile.inputUID ?? "" },
                        set: { viewModel.setPreferredEndpoint($0.isEmpty ? nil : $0, for: .input) }
                    )) {
                        Text("None").tag("")
                        ForEach(viewModel.inputDevices) { device in
                            Text(device.name).tag(device.id)
                        }
                    }

                    Toggle("Guard preferred microphone", isOn: Binding(
                        get: { viewModel.snapshot.profile.guardInput },
                        set: { viewModel.setInputGuardEnabled($0) }
                    ))

                    Picker("Preferred Output", selection: Binding(
                        get: { viewModel.snapshot.profile.outputUID ?? "" },
                        set: { viewModel.setPreferredEndpoint($0.isEmpty ? nil : $0, for: .output) }
                    )) {
                        Text("None").tag("")
                        ForEach(viewModel.outputDevices) { device in
                            Text(device.name).tag(device.id)
                        }
                    }
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Approved Private-Audio Output Fallbacks (Ordered)")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Only outputs approved here are used automatically if your primary output disconnects.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    if viewModel.snapshot.profile.outputFallbacks.isEmpty {
                        Text("No fallback outputs configured. Managed playback will pause on disconnect.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(viewModel.snapshot.profile.outputFallbacks.enumerated()), id: \.element.uid) { index, fallback in
                            let name = viewModel.outputDevices.first { $0.id == fallback.uid }?.name ?? fallback.uid
                            HStack {
                                Text("\(index + 1). \(name)")
                                    .font(.system(size: 12))
                                Spacer()
                                Toggle("Private Audio", isOn: Binding(
                                    get: { fallback.approvedForPrivateAudio },
                                    set: { _ in viewModel.togglePrivateAudioFallback(fallback.uid) }
                                ))
                                .controlSize(.small)
                                Button { viewModel.moveOutputFallback(uid: fallback.uid, direction: -1) } label: {
                                    Image(systemName: "arrow.up")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)
                                .accessibilityLabel("Move \(name) up")
                                Button { viewModel.moveOutputFallback(uid: fallback.uid, direction: 1) } label: {
                                    Image(systemName: "arrow.down")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == viewModel.snapshot.profile.outputFallbacks.count - 1)
                                .accessibilityLabel("Move \(name) down")
                                Button { viewModel.removeOutputFallback(fallback.uid) } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(name) fallback")
                            }
                        }
                    }

                    Menu("Add Fallback Output") {
                        ForEach(viewModel.outputDevices) { device in
                            if !viewModel.snapshot.profile.outputFallbacks.contains(where: { $0.uid == device.id }) {
                                Button(device.name) {
                                    viewModel.togglePrivateAudioFallback(device.id)
                                }
                            }
                        }
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                }
            }
        }
    }

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Configured Profiles")
                        .font(.system(size: 13, weight: .semibold))
                    ForEach(viewModel.settings.profiles) { profile in
                        HStack {
                            Text(profile.name)
                                .font(.system(size: 13, weight: profile.id == viewModel.settings.activeProfileID ? .semibold : .regular))
                            if profile.id == viewModel.settings.activeProfileID {
                                Text("Active")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                            Spacer()
                            if profile.id != viewModel.settings.activeProfileID {
                                Button("Preview & Switch") {
                                    viewModel.previewProfile(profile.id)
                                    viewModel.selectedPanelTab = .profiles
                                    viewModel.isPanelPresented = true
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button("Delete") {
                                    viewModel.deleteProfile(id: profile.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
    }

    private var mixerSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Meeting Apps & Tap Exclusions")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Known meeting apps trigger the in-call card. Ignored apps are never tapped by the per-app mixer.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    HStack {
                        TextField("Add meeting bundle ID (e.g. com.example.meet)", text: $newExtraMeetingBundle)
                            .textFieldStyle(.roundedBorder)
                        Button("Add") {
                            let cleaned = newExtraMeetingBundle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleaned.isEmpty else { return }
                            newExtraMeetingBundle = ""
                            viewModel.updatePreferences { $0.extraMeetingBundleIDs.insert(cleaned) }
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !viewModel.preferences.extraMeetingBundleIDs.isEmpty {
                        ForEach(viewModel.preferences.extraMeetingBundleIDs.sorted(), id: \.self) { bundle in
                            HStack {
                                Text(bundle).font(.system(size: 12, design: .monospaced))
                                Spacer()
                                Button("Remove") {
                                    viewModel.updatePreferences { $0.extraMeetingBundleIDs.remove(bundle) }
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Ignored Apps")
                        .font(.system(size: 13, weight: .semibold))
                    if viewModel.preferences.ignoredBundleIDs.isEmpty {
                        Text("No ignored apps.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.preferences.ignoredBundleIDs.sorted(), id: \.self) { bundle in
                            HStack {
                                Text(AudioAppCatalog.displayName(for: bundle))
                                Text("(\(bundle))").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                                Spacer()
                                Button("Allow") {
                                    viewModel.toggleIgnoredApp(bundle)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
    }

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            if !viewModel.outputDevices.isEmpty {
                Picker("Output Device", selection: $selectedEQOutputUID) {
                    ForEach(viewModel.outputDevices) { device in
                        Text(device.name).tag(device.id)
                    }
                }
                .pickerStyle(.menu)

                if let device = viewModel.outputDevices.first(where: { $0.id == selectedEQOutputUID }) ?? viewModel.currentOutputEndpoint {
                    EqualizerCardView(viewModel: viewModel, outputUID: device.id, deviceName: device.name)
                }
            } else {
                AuralSurfaceCard {
                    Text("Connect an output device to configure its 5-band equalizer.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var automationSection: some View {
        let conflicts = viewModel.preferences.shortcutConflicts()
        return VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    HStack {
                        Text("Global Keyboard Shortcuts")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("Reset Defaults") {
                            viewModel.updatePreferences { $0.shortcutBindings = ShortcutBinding.defaults }
                            onApplyShortcuts()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    ForEach(ShortcutAction.allCases) { action in
                        let binding = viewModel.preferences.shortcutBindings[action] ?? ShortcutBinding.defaults[action]!
                        let hasConflict = conflicts.contains(action)
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(action.title)
                                    .font(.system(size: 12, weight: .medium))
                                if hasConflict {
                                    Text("Conflicts with another shortcut")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            TextField("Key", text: Binding(
                                get: { binding.key },
                                set: { nextKey in
                                    let trimmed = String(nextKey.uppercased().prefix(1))
                                    guard !trimmed.isEmpty else { return }
                                    viewModel.updatePreferences { prefs in
                                        var updated = binding
                                        updated.key = trimmed
                                        prefs.shortcutBindings[action] = updated
                                    }
                                    onApplyShortcuts()
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 44)
                            Text(binding.displayLabel)
                                .font(.system(size: 11, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Automation URL Scheme (auraldock://)")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Trigger actions from Raycast, Alfred, Shortcuts, or Terminal:")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Group {
                        Text("• auraldock://preflight")
                        Text("• auraldock://bypass   |   auraldock://bypass/exit")
                        Text("• auraldock://profile/focus")
                        Text("• auraldock://meeting/toggle")
                        Text("• auraldock://mix/com.spotify.client/35")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var notchSection: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                Toggle("Show AuralDock Notch panel on displays with a camera housing", isOn: Binding(
                    get: { viewModel.preferences.notchEnabled },
                    set: { enabled in viewModel.updatePreferences { $0.notchEnabled = enabled } }
                ))

                Toggle("Expand notch panel on hover (with debounce)", isOn: Binding(
                    get: { viewModel.preferences.notchHoverToExpand },
                    set: { enabled in viewModel.updatePreferences { $0.notchHoverToExpand = enabled } }
                ))
                .disabled(!viewModel.preferences.notchEnabled)

                Toggle("Auto-hide collapsed notch pill when idle", isOn: Binding(
                    get: { viewModel.preferences.notchAutoHideWhenIdle },
                    set: { enabled in viewModel.updatePreferences { $0.notchAutoHideWhenIdle = enabled } }
                ))
                .disabled(!viewModel.preferences.notchEnabled)

                Toggle("Show brief transient HUD on volume, device, or profile changes", isOn: Binding(
                    get: { viewModel.preferences.transientHUDEnabled },
                    set: { enabled in viewModel.updatePreferences { $0.transientHUDEnabled = enabled } }
                ))

                Toggle("Quiet notifications (suppress non-critical alerts)", isOn: Binding(
                    get: { viewModel.preferences.quietNotifications },
                    set: { enabled in viewModel.updatePreferences { $0.quietNotifications = enabled } }
                ))
            }
        }
    }

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Stepper(
                        "Incident retention: \(viewModel.settings.incidentRetentionDays) days",
                        value: Binding(
                            get: { viewModel.settings.incidentRetentionDays },
                            set: { viewModel.setIncidentRetentionDays($0) }
                        ),
                        in: 0...90
                    )

                    HStack {
                        Button("Copy Sanitized Report") {
                            if let data = try? viewModel.exportIncidentsJSON() {
                                IncidentExporter.copyToPasteboard(data: data)
                            }
                        }
                        .buttonStyle(.bordered)

                        Button("Export JSON File") {
                            if let data = try? viewModel.exportIncidentsJSON() {
                                IncidentExporter.saveWithPanel(data: data)
                            }
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Button("Clear History", role: .destructive) {
                            confirmClearIncidents = true
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.incidents.isEmpty)
                    }
                }
            }
            .confirmationDialog(
                "Clear incident history?",
                isPresented: $confirmClearIncidents,
                titleVisibility: .visible
            ) {
                Button("Clear History", role: .destructive) {
                    viewModel.clearIncidents()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes all \(viewModel.incidents.count) recorded incident summaries from this Mac and cannot be undone.")
            }
        }
    }

    private var privacySection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Text("Local-First Privacy Guarantees")
                        .font(.system(size: 13, weight: .semibold))
                    Text("• No microphone or system audio is ever recorded, saved to disk, or transmitted.")
                        .font(.system(size: 12))
                    Text("• Incident logs store only timestamps, reason codes, outcomes, and transport categories.")
                        .font(.system(size: 12))
                    Text("• Microphone permission is used solely when you click Test Mic.")
                        .font(.system(size: 12))
                    Text("• Audio Capture permission applies only when the process-tap mixer is enabled.")
                        .font(.system(size: 12))

                    HStack {
                        Button("Microphone Privacy") { SystemSettingsOpener.openMicrophonePrivacy() }
                        Button("Audio Capture Privacy") { SystemSettingsOpener.openAudioCapturePrivacy() }
                        Button("Camera Privacy") { SystemSettingsOpener.openCameraPrivacy() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var licenseSection: some View {
        let status = viewModel.preferences.licenseStatus()
        return VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AuralDock License ($29 one-time)")
                                .font(.system(size: 14, weight: .semibold))
                            Text(status.label)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    Text("Offline-capable validation. Emergency bypass and active call audio are never interrupted by license checks.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    if case .licensed = status {
                        Button("Deactivate This Mac") {
                            viewModel.deactivateLicense()
                        }
                        .buttonStyle(.bordered)
                    } else {
                        HStack {
                            TextField("AURAL-XXXX-XXXX-XXXX", text: $licenseInput)
                                .textFieldStyle(.roundedBorder)
                            Button("Activate") {
                                if viewModel.activateLicenseKey(licenseInput) {
                                    licenseInput = ""
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
    }
}
#endif
