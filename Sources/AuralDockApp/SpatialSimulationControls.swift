#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct SpatialSimulationControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    private var config: SpatialSimulation { viewModel.snapshot.profile.appMixes[bundleID]?.spatial ?? .off }
    private var active: Bool {
        config.enabled && viewModel.snapshot.mode != .bypassed && viewModel.snapshot.mixer[bundleID] == .rendering
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { config.enabled }, set: { next in update { $0.enabled = next } })) {
                Label("Spatial Audio Simulation", systemImage: "waveform.path").font(.system(size: 12, weight: .semibold))
            }.accessibilityLabel("Spatial audio simulation for \(appName)")
            if config.enabled {
                HStack {
                    Menu(SpatialPreset.allCases.first(where: { $0.configuration == config })?.title ?? "Custom") {
                        ForEach(SpatialPreset.allCases) { preset in
                            Button(preset.title) { viewModel.setSpatialSimulation(preset.configuration, for: bundleID) }
                        }
                    }.menuStyle(.borderedButton)
                    Spacer()
                    Button("Reset") { viewModel.setSpatialSimulation(.off, for: bundleID) }.buttonStyle(.borderless)
                }
                StereoFieldPreview(width: config.width, crossfeed: config.crossfeed, ambience: config.ambience)
                    .frame(height: 74)
                control("Stereo width", value: config.width, range: 0.5...1.8, step: 0.05) { next in
                    update { $0.width = next }
                }
                control("Crossfeed", value: config.crossfeed, range: 0...1, step: 0.05) { next in
                    update { $0.crossfeed = next }
                }
                control("Ambience", value: config.ambience, range: 0...1, step: 0.05) { next in
                    update { $0.ambience = next }
                }
                Text(active ? "Processing managed stereo playback" : "Saved · requires active managed playback")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("Width changes stereo separation. Crossfeed softens hard left/right headphone placement. Ambience adds short side-channel reflections.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Stereo simulation only. Not Dolby Atmos, Apple Spatial Audio, head tracking or measured HRTF surround.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .disabled(!viewModel.mixerAvailable)
    }

    private func update(_ transform: (inout SpatialSimulation) -> Void) {
        var value = config
        transform(&value)
        viewModel.setSpatialSimulation(value, for: bundleID)
    }

    private func control(_ title: String, value: Double, range: ClosedRange<Double>, step: Double,
                         change: @escaping @MainActor @Sendable (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.caption).frame(width: 88, alignment: .leading)
            Slider(value: Binding(get: { value }, set: change), in: range, step: step)
                .accessibilityLabel("\(title) for \(appName)")
            Text("\(Int((value * 100).rounded()))%")
                .font(.caption.monospacedDigit()).frame(width: 42, alignment: .trailing)
        }
    }
}

private struct StereoFieldPreview: View {
    let width: Double
    let crossfeed: Double
    let ambience: Double
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height * 0.72)
            let spread = min(size.width * 0.43, size.width * 0.23 * CGFloat(width))
            let left = CGPoint(x: center.x - spread, y: size.height * 0.25)
            let right = CGPoint(x: center.x + spread, y: size.height * 0.25)
            var field = Path()
            field.move(to: center)
            field.addQuadCurve(to: left, control: CGPoint(x: center.x - spread, y: center.y))
            field.addQuadCurve(to: right, control: CGPoint(x: center.x, y: -size.height * 0.28))
            field.addQuadCurve(to: center, control: CGPoint(x: center.x + spread, y: center.y))
            field.closeSubpath()
            context.fill(field, with: .color(Color.accentColor.opacity(0.13 + ambience * 0.12)))
            context.stroke(field, with: .color(Color.accentColor.opacity(0.8)), lineWidth: 1.5)
            var blend = Path()
            blend.move(to: left)
            blend.addQuadCurve(to: right, control: CGPoint(x: center.x, y: center.y + 10))
            context.stroke(blend, with: .color(.secondary.opacity(crossfeed)), style: StrokeStyle(lineWidth: 1.5, dash: [3,3]))
            for (label, point) in [("L",left),("R",right),("C",center)] {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)), with: .color(Color.accentColor))
                context.draw(Text(label).font(.system(size: 9)).foregroundColor(.secondary), at: CGPoint(x: point.x, y: point.y + 12))
            }
        }
        .accessibilityLabel("Illustrative stereo field, not a live measurement")
    }
}
#endif
