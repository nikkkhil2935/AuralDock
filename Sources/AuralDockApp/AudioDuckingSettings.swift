#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct AudioDuckingSettings: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var trigger = ""
    @State private var target = ""
    @State private var level = 0.25

    private var rules: [AudioDuckingRule] { viewModel.snapshot.profile.duckingRules ?? [] }
    private var apps: [String] {
        Set(viewModel.mixerRows.filter { !$0.isIgnored }.compactMap(\.bundleID))
            .union(rules.flatMap { [$0.triggerBundleID, $0.targetBundleID] }).sorted()
    }
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Automatic Ducking", systemImage: "speaker.wave.2")
                    .font(.system(size: 14, weight: .semibold))
                Text("When a chosen app produces audio, reduce another managed app temporarily. Restores its current volume after playback stops. No new taps are armed automatically.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(rules) { rule in
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(isOn: Binding(get: { rule.enabled }, set: { enabled in
                            change(rule.id) { $0.enabled = enabled }
                        })) {
                            Text("\(rule.triggerBundleID) → \(rule.targetBundleID)").font(.caption).lineLimit(2)
                        }
                        HStack {
                            Slider(value: Binding(get: { rule.level }, set: { value in
                                change(rule.id) { $0.level = value }
                            }), in: 0.05...1, step: 0.05)
                            .accessibilityLabel("Remaining target volume")
                            Text("\(Int((rule.level * 100).rounded()))%").font(.caption.monospacedDigit())
                            Button(role: .destructive) {
                                viewModel.setAudioDuckingRules(rules.filter { $0.id != rule.id })
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).accessibilityLabel("Delete ducking rule")
                        }
                    }
                    Divider()
                }
                Picker("When playing", selection: $trigger) {
                    Text("Choose an app").tag("")
                    ForEach(apps, id: \.self) { Text($0).tag($0) }
                }
                Picker("Reduce volume of", selection: $target) {
                    Text("Choose an app").tag("")
                    ForEach(apps.filter { $0 != trigger }, id: \.self) { Text($0).tag($0) }
                }
                HStack {
                    Text("Remaining volume").font(.caption)
                    Slider(value: $level, in: 0.05...1, step: 0.05)
                    Text("\(Int((level * 100).rounded()))%").font(.caption.monospacedDigit())
                }
                Button("Add Ducking Rule") {
                    viewModel.setAudioDuckingRules(rules + [AudioDuckingRule(triggerBundleID: trigger, targetBundleID: target, level: level)])
                    trigger = ""; target = ""
                }.buttonStyle(.borderedProminent)
                    .disabled(!apps.contains(trigger) || !apps.contains(target) || trigger == target || rules.count >= 64)
                Text("Playback activity is inferred from Core Audio; it is not speech or meeting detection. Target mixing must be enabled separately.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .disabled(!viewModel.mixerAvailable)
    }
    private func change(_ id: UUID, _ transform: (inout AudioDuckingRule) -> Void) {
        var updated = rules
        guard let index = updated.firstIndex(where: { $0.id == id }) else { return }
        transform(&updated[index])
        viewModel.setAudioDuckingRules(updated)
    }
}
#endif
