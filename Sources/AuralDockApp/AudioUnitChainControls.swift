#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

@MainActor
struct AudioUnitChainControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    @State private var expanded = false
    @State private var catalog: [AudioUnitCatalogEntry] = []
    @State private var scanned = false
    @State private var confirm = false
    @State private var probing = false
    @State private var result: AudioUnitProbeResult?
    @State private var message: String?
    private var chain: AudioUnitChain { viewModel.snapshot.profile.appMixes[bundleID]?.audioUnitChain ?? .init() }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Experimental offline effect chains. Saved settings do not affect live playback.")
                    .font(.caption).foregroundStyle(.orange)
                Button(scanned ? "Refresh installed effects" : "Discover installed effects") {
                    catalog = AudioUnitCatalog.entries(); scanned = true
                }.buttonStyle(.bordered).disabled(probing)
                if scanned {
                    Menu("Add effect") {
                        ForEach(catalog) { entry in
                            Button("\(entry.name) · \(entry.manufacturer)") {
                                var next = chain; next.stages.append(AudioUnitStage(component: entry.id)); save(next)
                            }
                        }
                    }.disabled(chain.stages.count >= 4 || catalog.isEmpty || probing)
                    if catalog.isEmpty { Text("No unambiguous registered effect found.").font(.caption) }
                }
                ForEach(chain.stages) { stage in
                    let index = chain.stages.firstIndex(where: { $0.id == stage.id }) ?? 0
                    VStack(alignment: .leading, spacing: 6) {
                        Text(catalog.first(where: { $0.id == stage.component })?.name ??
                             String(format: "AU %08X / %08X", stage.component.manufacturer, stage.component.subtype))
                            .font(.caption.weight(.semibold))
                        HStack {
                            Toggle("Bypass", isOn: Binding(get: { stage.bypassed }, set: { value in
                                edit(stage.id) { $0.bypassed = value }
                            })).toggleStyle(.checkbox)
                            Spacer()
                            Button { move(index, -1) } label: { Image(systemName: "chevron.up") }
                                .disabled(index == 0).accessibilityLabel("Move effect up")
                            Button { move(index, 1) } label: { Image(systemName: "chevron.down") }
                                .disabled(index + 1 == chain.stages.count).accessibilityLabel("Move effect down")
                            Button(role: .destructive) { var next = chain; next.stages.removeAll { $0.id == stage.id }; save(next) }
                            label: { Image(systemName: "trash") }.accessibilityLabel("Remove effect")
                        }.buttonStyle(.borderless)
                        if result?.chain.stages.first(where: { $0.id == stage.id })?.component == stage.component,
                           let report = result?.stages.first(where: { $0.id == stage.id }) {
                            Text("Reported latency: \(report.latencySeconds*1000, specifier: "%.1f") ms")
                                .font(.caption2)
                            ForEach(Array(report.parameters.prefix(32))) { param in
                                let saved = stage.parameters.first(where: { $0.address == param.address })?.value
                                let current = saved.flatMap { param.permits($0) ? $0 : nil } ?? param.value
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(param.name): \(current, specifier: "%.3g")").font(.caption2)
                                    Slider(value: Binding(get: { Double(current) }, set: { value in
                                        let f = Float(value)
                                        guard param.permits(f) else { return }
                                        edit(stage.id, keepMetadata: true) {
                                            $0.parameters.removeAll { $0.address == param.address }
                                            if $0.parameters.count < 64 { $0.parameters.append(AudioUnitParameterValue(address: param.address, value: f)) }
                                        }
                                    }), in: Double(param.minimum)...Double(param.maximum))
                                    .accessibilityLabel(param.name)
                                }
                            }
                            if report.parameters.count > 32 {
                                Text("First 32 editable parameters shown.").font(.caption2)
                            }
                        }
                        if !stage.parameters.isEmpty {
                            Button("Reset parameter overrides") { edit(stage.id) { $0.parameters = [] } }.buttonStyle(.borderless)
                        }
                    }.padding(7).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }.disabled(probing)
                Button(probing ? "Testing…" : "Test with synthetic audio…") { confirm = true }
                    .buttonStyle(.borderedProminent).disabled(probing || chain.stages.isEmpty)
                if probing { ProgressView().controlSize(.small) }
                if let result, result.chain == chain {
                    Text("Offline probe completed · \(result.renderedFrames) frames · peak \(result.peak, specifier: "%.3f")")
                        .font(.caption)
                } else if result != nil {
                    Text("Settings changed; retest to validate current chain.").font(.caption2).foregroundStyle(.secondary)
                }
                if let message { Text(message).font(.caption2).foregroundStyle(.orange) }
                Text("Only installed effects are eligible. A signed helper and compatible out-of-process plugins are required. Testing executes third-party code; use trusted plugins only. No microphone or real app audio is sent to the probe.")
                    .font(.caption2).foregroundStyle(.secondary)
            }.padding(.top, 6)
        } label: {
            Label("Audio Unit Effects · Experimental", systemImage: "waveform.path")
                .font(.system(size: 12, weight: .semibold))
        }
        .padding(8).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .confirmationDialog("Test installed Audio Unit code?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Run offline probe") { startProbe() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The separate helper will load the selected effects and render one second of synthetic audio. Plugins are third-party code and may have their own permissions or network behavior.")
        }
    }
    private func save(_ next: AudioUnitChain, keepMetadata: Bool = false) {
        guard next.isValid else { return }
        viewModel.setAudioUnitChain(next, for: bundleID)
        if !keepMetadata { result = nil }
        message = nil
    }
    private func edit(_ id: UUID, keepMetadata: Bool = false, _ action: (inout AudioUnitStage) -> Void) {
        var next = chain
        guard let index = next.stages.firstIndex(where: { $0.id == id }) else { return }
        action(&next.stages[index]); save(next, keepMetadata: keepMetadata)
    }
    private func move(_ index: Int, _ offset: Int) {
        var next = chain
        guard next.stages.indices.contains(index), next.stages.indices.contains(index+offset) else { return }
        next.stages.swapAt(index,index+offset); save(next)
    }
    private func startProbe() {
        guard !probing else { return }
        let request = chain
        probing = true; message = nil; result = nil
        Task {
            defer { probing = false }
            do {
                let response = try await AudioUnitProbeGate.shared.run(request)
                guard chain == request else { message = "Chain changed during the probe. Retest."; return }
                result = response
            } catch { message = error.localizedDescription }
        }
    }
}
#endif
