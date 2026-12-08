#if os(macOS)
import AppKit
import CoreAudio
import Foundation
import AuralDockCore

@MainActor
public final class MacAudioRuntime {
    public let backend: AudioBackend
    private var updater: Task<Void, Never>?
    private var queued: Task<Void, Never>?
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var wakeObserver: (any NSObjectProtocol)?
    private var sleepObserver: (any NSObjectProtocol)?
    private var continuation: AsyncStream<BackendSnapshot>.Continuation?
    private var snapshot: BackendSnapshot

    public convenience init(settingsFile: URL? = nil, allowExperimentalMixer: Bool = false) throws {
        let file = try settingsFile ?? FileManager.default.url(for: .applicationSupportDirectory,
                                                              in: .userDomainMask, appropriateFor: nil,
                                                              create: true)
            .appendingPathComponent("AuralDock", isDirectory: true).appendingPathComponent("settings.json")
        try self.init(store: LocalStore(file: file), allowExperimentalMixer: allowExperimentalMixer)
    }

    public init(store: LocalStore, allowExperimentalMixer: Bool = false) {
        let hardware = CoreAudioHAL()
        backend = AudioBackend(hardware: hardware, store: store,
                               mixer: allowExperimentalMixer ? ProcessTapMixer(hal: hardware) : nil)
        snapshot = backend.refresh()
    }

    /// One snapshot consumer per runtime. Retain the runtime until calling shutdown.
    public func updates() -> AsyncStream<BackendSnapshot> {
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: BackendSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        self.continuation = continuation
        continuation.yield(snapshot)
        return stream
    }

    public func start() {
        guard updater == nil else { return }
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyProcessObjectList,
        ]
        for selector in selectors {
            var address = HAL.address(selector)
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor in self?.scheduleRefresh() }
            }
            if AudioObjectAddPropertyListenerBlock(HAL.system, &address, .main, listener) == noErr {
                listeners.append((address, listener))
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleRefresh() }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                try? self.backend.stopMicrophoneNoise()
                self.refresh()
            }
        }
        refresh()
        updater = Task { [weak self] in
            while !Task.isCancelled {
                // Covers per-device availability, playback activity and missed HAL notifications.
                do { try await Task.sleep(for: .milliseconds(500)) }
                catch { break }
                guard let self else { break }
                self.refresh()
            }
        }
    }

    @discardableResult
    public func refresh() -> BackendSnapshot {
        snapshot = backend.refresh()
        continuation?.yield(snapshot)
        return snapshot
    }

    public func shutdown() throws {
        // Leave the retry loop active if teardown fails so bypass can retry cleanup.
        try backend.emergencyBypass()
        updater?.cancel()
        updater = nil
        queued?.cancel()
        queued = nil
        for (var address, block) in listeners {
            AudioObjectRemovePropertyListenerBlock(HAL.system, &address, .main, block)
        }
        listeners.removeAll()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        continuation?.finish()
        continuation = nil
    }

    private func scheduleRefresh() {
        guard updater != nil else { return }
        queued?.cancel()
        queued = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(100)) }
            catch { return }
            self?.refresh()
        }
    }
}
#endif
