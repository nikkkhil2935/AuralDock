#if os(macOS)
import AppKit
import Foundation
import Observation
import Darwin
import AuralDockPresentation

// Only fixed, supported scripting dictionaries are used. Track text is data,
// never interpolated into executable scripts.
private actor NotchMediaWorker {
    func read(_ provider: NotchMediaProvider) throws -> NotchMediaTrack? {
        let script = """
        var app = Application('\(provider.rawValue)');
        if (!app.running()) { JSON.stringify(null); }
        else {
            var state = String(app.playerState());
            var result = null;
            try {
                var track = app.currentTrack();
                var title = String(track.name());
                var artist = String(track.artist());
                var artwork = null;
                if ('\(provider.rawValue)' === 'com.spotify.client') {
                    try { artwork = String(track.artworkUrl()); } catch (_) {}
                }
                result = {title: title, artist: artist, playing: state === 'playing', artworkURL: artwork};
            } catch (_) {}
            JSON.stringify(result);
        }
        """
        let data = try execute(["-l", "JavaScript", "-e", script])
        return try JSONDecoder().decode(NotchMediaTrack?.self, from: data)
    }

    func command(_ command: NotchMediaCommand, provider: NotchMediaProvider) throws {
        let script = """
        var app = Application('\(provider.rawValue)');
        if (app.running()) { app.\(command.rawValue)(); }
        """
        _ = try execute(["-l", "JavaScript", "-e", script])
    }

    func musicArtwork() -> Data? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            let file = folder.appendingPathComponent("cover")
            let script = """
            on run argv
                if application id "com.apple.Music" is not running then return
                with timeout of 2 seconds
                    tell application id "com.apple.Music"
                        if (count of artworks of current track) is 0 then return
                        set coverData to raw data of artwork 1 of current track
                    end tell
                    set handle to open for access POSIX file (item 1 of argv) with write permission
                    try
                        set eof handle to 0
                        write coverData to handle
                        close access handle
                    on error messageText number errorNumber
                        try
                            close access handle
                        end try
                        error messageText number errorNumber
                    end try
                end timeout
            end run
            """
            _ = try execute(["-e", script, file.path])
            let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
            guard (1...3_000_000).contains(size) else { return nil }
            return try Data(contentsOf: file)
        } catch { return nil }
    }

    private enum WorkerError: Error { case timeout, failed, oversized }
    private func execute(_ arguments: [String]) throws -> Data {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("stdout")
        guard FileManager.default.createFile(atPath: output.path, contents: nil,
                                            attributes: [.posixPermissions: 0o600]) else { throw WorkerError.failed }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = arguments
        process.standardOutput = handle
        process.standardError = FileHandle.nullDevice
        try process.run()
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while process.isRunning && ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            Thread.sleep(forTimeInterval: 0.15)
            if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            throw WorkerError.timeout
        }
        guard process.terminationStatus == 0 else { throw WorkerError.failed }
        let size = (try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= 65_536 else { throw WorkerError.oversized }
        return try Data(contentsOf: output)
    }
}

@MainActor
@Observable
final class NotchMediaController {
    private let worker = NotchMediaWorker()
    private var unavailable: Set<NotchMediaProvider> = []
    private var generation = 0
    private(set) var provider: NotchMediaProvider?
    private(set) var track: NotchMediaTrack?
    private(set) var artwork: Data?
    private(set) var hasUnavailablePlayer = false
    private(set) var isBusy = false

    func reset(clearUnavailable: Bool) {
        generation += 1
        if clearUnavailable { unavailable = [] }
        provider = nil
        track = nil
        artwork = nil
        hasUnavailablePlayer = !unavailable.isEmpty
        isBusy = false
    }

    func poll() async {
        guard !isBusy else { return }
        let epoch = generation
        isBusy = true
        defer { if epoch == generation { isBusy = false } }
        let running = Set(NotchMediaProvider.allCases.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty
        })
        unavailable.formIntersection(running)
        var tracks: [NotchMediaProvider: NotchMediaTrack] = [:]
        for source in NotchMediaProvider.allCases where running.contains(source) && !unavailable.contains(source) {
            do {
                if let value = try await worker.read(source) { tracks[source] = value }
                guard epoch == generation, !Task.isCancelled else { return }
            } catch {
                guard epoch == generation, !Task.isCancelled else { return }
                unavailable.insert(source)
            }
        }
        let active = Set(tracks.compactMap { $0.value.playing ? $0.key : nil })
        let next = SmartNotchPolicy.preferredProvider(running: Set(tracks.keys), playing: active, previous: provider)
        let current = next.flatMap { tracks[$0] }
        guard epoch == generation, !Task.isCancelled else { return }
        let artworkChanged = provider != next || track?.title != current?.title || track?.artist != current?.artist
        provider = next
        track = current
        hasUnavailablePlayer = !unavailable.isEmpty
        if artworkChanged {
            artwork = nil
            if next == .music, current != nil {
                let image = await worker.musicArtwork()
                guard epoch == generation, !Task.isCancelled else { return }
                artwork = image
            }
        }
    }

    func send(_ command: NotchMediaCommand) async {
        guard let provider, !isBusy, !NSRunningApplication.runningApplications(withBundleIdentifier: provider.rawValue).isEmpty else { return }
        let epoch = generation
        isBusy = true
        do { try await worker.command(command, provider: provider) }
        catch {
            guard epoch == generation else { return }
            unavailable.insert(provider)
            hasUnavailablePlayer = true
        }
        guard epoch == generation else { return }
        isBusy = false
        await poll()
    }
}
#endif
