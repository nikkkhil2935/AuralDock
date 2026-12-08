#if os(macOS)
import AppKit
import SwiftUI
import AuralDockCore
import AuralDockPresentation

struct PlaybackRecordingControls: View {
    @Bindable var viewModel: AuralDockViewModel
    let bundleID: String
    let appName: String
    @State private var confirm = false
    var body: some View {
        let status = viewModel.recordingStatus
        HStack {
            Label("Record playback", systemImage: "record.circle").font(.caption)
            Spacer()
            if status?.state == .recording && status?.bundleID == bundleID {
                Button("Stop") { viewModel.stopPlaybackRecording() }.buttonStyle(.bordered)
            } else {
                Button("Record…") { confirm = true }.buttonStyle(.bordered)
                    .disabled(status?.state == .recording || viewModel.snapshot.mixer[bundleID] != .rendering ||
                              viewModel.snapshot.mode == .bypassed)
            }
        }
        .confirmationDialog("Record \(appName) playback?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Start Recording") { viewModel.startPlaybackRecording(for: bundleID) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves post-mix audio locally as a stereo CAF file. Only one recording at a time; stops at 30 minutes or 256 MiB, or when the audio route is lost. Record only audio you are authorized to save.")
        }
    }
}

struct RecordingStatusBanner: View {
    @Bindable var viewModel: AuralDockViewModel
    var body: some View {
        if let status = viewModel.recordingStatus, status.state == .recording {
            HStack {
                Label("REC · \(status.bundleID)", systemImage: "record.circle.fill")
                    .foregroundStyle(.red).font(.caption).lineLimit(1)
                Spacer()
                Text(Duration.seconds(status.seconds).formatted(.time(pattern: .minuteSecond)))
                    .font(.caption.monospacedDigit())
                Button("Stop") { viewModel.stopPlaybackRecording() }.buttonStyle(.bordered)
            }.padding(.horizontal, 12).padding(.vertical, 5)
                .accessibilityElement(children: .contain)
        }
    }
}

struct RecordingLibraryControls: View {
    @Bindable var viewModel: AuralDockViewModel
    @State private var confirmDelete = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Local recordings", systemImage: "waveform").font(.headline)
            Text("Recordings stay in your Mac’s Application Support folder. Incomplete files retain a .partial.caf suffix. Deletion removes the file, not backups or copies.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Open Recordings Folder") {
                if let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) {
                    let folder = base.appendingPathComponent("AuralDock/Recordings", isDirectory: true)
                    if FileManager.default.fileExists(atPath: folder.path) { NSWorkspace.shared.open(folder) }
                    else { NSWorkspace.shared.open(base.appendingPathComponent("AuralDock", isDirectory: true)) }
                }
            }.buttonStyle(.bordered)
            if let status = viewModel.recordingStatus {
                Text("Latest: \(status.state.rawValue.capitalized) · \(Int(status.seconds)) seconds").font(.caption)
                if let detail = status.detail { Text(detail).font(.caption).foregroundStyle(.orange) }
                if let url = status.fileURL {
                    HStack {
                        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    }.buttonStyle(.bordered)
                    .confirmationDialog("Delete this recording?", isPresented: $confirmDelete) {
                        Button("Delete Recording", role: .destructive) { viewModel.deletePlaybackRecording(url) }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
        }
    }
}
#endif
