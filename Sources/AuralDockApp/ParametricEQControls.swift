#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct ParametricEQControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let outputUID: String
    let bundleID: String?
    @State private var selection = 0
    @State private var observedRate: Double?
    @State private var showPreamp = true
    @State private var confirmPreset: ParametricPreset?
    @State private var confirmClearCorrection = false

    private var eq: Equalizer { viewModel.equalizer(for: outputUID, bundleID: bundleID) }
    private var rate: Double { observedRate ?? 48_000 }
    private var selected: ParametricBand? {
        guard let bands = eq.parametricBands, bands.indices.contains(selection) else { return nil }
        return bands[selection]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("EQ mode", selection: Binding(get: { eq.parametricEnabled == true }, set: { enabled in
                mutate { $0.setParametricEnabled(enabled) }
            })) {
                Text("Graphic · 10").tag(false)
                Text("Parametric · 31").tag(true)
            }.pickerStyle(.segmented)

            if eq.parametricEnabled == true {
                HStack {
                    Text("Frequency response").font(.caption.weight(.semibold))
                    Spacer()
                    Menu("Presets") {
                        ForEach(ParametricPreset.allCases) { preset in
                            Button(preset.title) { confirmPreset = preset }
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
                Toggle("Include preamp in graph", isOn: $showPreamp).font(.caption)
                EQResponsePlot(equalizer: eq, rate: rate, includePreamp: showPreamp,
                               selected: selection, onSelect: { selection = $0 })
                    .frame(height: 156)
                HStack {
                    Text(observedRate == nil ? "Estimated at 48 kHz" : String(format: "Preview at %.1f kHz", rate / 1000))
                        .font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh rate") { refreshRate() }.buttonStyle(.borderless).font(.caption2)
                }
                Text("Calculated EQ response, not measured speaker response. Dynamic effects and the limiter are excluded.")
                    .font(.caption2).foregroundStyle(.secondary)
                if let bands = eq.parametricBands {
                    Picker("Band", selection: $selection) {
                        ForEach(bands.indices, id: \.self) { index in
                            Text("\(index + 1) · \(formatFrequency(bands[index].filter.frequency))").tag(index)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                        ForEach(bands.indices, id: \.self) { index in
                            Button {
                                selection = index
                            } label: {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .frame(maxWidth: .infinity, minHeight: 24)
                                    .foregroundStyle(selection == index ? Color.white : bands[index].enabled ? Color.primary : Color.secondary)
                                    .background(selection == index ? Color.accentColor : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Band \(index + 1), \(formatFrequency(bands[index].filter.frequency))")
                            .accessibilityAddTraits(selection == index ? .isSelected : [])
                        }
                    }
                }
                if let band = selected {
                    Toggle("Enable band \(selection + 1)", isOn: Binding(get: { band.enabled }, set: { enabled in
                        changeBand { $0.enabled = enabled }
                    }))
                    Picker("Filter type", selection: Binding(get: { band.filter.kind }, set: { kind in
                        changeFilter(kind: kind)
                    })) {
                        ForEach(EQFilter.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    HStack {
                        Text("Frequency").font(.caption)
                        Slider(value: Binding(get: { log10(band.filter.frequency) }, set: { value in
                            changeFilter(frequency: pow(10, value).rounded())
                        }), in: 1...log10(24000))
                        .accessibilityLabel("Band frequency")
                        Text(formatFrequency(band.filter.frequency)).font(.caption.monospacedDigit())
                            .frame(width: 73, alignment: .trailing)
                    }
                    HStack {
                        Text("Gain").font(.caption)
                        Slider(value: Binding(get: { band.filter.gain }, set: { changeFilter(gain: $0) }), in: -24...24, step: 0.5)
                            .accessibilityLabel("Band gain")
                        Text("\(band.filter.gain, specifier: "%+.1f") dB").font(.caption.monospacedDigit())
                            .frame(width: 73, alignment: .trailing)
                    }
                    HStack {
                        Text("Q factor").font(.caption)
                        Slider(value: Binding(get: { log10(band.filter.quality) }, set: { value in
                            changeFilter(quality: (pow(10, value) * 100).rounded() / 100)
                        }), in: -1...log10(18))
                        .accessibilityLabel("Band quality factor")
                        Text("\(band.filter.quality, specifier: "%.2f")").font(.caption.monospacedDigit())
                            .frame(width: 73, alignment: .trailing)
                    }
                    if band.filter.frequency >= rate * 0.49 {
                        Text("This filter is above the current sample-rate cutoff and will be skipped by the engine.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    Button("Reset Selected Band") {
                        changeBand { band in
                            band.enabled = true
                            band.filter = EQFilter(kind: .peak, frequency: ParametricPreset.centers[selection], gain: 0, quality: 4.32)
                        }
                    }.buttonStyle(.bordered).controlSize(.small)
                }
                Divider()
                Toggle("Automatic preamp headroom", isOn: Binding(get: { eq.preamp == nil }, set: { enabled in
                    mutate { value in value.preamp = enabled ? nil : max(-40, min(12, value.effectivePreamp)) }
                }))
                if let gain = eq.preamp {
                    HStack {
                        Text("Preamp").font(.caption)
                        Slider(value: Binding(get: { gain }, set: { amount in mutate { $0.preamp = amount } }), in: -40...12, step: 0.5)
                            .accessibilityLabel("Manual preamp gain")
                        Text("\(gain, specifier: "%+.1f") dB").font(.caption.monospacedDigit())
                    }
                } else {
                    Text("Estimated headroom: \(eq.effectivePreamp, specifier: "%.1f") dB").font(.caption2).foregroundStyle(.secondary)
                }
                if let gain = eq.preamp, gain + eq.filters.reduce(0, { $0 + max(0, $1.gain) }) > 0 {
                    Text("Manual preamp may leave insufficient headroom for combined boosts. Reduce it or enable automatic headroom.")
                        .font(.caption2).foregroundStyle(.orange)
                }
                if let filters = eq.correction, !filters.isEmpty {
                    HStack {
                        Label("Headphone correction · \(filters.count) filters", systemImage: "headphones").font(.caption)
                        Spacer()
                        Button("Remove…") { confirmClearCorrection = true }.buttonStyle(.borderless).font(.caption)
                    }
                }
                if eq.bypassed {
                    Text("EQ is bypassed. Changes are saved but not applied until bypass is turned off.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("Applies only to managed playback. App EQ overrides the output EQ; headphone correction is a separate layer inside each EQ.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .task(id: outputUID) { refreshRate() }
        .confirmationDialog("Replace the 31 custom bands?", isPresented: Binding(
            get: { confirmPreset != nil }, set: { if !$0 { confirmPreset = nil } }
        ), titleVisibility: .visible) {
            if let preset = confirmPreset {
                Button("Apply \(preset.title)") {
                    mutate { $0.applyParametricPreset(preset) }
                    selection = 0
                    confirmPreset = nil
                }
            }
            Button("Cancel", role: .cancel) { confirmPreset = nil }
        } message: { Text("Your existing graphic bands and headphone correction will be retained.") }
        .confirmationDialog("Remove headphone correction?", isPresented: $confirmClearCorrection) {
            Button("Remove Correction", role: .destructive) {
                mutate { $0.correction = nil; $0.preamp = nil }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The custom bands remain unchanged. Preamp returns to automatic headroom.") }
    }

    private func refreshRate() {
        let result = try? viewModel.backend.inspectDevice(outputUID, direction: .output)
        if let rate = result?.sampleRate, (32000...192000).contains(rate) { observedRate = rate }
        else { observedRate = nil }
    }
    private func mutate(_ transform: (inout Equalizer) -> Void) {
        var next = eq
        transform(&next)
        viewModel.setEqualizer(next, for: outputUID, bundleID: bundleID)
    }
    private func changeBand(_ transform: (inout ParametricBand) -> Void) {
        mutate { next in
            guard var bands = next.parametricBands, bands.indices.contains(selection) else { return }
            transform(&bands[selection]); next.parametricBands = bands
        }
    }
    private func changeFilter(kind: EQFilter.Kind? = nil, frequency: Double? = nil, gain: Double? = nil, quality: Double? = nil) {
        changeBand { band in
            let old = band.filter
            band.filter = EQFilter(kind: kind ?? old.kind, frequency: min(24000, max(10, frequency ?? old.frequency)),
                                   gain: gain ?? old.gain, quality: min(18, max(0.1, quality ?? old.quality)))
        }
    }
    private func formatFrequency(_ value: Double) -> String {
        value >= 1000 ? String(format: "%.2f kHz", value / 1000) : String(format: "%.1f Hz", value)
    }
}

private struct EQResponsePlot: View {
    let equalizer: Equalizer
    let rate: Double
    let includePreamp: Bool
    let selected: Int
    let onSelect: (Int) -> Void
    private let low = 10.0
    private var high: Double { min(24000, rate * 0.49) }

    var body: some View {
        // Capture immutable plotting inputs before entering the Canvas renderer.
        let high = self.high
        let low = self.low
        return GeometryReader { geo in
            let width = max(1.0, Double(geo.size.width) - 36)
            let height = max(1.0, Double(geo.size.height) - 24)
            Canvas { context, size in
                let originX = 32.0
                let frequencies = [20.0, 100, 1000, 10000, 20000].filter { $0 < high }
                let samples = (0...160).map { index -> (Double, Double?) in
                    let f = low * pow(high / low, Double(index) / 160)
                    return (f, equalizer.responseDB(at: f, sampleRate: rate, includePreamp: includePreamp))
                }
                let maxMagnitude = samples.compactMap { $0.1 }.map(abs).max() ?? 0
                let range = max(24, ceil(maxMagnitude / 12) * 12)
                func x(_ f: Double) -> Double { originX + log(f / low) / log(high / low) * width }
                func y(_ db: Double) -> Double { height * (1 - (min(range, max(-range, db)) + range) / (2 * range)) }
                for db in [-range, -range / 2, 0, range / 2, range] {
                    var path = Path()
                    path.move(to: CGPoint(x: originX, y: y(db)))
                    path.addLine(to: CGPoint(x: originX + width, y: y(db)))
                    context.stroke(path, with: .color(.secondary.opacity(db == 0 ? 0.55 : 0.18)), lineWidth: 1)
                    context.draw(Text(String(format: "%+.0f", db)).font(.system(size: 9)).foregroundColor(.secondary),
                                 at: CGPoint(x: 14, y: y(db)))
                }
                for f in frequencies {
                    var path = Path()
                    path.move(to: CGPoint(x: x(f), y: 0))
                    path.addLine(to: CGPoint(x: x(f), y: height))
                    context.stroke(path, with: .color(.secondary.opacity(0.18)), lineWidth: 1)
                    context.draw(Text(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))").font(.system(size: 9)).foregroundColor(.secondary),
                                 at: CGPoint(x: x(f), y: height + 10))
                }
                var curve = Path()
                var connected = false
                for (f, db) in samples {
                    guard let db else { connected = false; continue }
                    let point = CGPoint(x: x(f), y: y(db))
                    if connected { curve.addLine(to: point) } else { curve.move(to: point); connected = true }
                }
                context.stroke(curve, with: .color(Color.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let bands = equalizer.parametricBands {
                    for index in bands.indices {
                        let band = bands[index]
                        let f = band.filter.frequency
                        guard f >= low, f < high, let db = equalizer.responseDB(at: f, sampleRate: rate, includePreamp: includePreamp) else { continue }
                        let radius = index == selected ? 4.0 : 2.0
                        let rect = CGRect(x: x(f)-radius, y: y(db)-radius, width: 2*radius, height: 2*radius)
                        context.fill(Path(ellipseIn: rect), with: .color(band.enabled ? Color.accentColor : Color.secondary))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { event in
                let x = Double(event.location.x), y = Double(event.location.y)
                guard let bands = equalizer.parametricBands, x >= 32,
                      x <= 32 + width, y <= height else { return }
                let fraction = (x - 32) / width
                let frequency = low * pow(high / low, fraction)
                let visible = bands.indices.filter { bands[$0].filter.frequency < high }
                if let index = visible.min(by: {
                    abs(log(bands[$0].filter.frequency / frequency)) < abs(log(bands[$1].filter.frequency / frequency))
                }) { onSelect(index) }
            })
            .accessibilityLabel("Calculated equalizer frequency response. Use the band picker to select a filter.")
        }
    }
}
#endif
