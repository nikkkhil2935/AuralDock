#if os(macOS)
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct ContextProfileSettings: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var profileID = ""
    @State private var kind = ContextTriggerKind.playing
    @State private var value = ""
    @State private var start = 1320
    @State private var end = 360
    @State private var priority = 50
    @State private var automatic = false
    private var rules: [ContextProfileRule] { viewModel.settings.contextProfileRules ?? [] }
    private var options: [String] {
        if kind == .connected {
            return Set((viewModel.snapshot.inventory?.devices ?? []).filter(\.isAlive).map(\.id)).sorted()
        }
        return Set(viewModel.mixerRows.compactMap(\.bundleID)).sorted()
    }

    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("Context Profiles", systemImage: "bolt.badge.clock").font(.system(size: 14, weight: .semibold))
                Text("Suggest or automatically apply a profile based on playback, foreground app, device connection or local time. Route changes always require confirmation.")
                    .font(.caption).foregroundStyle(.secondary)
                if let id = viewModel.suggestedContextProfileID,
                   let profile = viewModel.settings.profiles.first(where: { $0.id == id }) {
                    HStack {
                        Text("Suggested: \(profile.name)").font(.caption)
                        Spacer()
                        Button("Preview") { viewModel.previewProfile(id); viewModel.selectedPanelTab = .profiles; viewModel.isPanelPresented = true }
                    }
                }
                ForEach(rules) { rule in
                    HStack {
                        Toggle(isOn: Binding(get: { rule.enabled }, set: { enabled in
                            var updated = rules
                            if let i = updated.firstIndex(where: { $0.id == rule.id }) {
                                updated[i].enabled = enabled
                                viewModel.setContextProfileRules(updated)
                            }
                        })) {
                            VStack(alignment: .leading) {
                                Text(viewModel.settings.profiles.first(where: { $0.id == rule.profileID })?.name ?? rule.profileID)
                                Text("\(rule.kind.title) · \(rule.kind == .time ? "\(rule.startMinute / 60):00–\(rule.endMinute / 60):00" : rule.value) · \(rule.automatic ? "Auto if safe" : "Suggest")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button(role: .destructive) { viewModel.setContextProfileRules(rules.filter { $0.id != rule.id }) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).accessibilityLabel("Delete context rule")
                    }
                    Divider()
                }
                Picker("Profile", selection: $profileID) {
                    Text("Choose profile").tag("")
                    ForEach(viewModel.settings.profiles) { Text($0.name).tag($0.id) }
                }
                Picker("Trigger", selection: $kind) {
                    ForEach(ContextTriggerKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }.onChange(of: kind) { _, _ in value = "" }
                if kind == .time {
                    Picker("From", selection: $start) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0 * 60) } }
                    Picker("Until", selection: $end) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0 * 60) } }
                } else {
                    TextField(kind == .connected ? "Device UID" : "App bundle identifier", text: $value)
                    if !options.isEmpty {
                        Menu("Choose observed \(kind == .connected ? "device" : "app")") {
                            ForEach(options, id: \.self) { item in Button(item) { value = item } }
                        }
                    }
                }
                Stepper("Priority: \(priority)", value: $priority, in: 0...100)
                Toggle("Apply automatically if route-safe", isOn: $automatic)
                Button("Add Context Rule") {
                    viewModel.setContextProfileRules(rules + [draft])
                    profileID = ""; value = ""
                }.buttonStyle(.borderedProminent)
                    .disabled(!draft.isValid || !viewModel.settings.profiles.contains(where: { $0.id == profileID }) || rules.count >= 64)
            }
        }
    }
    private var draft: ContextProfileRule {
        ContextProfileRule(profileID: profileID, kind: kind, value: value.trimmingCharacters(in: .whitespacesAndNewlines),
                           startMinute: start, endMinute: end, priority: priority, automatic: automatic)
    }
}
#endif
