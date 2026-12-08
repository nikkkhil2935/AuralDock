#if os(macOS)
import Foundation
import Security
import Darwin
import AuralDockCore

enum AudioUnitProbeRunner {
    enum Failure: LocalizedError {
        case missing, unsigned, request, failed, timeout, invalid, busy
        var errorDescription: String? {
            switch self {
            case .missing: "The signed AU probe helper is not packaged in this build."
            case .unsigned: "The probe helper could not be verified against the app's signing team."
            case .request: "Invalid effect chain."
            case .failed: "Plugin probe failed or crashed. Live playback was not changed."
            case .timeout: "Plugin probe timed out. Live playback was not changed."
            case .invalid: "Invalid probe result. Live playback was not changed."
            case .busy: "Another Audio Unit probe is already running."
            }
        }
    }

    static func teamID(_ url: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let data = info as? [String: Any] else { return nil }
        return data[kSecCodeInfoTeamIdentifier as String] as? String
    }

    static func run(_ chain: AudioUnitChain) throws -> AudioUnitProbeResult {
        guard chain.isValid, !chain.stages.isEmpty else { throw Failure.request }
        let root = Bundle.main.bundleURL.standardizedFileURL
        let helper = root.appendingPathComponent("Contents/Helpers/auraldock-au-probe")
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw Failure.missing }
        guard helper.resolvingSymlinksInPath() == helper.standardizedFileURL,
              let team = teamID(root), !team.isEmpty, teamID(helper) == team else { throw Failure.unsigned }
        let argument = try JSONEncoder().encode(chain).base64EncodedString()
        guard argument.utf8.count <= 65536 else { throw Failure.request }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = helper
        process.arguments = [argument]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let input = pipe.fileHandleForReading
        let fd = input.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { throw Failure.failed }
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
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while ContinuousClock.now < deadline {
            let n = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if n > 0 {
                guard data.count+n <= 524288 else { throw Failure.invalid }
                data.append(contentsOf: buffer.prefix(n))
            } else if n == 0 {
                if !process.isRunning {
                    guard process.terminationStatus == 0, process.terminationReason == .exit else { throw Failure.failed }
                    guard let result = try? JSONDecoder().decode(AudioUnitProbeResult.self, from: data),
                          result.matches(chain) else { throw Failure.invalid }
                    return result
                }
                Thread.sleep(forTimeInterval: 0.025)
            } else if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                Thread.sleep(forTimeInterval: 0.025)
            } else { throw Failure.failed }
        }
        throw Failure.timeout
    }
}

// One active probe across all view instances and profiles.
actor AudioUnitProbeGate {
    static let shared = AudioUnitProbeGate()
    private var active = false
    func run(_ chain: AudioUnitChain) async throws -> AudioUnitProbeResult {
        guard !active else { throw AudioUnitProbeRunner.Failure.busy }
        active = true
        defer { active = false }
        return try await Task.detached(priority: .utility) { try AudioUnitProbeRunner.run(chain) }.value
    }
}
#endif
