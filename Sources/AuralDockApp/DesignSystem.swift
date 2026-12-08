#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

enum AuralTokens {
    static let popoverWidth: CGFloat = 372
    static let notchExpandedWidth: CGFloat = 416
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let spacingXL: CGFloat = 24
    static let cardRadius: CGFloat = 14
    static let innerRadius: CGFloat = 8
    static let controlMinHeight: CGFloat = 28

    static func color(for state: CheckState) -> Color {
        switch state {
        case .verified: .green
        case .inferred, .attention: .orange
        case .paused, .unknown: .secondary
        }
    }

    static func color(for code: Incident.Code) -> Color {
        switch code {
        case .bluetoothQualityRisk, .routeConflict, .inputChanged: .orange
        case .inputMissing, .outputMissing, .tapError, .permissionDenied: .red
        }
    }
}

enum AuralMotion {
    static let pressScale: CGFloat = 0.96
    static let openSpring = Animation.spring(duration: 0.24, bounce: 0)
    static let closeEaseOut = Animation.easeOut(duration: 0.15)
    static let microEaseOut = Animation.easeOut(duration: 0.12)
}

struct AuralPressableButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = isEnabled && configuration.isPressed
        configuration.label
            .scaleEffect(pressed ? AuralMotion.pressScale : 1)
            .animation(AuralMotion.microEaseOut, value: pressed)
    }
}

struct AuralSurfaceCard<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let padding: CGFloat
    @ViewBuilder let content: () -> Content

    init(padding: CGFloat = AuralTokens.spacingM, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: AuralTokens.cardRadius, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay {
                            RoundedRectangle(cornerRadius: AuralTokens.cardRadius, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                        }
                } else {
                    RoundedRectangle(cornerRadius: AuralTokens.cardRadius, style: .continuous)
                        .fill(.regularMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: AuralTokens.cardRadius, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        }
                }
            }
    }
}

struct AuralStatusBadge: View {
    let symbolName: String
    let label: String
    let tint: Color

    var body: some View {
        Label {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
        } icon: {
            Image(systemName: symbolName)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

struct AuralLevelBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let level: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(1, max(0, level))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(tint)
                    .frame(width: max(4, proxy.size.width * clamped))
                    .animation(reduceMotion ? nil : AuralMotion.microEaseOut, value: clamped)
            }
        }
        .frame(height: 6)
        .accessibilityLabel("Audio peak level")
        .accessibilityValue("\(Int((min(1, max(0, level)) * 100).rounded())) percent")
    }
}

extension View {
    func auralInteractiveGlass(in shape: some Shape = Capsule()) -> some View {
        modifier(AuralGlassModifier(shape: shape))
    }

    func auralAsymmetricTransitionAnimation(isExpanded: Bool, reduceMotion: Bool) -> some View {
        let anim: Animation? = reduceMotion
            ? .linear(duration: 0.12)
            : (isExpanded ? AuralMotion.openSpring : AuralMotion.closeEaseOut)
        return animation(anim, value: isExpanded)
    }
}

private struct AuralGlassModifier<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let shape: S

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
        } else if #available(macOS 26, *) {
            content
                .glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
        }
    }
}
#endif
