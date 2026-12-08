#if os(macOS)
import SwiftUI
import AuralDockPresentation

@MainActor
struct ApplicationUpdatesCard: View {
    @Bindable var viewModel: AuralDockViewModel
    private var unavailable: Bool { viewModel.updateStatus == .unavailable }
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 9) {
                Label("Application Updates", systemImage: "arrow.down.app").font(.headline)
                Text("Installed version: \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development") · build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown")")
                    .font(.caption)
                Toggle("Automatically check for updates", isOn: Binding(
                    get: { viewModel.preferences.automaticUpdateChecks == true },
                    set: { enabled in viewModel.updatePreferences { $0.automaticUpdateChecks = enabled } }
                )).disabled(unavailable)
                Picker("Release channel", selection: Binding(
                    get: { viewModel.preferences.updateChannel ?? .stable },
                    set: { channel in viewModel.updatePreferences { $0.updateChannel = channel } }
                )) {
                    Text("Stable").tag(UpdateChannel.stable)
                    Text("Stable + signed previews").tag(UpdateChannel.preview)
                }.disabled(unavailable || viewModel.updateStatus == .checking)
                Button("Check for Updates…") { viewModel.onCheckForUpdates?() }
                    .buttonStyle(.borderedProminent).disabled(viewModel.updateStatus != .ready)
                Text(statusText).font(.caption).foregroundStyle(unavailable ? Color.orange : Color.secondary)
                Text("Checks are opt-in. Installation requires your approval in Sparkle. Updates use signed release metadata and archives; unsigned development previews are excluded. Finish active audio work before updating. Installation may restart AuralDock and interrupt audio.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private var statusText: String {
        switch viewModel.updateStatus {
        case .unavailable: "Signed updater not configured in this build."
        case .ready: "Ready to check signed releases."
        case .busy: "Checks deferred while recording, processing microphone input or testing."
        case .checking: "Update session in progress."
        }
    }
}
#endif
