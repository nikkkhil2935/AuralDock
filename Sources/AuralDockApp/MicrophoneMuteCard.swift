#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct MicrophoneMuteCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Microphone privacy", systemImage: "mic.slash").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button("Mute connected inputs") { viewModel.muteAllConnectedMicrophones() }
                        .buttonStyle(.bordered).controlSize(.small)
                }
                ForEach((viewModel.snapshot.inventory?.devices ?? []).filter { $0.supports(.input) }) { device in
                    let control = viewModel.backend.microphoneControls(on: device.id)
                    HStack {
                        Text(device.name).font(.caption).lineLimit(1)
                        Spacer()
                        if let muted = control.muted, control.canSetMute {
                            Button(muted ? "Unmute" : "Mute") { viewModel.setMicrophoneMute(!muted, on: device.id) }
                                .buttonStyle(.bordered).controlSize(.small)
                        } else {
                            Text(control.muted == true ? "Muted (read-only)" : "Mute unavailable")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                if let report = viewModel.microphoneMuteReport {
                    Text("Last mute request: \(report.muted.count) verified · \(report.unsupported.count) unsupported · \(report.failed.count) failed")
                        .font(.caption2).foregroundStyle(report.allVerified ? Color.secondary : Color.orange)
                }
                Text("Hardware mute only. Apps may use another input; newly connected or unsupported microphones are not guaranteed muted.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
#endif
