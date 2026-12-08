#if os(macOS)
import Foundation
import Darwin
import AuralDockPresentation

private actor AirPodsBatteryWorker {
    enum ReadError: Error { case failed, timeout, oversized }
    func read() throws -> AirPodsBatteryReport {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json", "-timeout", "5"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let input = pipe.fileHandleForReading
        let fd = input.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { throw ReadError.failed }
        defer { try? input.close() }
        try process.run()
        try? pipe.fileHandleForWriting.close()
        defer {
            if process.isRunning {
                process.terminate()
                Thread.sleep(forTimeInterval: 0.1)
                if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
            }
            process.waitUntilExit()
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(7))
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                guard data.count + count <= 1_048_576 else { throw ReadError.oversized }
                data.append(contentsOf: buffer.prefix(count))
            } else if count == 0 {
                if !process.isRunning {
                    guard process.terminationStatus == 0 else { throw ReadError.failed }
                    return try AirPodsBatteryParser.parse(data, sampledAt: .now)
                }
                Thread.sleep(forTimeInterval: 0.025)
            } else if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                Thread.sleep(forTimeInterval: 0.025)
            } else { throw ReadError.failed }
        }
        throw ReadError.timeout
    }
}

@MainActor
final class AirPodsBatteryMonitor {
    private let worker = AirPodsBatteryWorker()
    private weak var model: AuralDockViewModel?
    private var task: Task<Void, Never>?
    private var enabled = false
    private var generation = 0
    private var nextRead = ContinuousClock.now
    private var earliestRead = ContinuousClock.now
    private var lastRoute: String?
    private var lastSuccess: ContinuousClock.Instant?

    func update(viewModel: AuralDockViewModel) {
        model = viewModel
        let requested = viewModel.preferences.airPodsBatteryEnabled == true
        guard requested else {
            if enabled { stop() }
            return
        }
        if !enabled {
            enabled = true; nextRead = .now
        }
        let route = viewModel.currentOutputEndpoint?.id
        if route != lastRoute {
            lastRoute = route
            // Invalidate on route changes, including a same-name reconnect.
            generation += 1
            lastSuccess = nil
            viewModel.publishAirPodsBattery(nil)
            nextRead = .now
        }
        if let lastSuccess, lastSuccess.duration(to: .now) > .seconds(75) {
            self.lastSuccess = nil
            viewModel.publishAirPodsBattery(nil)
        }
        beginIfDue()
    }

    func refreshNow() {
        guard enabled, task == nil else { return }
        // Manual refresh is queued but never bypasses the minimum start interval.
        nextRead = .now
        beginIfDue()
    }
    private func beginIfDue() {
        guard enabled, task == nil, ContinuousClock.now >= nextRead,
              ContinuousClock.now >= earliestRead, let model else { return }
        earliestRead = .now.advanced(by: .seconds(5))
        let epoch = generation
        model.setAirPodsBatteryRefreshing(true)
        task = Task { [weak self, worker] in
            let result = try? await worker.read()
            guard let self else { return }
            self.task = nil
            self.model?.setAirPodsBatteryRefreshing(false)
            guard self.enabled, self.generation == epoch, !Task.isCancelled else { return }
            self.nextRead = .now.advanced(by: .seconds(30))
            self.lastSuccess = result?.available == true ? .now : nil
            self.model?.publishAirPodsBattery(result ?? AirPodsBatteryReport(devices: [], sampledAt: .now, available: false))
        }
    }
    func stop() {
        enabled = false
        generation += 1
        task?.cancel()
        // Keep the task reference until its bounded subprocess finishes.
        lastRoute = nil; lastSuccess = nil
        model?.setAirPodsBatteryRefreshing(false)
        model?.publishAirPodsBattery(nil)
    }
}
#endif
