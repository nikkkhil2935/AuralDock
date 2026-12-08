#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct ProfilesTabView: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var newProfileName = ""

    var body: some View {
        VStack(spacing: AuralTokens.spacingM) {
            if let preview = viewModel.activePreview {
                previewCard(preview)
            }

            if viewModel.canUndoProfile {
                AuralSurfaceCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Recent profile switch")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Undo restores previous routes if still owned by AuralDock.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Undo") {
                            viewModel.undoLastProfile()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    Text("Profiles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(viewModel.settings.profiles) { profile in
                        profileRow(profile)
                    }
                }
            }

            AuralSurfaceCard {
                HStack(spacing: AuralTokens.spacingS) {
                    TextField("New custom profile name", text: $newProfileName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    Button("Create Profile") {
                        let name = newProfileName
                        newProfileName = ""
                        viewModel.createProfile(name: name)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(newProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func previewCard(_ preview: ProfilePreview) -> some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                HStack {
                    Text("Preview: \(preview.profile.name)")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if let expires = viewModel.previewExpiresAt {
                        Text("Expires \(expires.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                if !preview.unavailableDirections.isEmpty {
                    let missing = preview.unavailableDirections.map(\.rawValue).joined(separator: ", ")
                    Text("Unavailable preferred endpoint for: \(missing). Edit the profile or connect the device before applying.")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                if preview.changes.isEmpty {
                    Text("No system default route changes are needed. Profile mixer and guard preferences will become active.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(preview.changes, id: \.direction) { change in
                        let fromName = change.fromUID.flatMap { uid in
                            viewModel.snapshot.inventory?.devices.first { $0.id == uid }?.name
                        } ?? "None"
                        let toName = viewModel.snapshot.inventory?.devices.first { $0.id == change.toUID }?.name ?? change.toUID
                        HStack(spacing: 6) {
                            Image(systemName: change.direction == .input ? "mic" : "speaker.wave.2")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accentColor)
                            Text("\(change.direction.rawValue.capitalized): \(fromName) → \(toName)")
                                .font(.system(size: 11))
                        }
                    }
                }

                HStack {
                    Button("Cancel") {
                        viewModel.cancelProfilePreview()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("Apply Profile") {
                        viewModel.confirmProfilePreview()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!preview.unavailableDirections.isEmpty)
                }
            }
        }
    }

    private func profileRow(_ profile: Profile) -> some View {
        let isActive = profile.id == viewModel.settings.activeProfileID
        let inputName = profile.inputUID.flatMap { uid in
            viewModel.snapshot.inventory?.devices.first { $0.id == uid }?.name
        }
        let outputName = profile.outputUID.flatMap { uid in
            viewModel.snapshot.inventory?.devices.first { $0.id == uid }?.name
        }

        return HStack(spacing: AuralTokens.spacingS) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.name)
                        .font(.system(size: 12, weight: .semibold))
                    if isActive {
                        Text("Active")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                    if profile.guardInput {
                        Text("Mic Guard")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text("In: \(inputName ?? "Unset") • Out: \(outputName ?? "Unset")")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !isActive {
                Button("Preview Profile") {
                    viewModel.previewProfile(profile.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(6)
        .background(
            isActive ? Color.accentColor.opacity(0.08) : Color.clear,
            in: RoundedRectangle(cornerRadius: AuralTokens.innerRadius, style: .continuous)
        )
    }
}

struct DiagnosticsTabView: View {
    @Bindable var viewModel: AuralDockViewModel
    let onOpenSettings: (SettingsSection) -> Void
    @State private var confirmClearIncidents = false

    var body: some View {
        VStack(spacing: AuralTokens.spacingM) {
            if viewModel.snapshot.storageNeedsAttention {
                AuralSurfaceCard {
                    Text("Local settings or incident storage reported a write error. Check disk permissions.")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
            }

            AuralSurfaceCard {
                VStack(alignment: .leading, spacing: AuralTokens.spacingS) {
                    HStack {
                        Text("Incident Log")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Button("Copy Report") {
                            if let data = try? viewModel.exportIncidentsJSON() {
                                IncidentExporter.copyToPasteboard(data: data)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button("Export JSON") {
                            if let data = try? viewModel.exportIncidentsJSON() {
                                IncidentExporter.saveWithPanel(data: data)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button("Clear History", role: .destructive) {
                            confirmClearIncidents = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(viewModel.incidents.isEmpty)
                    }

                    Text("Sanitized locally: timestamps, reason codes, outcomes, and transport categories only. No device names, UIDs, PIDs, or audio.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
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

            if viewModel.incidents.isEmpty {
                AuralSurfaceCard {
                    Text("No incidents recorded in the active retention window.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(viewModel.incidents.prefix(25)) { incident in
                    AuralSurfaceCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(DiagnosticsCopy.title(for: incident.code))
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                                Text(DiagnosticsCopy.resultLabel(for: incident.result))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            Text("\(incident.code.rawValue) • \(incident.at.formatted(date: .abbreviated, time: .shortened))")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if incident.observedTransport != nil || incident.targetTransport != nil {
                                let obs = incident.observedTransport?.displayName ?? "none"
                                let tgt = incident.targetTransport?.displayName ?? "none"
                                Text("Transport: \(obs) → \(tgt)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Button("Open Full Diagnostics Settings") {
                onOpenSettings(.diagnostics)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}
#endif
