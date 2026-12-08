#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct VirtualDevicesCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("AuralDock Virtual Audio", systemImage: "cable.connector").font(.headline)
                row("Virtual Microphone", uid: VirtualDevicePolicy.microphoneUID)
                row("Virtual Cable", uid: VirtualDevicePolicy.cableUID)
                Text("Separate 48 kHz stereo loopback devices. Select Virtual Microphone in your meeting app after explicitly starting noise suppression. Route managed playback to Virtual Cable only when a receiving app needs it.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Never use either bus as system speakers. Other local apps may read or write a loopback. Detection is based on device UID and format shape, not signature verification.")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Driver must be installed separately from a verified signed build. Driver installation is not performed by AuralDock.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func row(_ title: String, uid: String) -> some View {
        let endpoint = viewModel.snapshot.inventory?.devices.first { $0.id == uid }
        let detected = endpoint.map { VirtualDevicePolicy.isCompatible($0, uid: uid) } ?? false
        return HStack {
            Text(title).font(.caption.weight(.semibold))
            Spacer()
            Text(detected ? "Detected" : endpoint == nil ? "Not detected" : "Incompatible")
                .font(.caption).foregroundStyle(detected ? Color.secondary : Color.orange)
        }
    }
}
#endif
