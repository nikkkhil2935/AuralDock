#if os(macOS)
import SwiftUI
import AppKit
import Darwin
import UniformTypeIdentifiers
import AuralDockCore
import AuralDockPresentation

@MainActor
struct PresetTransferCard: View {
    @Bindable var viewModel: AuralDockViewModel
    var equalizersOnly = false
    @State private var selectedProfile = ""
    @State private var selectedEQ: UUID?
    @State private var pending: PresetArchive?
    @State private var message: String?
    @State private var failed = false

    private var profiles: [Profile] { viewModel.settings.profiles }
    private var saved: [SavedEqualizer] { viewModel.settings.savedEqualizers ?? [] }
    var body: some View {
        AuralSurfaceCard {
            VStack(alignment: .leading, spacing: 9) {
                Label("Preset Import & Export", systemImage: "square.and.arrow.up.on.square").font(.headline)
                Text("Portable JSON presets. Imports create new inactive profiles and saved EQ copies without overwriting your settings.")
                    .font(.caption).foregroundStyle(.secondary)
                if !equalizersOnly, let first = profiles.first {
                    let selected = profiles.first(where: { $0.id == selectedProfile }) ?? first
                    Picker("Profile", selection: Binding(get: { selected.id }, set: { selectedProfile = $0 })) {
                        ForEach(profiles) { Text($0.name).tag($0.id) }
                    }
                    Button("Export Selected Profile…") {
                        save(PresetArchive(profiles: [.init(profile: selected)]), name: "AuralDock-profile.json")
                    }.buttonStyle(.bordered)
                }
                if let first = saved.first {
                    let selected = saved.first(where: { $0.id == selectedEQ }) ?? first
                    Picker("Saved EQ", selection: Binding(get: { selected.id }, set: { selectedEQ = $0 })) {
                        ForEach(saved) { Text($0.name).tag($0.id) }
                    }
                    Button("Export Selected EQ…") {
                        save(PresetArchive(equalizers: [.init(name: selected.name, equalizer: selected.equalizer)]),
                             name: "AuralDock-eq.json")
                    }.buttonStyle(.bordered)
                }
                if equalizersOnly, let device = viewModel.currentOutputEndpoint,
                   let eq = viewModel.snapshot.profile.equalizers[device.id] {
                    Button("Export Current Output EQ…") {
                        save(PresetArchive(equalizers: [.init(name: "Output EQ", equalizer: eq)]),
                             name: "AuralDock-eq.json")
                    }.buttonStyle(.bordered)
                }
                if !equalizersOnly {
                    Button("Export Portable Library Backup…") {
                        save(PresetArchive(profiles: profiles.map { .init(profile: $0) },
                            equalizers: saved.map { .init(name: $0.name, equalizer: $0.equalizer) }),
                            name: "AuralDock-presets.json")
                    }.buttonStyle(.bordered)
                }
                Button("Choose Preset File…") { choose() }.buttonStyle(.borderedProminent)
                if let archive = pending {
                    Divider()
                    Text("Review import").font(.caption.weight(.semibold))
                    Text("\(archive.profiles.count) profiles · \(archive.equalizers.count) saved EQs")
                        .font(.caption)
                    ForEach(Array(archive.profiles.indices), id: \.self) { i in
                        let entry = archive.profiles[i]
                        Text("\(entry.name) · \(entry.appMixes.count) app mixes")
                            .font(.caption).lineLimit(2)
                    }
                    ForEach(Array(archive.equalizers.indices), id: \.self) { i in
                        Text("EQ: \(archive.equalizers[i].name)").font(.caption).lineLimit(2)
                    }
                    Text("Audio settings may change loudness when you later activate a profile. Imported Audio Unit stages are bypassed. Device routes and global permissions are not imported.")
                        .font(.caption2).foregroundStyle(.orange)
                    HStack {
                        Button("Cancel") { pending = nil }
                        Button("Import as New Copies") {
                            if viewModel.importPresetArchive(archive) {
                                pending = nil; failed = false; message = "Imported successfully."
                            } else {
                                failed = true; message = "Import failed. No presets were intentionally replaced."
                            }
                        }.buttonStyle(.borderedProminent)
                    }
                }
                if let message {
                    Text(message).font(.caption).foregroundStyle(failed ? Color.orange : Color.secondary)
                }
                Text("Files may contain your profile names, app bundle IDs and EQ/plugin settings. Share only with trusted recipients. Backups exclude device mappings, context-profile triggers, permissions, recordings, usage history and account data. Export a device EQ separately if needed.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func save(_ archive: PresetArchive, name: String) {
        do {
            let data = try archive.encode()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = name
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            failed = false; message = "Preset file exported."
        } catch { failed = true; message = error.localizedDescription }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pending = nil
        do {
            let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw PresetArchiveError.invalid }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? file.close() }
            var info = stat()
            guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
                throw PresetArchiveError.invalid
            }
            guard info.st_size <= PresetArchive.maximumBytes else { throw PresetArchiveError.tooLarge }
            var data = Data()
            while data.count <= PresetArchive.maximumBytes {
                let block = try file.read(upToCount: min(8192, PresetArchive.maximumBytes + 1 - data.count)) ?? Data()
                if block.isEmpty { break }
                data.append(block)
            }
            let archive = try PresetArchive.decode(data)
            if equalizersOnly && !archive.profiles.isEmpty { throw PresetArchiveError.invalid }
            pending = archive; message = nil; failed = false
        } catch { failed = true; message = error.localizedDescription }
    }
}
#endif
