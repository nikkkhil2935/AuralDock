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
    @State private var launchAtLoginError: String?
    @State private var launchAtLoginEnabled = false
    @State private var selectedProfileID: String = "work"
    @State private var selectedEQOutputUID: String = ""
    @State private var confirmClearIncidents = false
    @State private var pendingDeleteProfile: Profile?

    var body: some View {
        NavigationSplitView {
            List(viewModel.availableSettingsSections, selection: Binding(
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
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            ApplicationUpdatesCard(viewModel: viewModel)
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Picker("Theme", selection: Binding(
                        get: { viewModel.preferences.appearance ?? .system },
                        set: { choice in viewModel.updatePreferences { $0.appearance = choice } }
                    )) {
                        ForEach(AppearanceChoice.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Picker("Popup Size", selection: Binding(
                        get: { viewModel.preferences.popupDensity ?? .comfortable },
                        set: { choice in viewModel.updatePreferences { $0.popupDensity = choice } }
                    )) {
                        ForEach(PopupDensity.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Picker("Menu Bar Icon", selection: Binding(
                        get: { viewModel.preferences.statusIcon ?? .automatic },
                        set: { choice in viewModel.updatePreferences { $0.statusIcon = choice } }
                    )) {
                        ForEach(StatusIconChoice.allCases, id: \.self) {
                            Text($0 == .automatic ? "Default" : $0.rawValue.capitalized).tag($0)
                        }
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.wave.2")
                        Capsule().fill(Color.accentColor).frame(width: 68, height: 4)
                        Text("65%").monospacedDigit()
                    }
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, (viewModel.preferences.popupDensity == .compact ? 5 :
                                            viewModel.preferences.popupDensity == .spacious ? 13 : 9))
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel("Popup density preview")
                }
            }
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Toggle("Launch AuralDock at login", isOn: Binding(
                        get: { launchAtLoginEnabled },
                        set: { enabled in
                            launchAtLoginError = nil
                            do {
                                try LaunchAtLoginManager.setEnabled(enabled)
                                launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
                                launchAtLoginError = launchAtLoginEnabled == enabled
                                    ? nil : "Review AuralDock under System Settings → General → Login Items."
                            } catch {
                                launchAtLoginError = error.localizedDescription
                            }
                        }
                    ))
                    .onAppear { launchAtLoginEnabled = LaunchAtLoginManager.isEnabled }
                    if let launchAtLoginError {
                        Text(launchAtLoginError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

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
                        Text("Setup & Tour")
                            .font(.system(size: 13, weight: .semibold))
                        Text("See where to check your audio, switch devices, and change your fallback choices.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Setup & Tour") {
                        onOpenOnboarding()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            VirtualDevicesCard(viewModel: viewModel)
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Text("Active Profile Routing Policy (\(viewModel.snapshot.profile.name))")
                        .font(.system(size: 13, weight: .semibold))
                    Toggle("Prefer ranked outputs on connect", isOn: Binding(
                        get: { viewModel.snapshot.profile.automaticallyPreferOutputs == true },
                        set: { viewModel.toggleAutomaticOutputPriority($0) }
                    ))
                    DisclosureGroup("Show or hide devices") {
                        ForEach(viewModel.snapshot.inventory?.devices ?? []) { device in
                            Toggle(device.name, isOn: Binding(
                                get: { !(viewModel.preferences.hiddenDevices ?? []).contains(device.id) },
                                set: { visible in
                                    viewModel.updatePreferences { preferences in
                                        var hidden = preferences.hiddenDevices ?? []
                                        if visible { hidden.remove(device.id) } else { hidden.insert(device.id) }
                                        preferences.hiddenDevices = hidden
                                    }
                                }
                            ))
                        }
                    }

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
                        Text("No fallback outputs approved. macOS can still change the output for unmanaged audio.")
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

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("System Alert Volume")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Adjust macOS notification and sound effects volume independently of main output.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    HStack {
                        Slider(
                            value: Binding(
                                get: { viewModel.alertVolume ?? 0.75 },
                                set: { viewModel.setAlertVolume($0) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.small)
                        .modifier(ScrollAdjustment(enabled: true) { delta in
                            viewModel.adjustAlertVolume(delta)
                        })
                        .accessibilityLabel("macOS alert volume")
                        Text("\(Int(((viewModel.alertVolume ?? 0.75) * 100).rounded()))%")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            PresetTransferCard(viewModel: viewModel)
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
                                Button("Delete", role: .destructive) {
                                    pendingDeleteProfile = profile
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .confirmationDialog(
                "Delete profile \"\(pendingDeleteProfile?.name ?? "")\"?",
                isPresented: Binding(
                    get: { pendingDeleteProfile != nil },
                    set: { if !$0 { pendingDeleteProfile = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Profile", role: .destructive) {
                    if let profile = pendingDeleteProfile {
                        viewModel.deleteProfile(id: profile.id)
                    }
                    pendingDeleteProfile = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingDeleteProfile = nil
                }
            } message: {
                Text("Saved device preferences and mix levels for this profile will be removed.")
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
            MicrophoneNoiseControls(viewModel: viewModel)
            VoiceClaritySettings(viewModel: viewModel)
            PresetTransferCard(viewModel: viewModel, equalizersOnly: true)
            ListeningHistoryCard(viewModel: viewModel)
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
                    Text("Connect an output device to configure its graphic or 31-band parametric equalizer.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var automationSection: some View {
        let conflicts = viewModel.preferences.shortcutConflicts()
        return VStack(alignment: .leading, spacing: AuralTokens.spacingL) {
            ContextProfileSettings(viewModel: viewModel)
            AudioDuckingSettings(viewModel: viewModel)
            AudioSleepTimerSettings(viewModel: viewModel)
            AutomaticMeetingSettings(viewModel: viewModel)
            RaycastIntegrationCard(viewModel: viewModel)
            MCPIntegrationCard(viewModel: viewModel)
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Toggle("Allow Audio Control Links", isOn: Binding(
                        get: { viewModel.preferences.allowAudioControlLinks == true },
                        set: { enabled in viewModel.updatePreferences { $0.allowAudioControlLinks = enabled } }
                    ))
                    Text("Enable this only if you use shortcuts or scripts that change audio through AuralDock links.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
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

                    Picker("Volume Step", selection: Binding(
                        get: { viewModel.preferences.volumeStep ?? .normal },
                        set: { step in viewModel.updatePreferences { $0.volumeStep = step } }
                    )) {
                        ForEach(VolumeStep.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Use F10–F12 for output volume", isOn: Binding(
                        get: { viewModel.preferences.handleMediaKeys == true },
                        set: { enabled in viewModel.updatePreferences { $0.handleMediaKeys = enabled } }
                    ))
                    if viewModel.preferences.handleMediaKeys == true {
                        Text("Allow AuralDock in System Settings → Privacy & Security → Accessibility.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Picker("Volume HUD", selection: Binding(
                        get: { viewModel.preferences.volumeHUDStyle ?? .tahoe },
                        set: { style in viewModel.updatePreferences { $0.volumeHUDStyle = style } }
                    )) {
                        ForEach(VolumeHUDStyle.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    ForEach(viewModel.availableShortcutActions) { action in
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

                Toggle("Show AirPods battery readings", isOn: Binding(
                    get: { viewModel.preferences.airPodsBatteryEnabled == true },
                    set: { enabled in viewModel.updatePreferences { $0.airPodsBatteryEnabled = enabled } }
                ))
                Text("Connected-device battery readings are refreshed locally. Detailed levels and charging state may be unavailable.")
                    .font(.caption).foregroundStyle(.secondary)

                Toggle("Show Music and Spotify playback controls", isOn: Binding(
                    get: { viewModel.preferences.smartNotchMediaEnabled == true },
                    set: { enabled in viewModel.updatePreferences { $0.smartNotchMediaEnabled = enabled } }
                ))
                .disabled(!viewModel.preferences.notchEnabled)
                Text("Optional: macOS may ask for Automation permission. Only running supported players are queried; no audio is captured for media controls.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Download Spotify cover artwork", isOn: Binding(
                    get: { viewModel.preferences.smartNotchOnlineArtwork == true },
                    set: { enabled in viewModel.updatePreferences { $0.smartNotchOnlineArtwork = enabled } }
                ))
                .disabled(!viewModel.preferences.notchEnabled || viewModel.preferences.smartNotchMediaEnabled != true)
                Text("Music artwork is read locally. Spotify cover downloads contact its image CDN and are off by default.")
                    .font(.caption).foregroundStyle(.secondary)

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
            EngineHealthCard(viewModel: viewModel)
            AudioConflictCard(viewModel: viewModel)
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
            MicrophoneActivityCard(viewModel: viewModel)
            AudioUsageStatisticsCard(viewModel: viewModel)
            AuralSurfaceCard {
                RecordingLibraryControls(viewModel: viewModel)
            }
            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingM) {
                    Text("Local-First Privacy Guarantees")
                        .font(.system(size: 13, weight: .semibold))
                    Text("• Microphone samples are never saved. Application playback is saved locally only when you explicitly start recording; no audio is uploaded.")
                        .font(.system(size: 12))
                    Text("• Incident logs store only timestamps, reason codes, outcomes, and transport categories.")
                        .font(.system(size: 12))
                    Text("• Microphone access requires an explicit test or noise suppression start. Processed input is forwarded only to your chosen virtual device; receiving apps may record or transmit it.")
                        .font(.system(size: 12))
                    if viewModel.mixerAvailable {
                        Text("• Audio Capture permission applies when you enable mixing for an app.")
                            .font(.system(size: 12))
                    }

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

}
#endif
