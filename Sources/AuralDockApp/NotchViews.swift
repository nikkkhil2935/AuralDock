#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct NotchHostView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Bindable var viewModel: AuralDockViewModel
    @Binding var isExpanded: Bool
    let notchHeight: CGFloat
    let onHoverChanged: (Bool) -> Void
    let onOpenSettings: (SettingsSection) -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            collapsedBar
                .frame(height: max(30, notchHeight))

            if isExpanded {
                MainPanelView(
                    viewModel: viewModel,
                    isNotchHosted: true,
                    onOpenSettings: onOpenSettings,
                    onClose: { isExpanded = false },
                    onQuit: onQuit
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                )
            }
        }
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                    }
            } else {
                RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                    .fill(.ultraThickMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: isExpanded ? 16 : 14, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    }
            }
        }
        .shadow(color: Color.black.opacity(0.24), radius: isExpanded ? 18 : 8, y: 4)
        .onHover(perform: onHoverChanged)
        .auralAsymmetricTransitionAnimation(isExpanded: isExpanded, reduceMotion: reduceMotion)
    }

    private var collapsedBar: some View {
        HStack(spacing: 8) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.readiness.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AuralTokens.color(for: viewModel.readiness.state))
                    Text(collapsedStatusLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(minHeight: AuralTokens.controlMinHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(AuralPressableButtonStyle())
            .help("AuralDock status: \(collapsedStatusLabel)")
            .accessibilityLabel("AuralDock notch status: \(collapsedStatusLabel). Press to \(isExpanded ? "collapse" : "expand").")

            Spacer()

            if viewModel.snapshot.mode == .bypassed {
                Button("Exit Bypass") {
                    viewModel.exitBypass()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.mini)
            } else {
                Button {
                    viewModel.emergencyBypass()
                } label: {
                    Image(systemName: "bolt.slash.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
                .help("Emergency Bypass")
                .accessibilityLabel("Emergency Bypass")
            }

            Button {
                isExpanded.toggle()
            } label: {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .padding(.trailing, 8)
            .accessibilityLabel(isExpanded ? "Collapse notch panel" : "Expand notch panel")
        }
        .padding(.horizontal, 6)
    }

    private var collapsedStatusLabel: String {
        if viewModel.snapshot.mode == .bypassed { return "Bypass" }
        if viewModel.isInCallContext {
            return viewModel.activeMeetingAppLabel ?? "In Call"
        }
        switch viewModel.readiness.state {
        case .verified: return "Ready"
        case .inferred: return "BT Risk"
        case .attention: return "Attention"
        case .paused: return "Paused"
        case .unknown: return "Unknown"
        }
    }
}

struct TransientHUDView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let message: TransientHUDMessage
    var style: VolumeHUDStyle = .tahoe

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: message.symbolName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text(message.title)
                .font(.system(size: 13, weight: .medium))
            if let value = message.valueText {
                Text(value)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background {
            if style == .classic {
                RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor))
            } else if reduceTransparency {
                Capsule().fill(Color(nsColor: .controlBackgroundColor))
            } else {
                Capsule().fill(.regularMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: style == .classic ? 12 : 30)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}
#endif
