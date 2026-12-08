import Foundation

public struct ConflictProcess: Equatable, Sendable {
    public let pid: Int32
    public let bundleID: String?
    public let name: String?
    public init(pid: Int32, bundleID: String?, name: String? = nil) {
        self.pid = pid; self.bundleID = bundleID; self.name = name
    }
}

public struct ConflictTarget: Equatable, Hashable, Sendable {
    public let uid: String
    public let direction: Direction
    public init(uid: String, direction: Direction) {
        self.uid = uid; self.direction = direction
    }
}

public struct ConflictDeviceObservation: Equatable, Sendable {
    public let target: ConflictTarget
    /// -1 = explicitly unowned; positive = owner PID; nil/other = unknown.
    public let ownerPID: Int32?
    public init(target: ConflictTarget, ownerPID: Int32?) {
        self.target = target; self.ownerPID = ownerPID
    }
}

public struct AudioConflictFinding: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case exclusiveAccess, utilityRunning, virtualDefault, sharedVirtualRoute, unavailableRoute
    }
    public enum Evidence: String, Sendable {
        case observed, possible
    }
    public let id: String
    public let kind: Kind
    public let evidence: Evidence
    public let title: String
    public let detail: String
    public let recommendation: String
}

public struct AudioConflictReport: Equatable, Sendable {
    public let sampledAt: Date
    public let inventoryAvailable, processInventoryAvailable: Bool
    public let targetCount, checkedCount, unknownOwnershipCount: Int
    public let virtualDeviceNames: [String]
    public let findings: [AudioConflictFinding]
}

public enum AudioConflictDetector {
    // Exact bundle identifiers only. These are compatibility hints, not trust
    // checks, proof that a utility is processing sound, or a denylist.
    public static let knownUtilities: [String: String] = [
        "com.rogueamoeba.soundsource": "SoundSource",
        "com.rogueamoeba.loopback": "Loopback",
        "com.rogueamoeba.audiohijack": "Audio Hijack",
        "com.rogueamoeba.audiohijack3": "Audio Hijack",
        "com.bitgapp.eqmac": "eqMac",
        "com.bearisdriving.bgm.app": "Background Music"
    ]

    public static func targets(inventory: Inventory?, profile: Profile, armed: Set<String>,
                               managed: [String: [String]], microphoneSource: String? = nil,
                               microphoneDestination: String? = nil) -> [ConflictTarget] {
        guard let inventory else { return [] }
        var result: [ConflictTarget] = []
        var seen = Set<ConflictTarget>()
        func add(_ uid: String?, _ direction: Direction) {
            guard let uid else { return }
            let target = ConflictTarget(uid: uid, direction: direction)
            if seen.insert(target).inserted { result.append(target) }
        }
        add(inventory.routes.input, .input)
        add(inventory.routes.output, .output)
        add(microphoneSource, .input)
        add(microphoneDestination, .output)
        for bundle in armed.sorted() {
            let mix = profile.appMixes[bundle]
            add(mix?.outputUID, .output)
            for uid in mix?.additionalOutputUIDs ?? [] { add(uid, .output) }
            for uid in managed[bundle] ?? [] { add(uid, .output) }
        }
        return result
    }

    public static func evaluate(inventory: Inventory?, processes: [AudioProcess]?,
                                runningApps: [ConflictProcess], observations: [ConflictDeviceObservation],
                                targetCount: Int, selfPID: Int32, at date: Date) -> AudioConflictReport {
        var findings: [AudioConflictFinding] = []
        var unknown = 0
        // PID labels are advisory: a process may exit or a PID may be reused.
        var names: [Int32: String] = [:]
        for app in runningApps where app.pid > 0 {
            if let name = app.name, !name.isEmpty { names[app.pid] = String(name.prefix(120)) }
        }
        for process in processes ?? [] where names[process.pid] == nil {
            names[process.pid] = process.bundleID.map { String($0.prefix(120)) }
        }
        var seen = Set<ConflictTarget>()
        for item in observations.prefix(32) where seen.insert(item.target).inserted {
            let t = item.target
            let key = t.direction.rawValue + ":" + t.uid
            guard let endpoint = inventory?.endpoint(t.uid, for: t.direction) else {
                unknown += 1
                findings.append(.init(id: "unavailable:" + key, kind: .unavailableRoute, evidence: .observed,
                    title: "Selected \(t.direction.rawValue) route unavailable",
                    detail: "The selected or managed endpoint was not available in this inventory.",
                    recommendation: "Reconnect the device or select an available route in Devices."))
                continue
            }
            guard let pid = item.ownerPID, pid == -1 || pid > 0 else { unknown += 1; continue }
            if pid > 0 && pid != selfPID {
                let owner = names[pid].map { "\($0) (PID \(pid))" } ?? "PID \(pid)"
                findings.append(.init(id: "owner:" + key, kind: .exclusiveAccess, evidence: .observed,
                    title: "Exclusive access · \(endpoint.name)",
                    detail: "Core Audio reported \(owner) as the exclusive owner of this device at scan time.",
                    recommendation: "Finish audio work in the owning application and release its exclusive device mode, or choose another device. Rescan afterward."))
            }
        }
        // Running utilities are only informational; co-existence is supported.
        let bundleIDs = Set(runningApps.filter { $0.pid > 0 && $0.pid != selfPID }.compactMap(\.bundleID) +
            (processes ?? []).filter { $0.pid > 0 && $0.pid != selfPID }.compactMap(\.bundleID))
        var utilities = Set<String>()
        for bundle in bundleIDs.sorted() {
            guard let utility = knownUtilities[bundle.lowercased()], utilities.insert(utility).inserted else { continue }
            findings.append(.init(id: "utility:" + utility, kind: .utilityRunning, evidence: .possible,
                title: "\(utility) running",
                detail: "A recognized audio utility is present. Its active routing or effect settings are not known.",
                recommendation: "If you notice glitches or duplicate processing, review both applications' routing and effects. Do not quit an active recording or call just because this appears."))
        }
        if let inventory {
            let input = inventory.endpoint(inventory.routes.input, for: .input)
            let output = inventory.endpoint(inventory.routes.output, for: .output)
            for (direction, endpoint) in [(Direction.input,input),(Direction.output,output)] {
                if let endpoint, endpoint.transport == .virtual {
                    findings.append(.init(id: "virtual:" + direction.rawValue, kind: .virtualDefault, evidence: .observed,
                        title: "Virtual default \(direction.rawValue) · \(endpoint.name)",
                        detail: "A virtual device is selected as the system default. This may be intentional.",
                        recommendation: "Check the intended signal path and choose physical speakers or the intended receiving input if routing is incorrect."))
                }
            }
            if let input, let output, input.id == output.id, input.transport == .virtual {
                findings.append(.init(id: "feedback", kind: .sharedVirtualRoute, evidence: .possible,
                    title: "Possible virtual feedback path",
                    detail: "Default input and output refer to the same virtual device. A feedback loop is not proven.",
                    recommendation: "Check monitoring and return paths in receiving apps; stop unintended forwarding or use separate input and output devices."))
            }
        }
        return AudioConflictReport(sampledAt: date, inventoryAvailable: inventory != nil,
            processInventoryAvailable: processes != nil, targetCount: targetCount,
            checkedCount: seen.count, unknownOwnershipCount: unknown,
            virtualDeviceNames: (inventory?.devices ?? []).filter { $0.isAlive && $0.transport == .virtual }
                .map(\.name).sorted().prefix(32).map { $0 }, findings: findings)
    }
}
