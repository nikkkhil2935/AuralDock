import Foundation
import Observation

@MainActor
@Observable
public final class AudioUsageSession {
    public private(set) var history = AudioUsageHistory()
    public private(set) var error: String?
    public private(set) var enabled = false
    private let file: URL?
    private var configured = false
    private var retention = 30
    private var accumulator = AudioUsageAccumulator()
    private var dirty = false
    private var deletionPending = false
    private var lastSave = ContinuousClock.now
    private static let maxBytes = 4_194_304

    public init(file: URL? = nil) { self.file = file }

    public func configure(enabled requested: Bool, retentionDays: Int, at date: Date) {
        retention = retentionDays == 7 ? 7 : 30
        if !configured || enabled != requested {
            configured = true
            enabled = requested
            accumulator.disconnect()
            history = AudioUsageHistory()
            dirty = false
            error = nil
            do {
                if requested {
                    if deletionPending { try erase(); deletionPending = false }
                    else { try load() }
                } else {
                    deletionPending = true
                    try erase()
                    deletionPending = false
                }
            } catch { self.error = "Usage history could not be \(deletionPending ? "deleted" : "loaded"). Reset history to retry." }
        }
        guard enabled, error == nil else { return }
        var pruned = history
        pruned.prune(days: retention, at: date)
        if pruned != history { history = pruned; dirty = true; flush() }
    }

    public func observe(_ observation: AudioUsageObservation, at date: Date, monotonic: ContinuousClock.Instant) {
        guard enabled, error == nil else { accumulator.disconnect(); return }
        var next = history
        accumulator.observe(observation, at: date, monotonic: monotonic, history: &next)
        if next != history { history = next; dirty = true }
        if lastSave.duration(to: monotonic) >= .seconds(30) { flush() }
    }

    public func disconnect() { accumulator.disconnect() }
    public func reset() {
        accumulator.disconnect()
        history = AudioUsageHistory()
        dirty = false
        error = nil
        deletionPending = true
        do { try erase(); deletionPending = false }
        catch { self.error = "Usage history could not be deleted. No new data will be saved until reset succeeds." }
    }
    public func flush() {
        lastSave = .now
        guard enabled, dirty, error == nil else { return }
        do {
            if let file {
                try ensureDirectory(file)
                let data = try JSONEncoder().encode(history)
                guard history.isValid, data.count <= Self.maxBytes else { throw StorageError.invalid }
                try data.write(to: file, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            dirty = false
        } catch {
            self.error = "Usage history could not be saved. Tracking paused until reset."
            accumulator.disconnect()
        }
    }

    private enum StorageError: Error { case invalid }
    private func ensureDirectory(_ file: URL) throws {
        let folder = file.deletingLastPathComponent()
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.path) {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        let attrs = try fm.attributesOfItem(atPath: folder.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              let mode = attrs[.posixPermissions] as? NSNumber,
              mode.intValue & 0o077 == 0 else { throw StorageError.invalid }
    }
    private func load() throws {
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        try ensureDirectory(file)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let mode = attrs[.posixPermissions] as? NSNumber, mode.intValue & 0o077 == 0,
              let size = attrs[.size] as? NSNumber, size.intValue <= Self.maxBytes else { throw StorageError.invalid }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.maxBytes + 1) ?? Data()
        guard data.count <= Self.maxBytes else { throw StorageError.invalid }
        let decoded = try JSONDecoder().decode(AudioUsageHistory.self, from: data)
        guard decoded.isValid else { throw StorageError.invalid }
        history = decoded
    }
    private func erase() throws {
        guard let file else { return }
        let folder = file.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try ensureDirectory(file)
        do { try FileManager.default.removeItem(at: file) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError {}
    }
}
