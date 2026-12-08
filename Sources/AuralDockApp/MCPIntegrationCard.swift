#if os(macOS)
import SwiftUI
import AuralDockPresentation

@MainActor
struct MCPIntegrationCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Local MCP Integration", isOn: Binding(
                    get: { viewModel.preferences.mcpIntegrationEnabled == true },
                    set: { value in viewModel.updatePreferences {
                        $0.mcpIntegrationEnabled = value
                        if !value { $0.mcpAllowChanges = false }
                    } }
                )).font(.system(size: 13, weight: .semibold))
                Text("Opt-in same-user export of app volume, device names, profile names and observed mixer health for local AI clients. No audio samples or remote listener.")
                    .font(.caption).foregroundStyle(.secondary)
                if viewModel.preferences.mcpIntegrationEnabled == true {
                    Toggle("Allow AI clients to request audio changes", isOn: Binding(
                        get: { viewModel.preferences.mcpAllowChanges == true },
                        set: { value in viewModel.updatePreferences { $0.mcpAllowChanges = value } }
                    ))
                    Text("Read-only by default. Each change requires native confirmation and the client must explicitly enable write tools. Profile activation still requires its preview. Sender identity cannot be verified. Device and app names may be sent to your AI provider by the client.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}
#endif
