#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct StereoBalanceControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var balance: StereoBalance {
        viewModel.snapshot.profile.appMixes[bundleID]?.stereoBalance ?? .center
    }
    private var active: Bool {
        viewModel.snapshot.mode != .bypassed && viewModel.snapshot.mixer[bundleID] == .rendering
    }
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("L").font(.caption.weight(.semibold))
                    Slider(value: Binding(get: { balance.position }, set: { position in
                        viewModel.setStereoBalance(StereoBalance(position: position), for: bundleID)
                    }), in: -1...1, step: 0.05)
                    .accessibilityLabel("Relative stereo balance for \(appName)")
                    Text("R").font(.caption.weight(.semibold))
                }
                Text(positionLabel).font(.caption.monospacedDigit())
                    .frame(maxWidth: .infinity)
                channel("Left channel", value: balance.left) { value in
                    var next = balance
                    next.left = value
                    viewModel.setStereoBalance(next, for: bundleID)
                }
                channel("Right channel", value: balance.right) { value in
                    var next = balance
                    next.right = value
                    viewModel.setStereoBalance(next, for: bundleID)
                }
                HStack {
                    Button("Left only") { viewModel.setStereoBalance(StereoBalance(left: 1, right: 0), for: bundleID) }
                    Button("Center / reset") { viewModel.setStereoBalance(.center, for: bundleID) }
                    Button("Right only") { viewModel.setStereoBalance(StereoBalance(left: 0, right: 1), for: bundleID) }
                }.buttonStyle(.bordered).controlSize(.small)
                Text(active ? "Applied to managed stereo playback" : "Saved · requires active managed playback")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Channel controls attenuate only. Balance never moves audio between channels. Moving the balance slider replaces independent levels. Device balance, if available, still applies separately.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(.top, 6)
        } label: {
            HStack {
                Label("Stereo Balance", systemImage: "speaker.wave.2")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(balance == .center ? "Centered" : positionLabel)
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .disabled(!viewModel.mixerAvailable)
    }

    private var positionLabel: String {
        if balance.left == 0 && balance.right == 0 { return "Both channels silent" }
        if abs(balance.position) < 0.005 { return "Centered" }
        return "\(Int((abs(balance.position) * 100).rounded()))% \(balance.position < 0 ? "left" : "right")"
    }

    private func channel(_ label: String, value: Double, change: @escaping @MainActor @Sendable (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).frame(width: 83, alignment: .leading)
            Slider(value: Binding(get: { value }, set: change), in: 0...1, step: 0.01)
                .accessibilityLabel("\(label) for \(appName)")
            Text("\(Int((value * 100).rounded()))%").font(.caption.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }
}
#endif
