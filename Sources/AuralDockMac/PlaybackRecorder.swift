#if os(macOS)
import Foundation
import AVFoundation
import AudioDSP
import AuralDockCore

@MainActor
final class PlaybackRecorder {
    private struct Active {
        let bundleID: String
        let ring: OpaquePointer
        let rate: Double
        let url: URL
        var file: AVAudioFile?
        let buffer: AVAudioPCMBuffer
        var frames: Int64 = 0
        let startedAt = ContinuousClock.now
    }
    private var active: Active?
    private var drainTask: Task<Void, Never>?
    private var last: PlaybackRecordingStatus?
    private let chunk = 4096
    var activeBundleID: String? { active?.bundleID }
    var status: PlaybackRecordingStatus? {
        if let a = active {
            return PlaybackRecordingStatus(bundleID: a.bundleID, state: .recording, seconds: Double(a.frames) / a.rate)
        }
        return last
    }

    private func folder() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("AuralDock", isDirectory: true).appendingPathComponent("Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let info = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw BackendError.unsupported }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        return dir
    }

    func start(bundleID: String, ring: OpaquePointer, rate: Double) throws {
        guard active == nil, ad_record_quiescent(ring), rate.isFinite, (32000...192000).contains(rate),
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk)) else {
            throw BackendError.unsupported
        }
        let dir = try folder()
        let url = dir.appendingPathComponent(UUID().uuidString + ".partial.caf")
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            guard ad_record_start(ring) else { throw BackendError.verificationFailed }
            active = Active(bundleID: bundleID, ring: ring, rate: rate, url: url, file: file, buffer: buffer)
            last = nil
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        drainTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                guard let self, self.active != nil else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        do {
            try drain()
            if let a = active, ad_record_dropped(a.ring) > 0 {
                stop(reason: "Recording buffer overflow")
            } else if let a = active, a.frames >= limit(a.rate) || a.startedAt.duration(to: .now) >= .seconds(1800) {
                stop(reason: nil)
            }
        } catch { finish(reason: "Audio file write failed", drainRemaining: false) }
    }

    private func limit(_ rate: Double) -> Int64 {
        // Maximum 30 minutes or 256 MiB of float stereo samples.
        min(Int64(rate * 1800), 256 * 1024 * 1024 / 8)
    }

    private func drain() throws {
        guard var a = active, let file = a.file else { return }
        defer { active = a }
        for _ in 0..<64 {
            let remaining = max(0, limit(a.rate) - a.frames)
            guard remaining > 0 else { return }
            let maxFrames = min(chunk, Int(remaining))
            a.buffer.frameLength = AVAudioFrameCount(maxFrames)
            let audioBuffer = a.buffer.mutableAudioBufferList.pointee.mBuffers
            guard audioBuffer.mNumberChannels == 2, audioBuffer.mDataByteSize >= UInt32(maxFrames * 8),
                  let samples = audioBuffer.mData?.assumingMemoryBound(to: Float.self) else { throw BackendError.unsupported }
            let count = ad_record_read(a.ring, samples, maxFrames)
            guard count > 0 else { return }
            a.buffer.frameLength = AVAudioFrameCount(count)
            try file.write(from: a.buffer)
            a.frames += Int64(count)
        }
    }

    func stop(reason: String? = nil) {
        finish(reason: reason, drainRemaining: true)
    }

    private func finish(reason: String?, drainRemaining: Bool) {
        guard let ring = active?.ring else { return }
        drainTask?.cancel()
        drainTask = nil
        ad_record_stop(ring)
        // A callback that began before stop can finish its one bounded copy.
        // Wait on the control thread only, never the real-time thread.
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(20))
        while !ad_record_quiescent(ring) && ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.001)
        }
        var problem = reason
        if !ad_record_quiescent(ring) { problem = "Recording stopped before final buffer completed" }
        if drainRemaining {
            do { try drain() } catch { problem = "Audio file write failed" }
        }
        if ad_record_dropped(ring) > 0 { problem = "Recording buffer overflow" }
        guard var final = active else { return }
        // Release every AVAudioFile reference before renaming.
        final.file = nil
        active = nil
        var destination = final.url
        if final.frames == 0 {
            try? FileManager.default.removeItem(at: final.url)
            last = PlaybackRecordingStatus(bundleID: final.bundleID, state: .failed, seconds: 0, detail: problem ?? "No audio recorded")
            return
        }
        if problem == nil {
            let target = final.url.deletingPathExtension().deletingPathExtension().appendingPathExtension("caf")
            do { try FileManager.default.moveItem(at: final.url, to: target); destination = target }
            catch { problem = "Could not finalize filename; partial file retained" }
        }
        last = PlaybackRecordingStatus(bundleID: final.bundleID, state: problem == nil ? .saved : .incomplete,
                                        seconds: Double(final.frames) / final.rate, fileURL: destination, detail: problem)
    }

    func delete(_ url: URL) throws {
        let dir = try folder().standardizedFileURL
        let candidate = url.standardizedFileURL
        let stem = candidate.deletingPathExtension().lastPathComponent.replacingOccurrences(of: ".partial", with: "")
        guard candidate.deletingLastPathComponent().path == dir.path, candidate.pathExtension == "caf",
              UUID(uuidString: stem) != nil, active?.url != candidate,
              try candidate.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]).isSymbolicLink != true,
              try candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw BackendError.unsupported
        }
        try FileManager.default.removeItem(at: candidate)
        if last?.fileURL == candidate { last = nil }
    }
}
#endif
