import Foundation

public struct Settings: Codable, Equatable, Sendable {
    public var activeProfileID = "work"
    public var contextProfileRules: [ContextProfileRule]?
    public var profiles = Profile.templates
    public var favoriteOutputs: Set<String> = []
    public var pinnedApps: Set<String>?
    public var onboardingCompletedAt: Date?
    public var savedEqualizers: [SavedEqualizer]?
    public var incidentRetentionDays = 7

    public init() {}

    public var activeProfile: Profile? { profiles.first { $0.id == activeProfileID } }

    var isValid: Bool {
        activeProfile != nil && Set(profiles.map(\.id)).count == profiles.count &&
        (contextProfileRules?.count ?? 0) <= 64 &&
        Set((contextProfileRules ?? []).map(\.id)).count == (contextProfileRules?.count ?? 0) &&
        (contextProfileRules?.allSatisfy { rule in rule.isValid && profiles.contains(where: { $0.id == rule.profileID }) } ?? true) &&
        profiles.allSatisfy(\.isValid) && (0...90).contains(incidentRetentionDays) &&
        (savedEqualizers?.count ?? 0) <= 128 &&
        (savedEqualizers?.allSatisfy { !$0.name.isEmpty && $0.equalizer.isValid } ?? true)
    }
}

public struct Incident: Codable, Equatable, Identifiable, Sendable {
    public enum Code: String, Codable, Sendable {
        case inputChanged = "INPUT_CHANGED"
        case inputMissing = "INPUT_MISSING"
        case outputMissing = "OUTPUT_MISSING"
        case bluetoothQualityRisk = "BT_QUALITY_RISK"
        case tapError = "TAP_ERROR"
        case permissionDenied = "PERMISSION_DENIED"
        case routeConflict = "ROUTE_CONFLICT"
    }

    public enum Result: String, Codable, Sendable {
        case observed, restored, approvedFallback, held, failed, unknown
    }

    public let id: UUID
    public let at: Date
    public let code: Code
    public let result: Result
    public let direction: Direction?
    public let observedTransport: Transport?
    public let targetTransport: Transport?
}

@MainActor
public final class LocalStore {
    private struct Document: Codable {
        var version = 1
        var settings = Settings()
        var incidents: [Incident] = []
    }

    private let file: URL?
    private var document: Document
    public var settings: Settings { document.settings }

    public init(file: URL? = nil) throws {
        self.file = file
        if let file, FileManager.default.fileExists(atPath: file.path) {
            let saved = try JSONDecoder().decode(Document.self, from: Data(contentsOf: file))
            guard saved.version == 1, saved.settings.isValid else {
                throw BackendError.invalidSettings
            }
            document = saved
        } else {
            document = Document()
        }
    }

    public func update(_ settings: Settings, at date: Date = .now) throws {
        guard settings.isValid else { throw BackendError.invalidSettings }
        var next = document
        next.settings = settings
        next.incidents = retained(next.incidents, days: settings.incidentRetentionDays, at: date)
        try commit(next)
    }

    public func incidents(at date: Date = .now) -> [Incident] {
        retained(document.incidents, days: settings.incidentRetentionDays, at: date)
    }

    func record(_ code: Incident.Code, _ result: Incident.Result, direction: Direction?,
                observed: Transport?, target: Transport?, at date: Date) throws {
        var next = document
        next.incidents = incidents(at: date)
        if settings.incidentRetentionDays > 0 {
            let last = next.incidents.last
            if last?.code == code, last?.result == result, last?.direction == direction,
               last?.observedTransport == observed, last?.targetTransport == target,
               let last, abs(date.timeIntervalSince(last.at)) < 30 { return }
            next.incidents.append(Incident(id: UUID(), at: date, code: code, result: result,
                                           direction: direction, observedTransport: observed,
                                           targetTransport: target))
            next.incidents = Array(next.incidents.suffix(1_000))
        }
        if next.incidents != document.incidents { try commit(next) }
    }

    func prune(at date: Date) throws {
        let kept = incidents(at: date)
        guard kept != document.incidents else { return }
        var next = document
        next.incidents = kept
        try commit(next)
    }

    public func clearIncidents() throws {
        var next = document
        next.incidents = []
        try commit(next)
    }

    public func exportIncidents(at date: Date = .now) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(incidents(at: date))
    }

    private func retained(_ records: [Incident], days: Int, at date: Date) -> [Incident] {
        guard days > 0 else { return [] }
        let cutoff = date.addingTimeInterval(-Double(days) * 86_400)
        return records.filter { $0.at >= cutoff }
    }

    private func commit(_ next: Document) throws {
        if let file {
            let folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
        }
        document = next
    }
}
