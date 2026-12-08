import Foundation

public enum RaycastRequest: Equatable, Sendable {
    case gain(bundle: String, profile: String, percent: Int)
    case mute(bundle: String, profile: String, muted: Bool)
    case route(direction: String, uid: String)
    case profile(id: String)
    case meeting(enabled: Bool)
    case muteMicrophones
    case refresh

    public static func parse(_ url: URL, host: String = "raycast") -> Self? {
        guard ["raycast", "mcp"].contains(host) else { return nil }
        guard url.absoluteString.utf8.count <= 4096,
              let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "auraldock", c.host == host, c.path == "/v1",
              c.user == nil, c.password == nil, c.port == nil, c.fragment == nil,
              let items = c.queryItems, items.count <= 4 else { return nil }
        var fields: [String: String] = [:]
        for item in items {
            guard let value = item.value, !value.isEmpty, value.utf8.count <= 512,
                  !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                  fields[item.name] == nil else { return nil }
            fields[item.name] = value
        }
        func keys(_ expected: Set<String>) -> Bool { Set(fields.keys) == expected }
        switch fields["op"] {
        case "gain":
            guard keys(["op","bundle","profile","percent"]), let b = fields["bundle"], let p = fields["profile"],
                  let raw = fields["percent"], raw.utf8.allSatisfy({ (48...57).contains($0) }),
                  let n = Int(raw), (0...100).contains(n) else { return nil }
            return .gain(bundle: b, profile: p, percent: n)
        case "mute":
            guard keys(["op","bundle","profile","muted"]), let b = fields["bundle"], let p = fields["profile"],
                  let value = fields["muted"], ["true","false"].contains(value) else { return nil }
            return .mute(bundle: b, profile: p, muted: value == "true")
        case "route":
            guard keys(["op","direction","uid"]), let direction = fields["direction"],
                  ["input","output"].contains(direction), let uid = fields["uid"] else { return nil }
            return .route(direction: direction, uid: uid)
        case "profile":
            guard keys(["op","id"]), let id = fields["id"] else { return nil }
            return .profile(id: id)
        case "meeting":
            guard keys(["op","enabled"]), let value = fields["enabled"], ["true","false"].contains(value) else { return nil }
            return .meeting(enabled: value == "true")
        case "mute-microphones": return keys(["op"]) ? .muteMicrophones : nil
        case "refresh": return keys(["op"]) ? .refresh : nil
        default: return nil
        }
    }
}

public struct RaycastSnapshot: Codable, Equatable, Sendable {
    public struct App: Codable, Equatable, Sendable {
        public let bundle: String
        public let name: String
        public let percent: Int
        public let muted, armed: Bool
        public let health: String?
        public init(bundle: String, name: String, percent: Int, muted: Bool, armed: Bool, health: String? = nil) {
            self.bundle = bundle; self.name = name; self.percent = percent; self.muted = muted; self.armed = armed; self.health = health
        }
    }
    public struct Device: Codable, Equatable, Sendable {
        public let uid, name, direction: String
        public let selected: Bool
        public init(uid: String, name: String, direction: String, selected: Bool) {
            self.uid = uid; self.name = name; self.direction = direction; self.selected = selected
        }
    }
    public struct Preset: Codable, Equatable, Sendable {
        public let id, name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }
    public let version: Int
    public let updatedAt: Double
    public let profileID: String
    public let meeting, bypassed: Bool
    public let allowChanges: Bool?
    public let mixerAvailable: Bool?
    public let inventoryAvailable: Bool?
    public let apps: [App]
    public let devices: [Device]
    public let profiles: [Preset]
    public init(updatedAt: Double, profileID: String, meeting: Bool, bypassed: Bool,
                apps: [App], devices: [Device], profiles: [Preset],
                allowChanges: Bool? = nil, mixerAvailable: Bool? = nil, inventoryAvailable: Bool? = nil) {
        version = 1; self.updatedAt = updatedAt; self.profileID = profileID
        self.meeting = meeting; self.bypassed = bypassed
        self.apps = apps; self.devices = devices; self.profiles = profiles
        self.allowChanges = allowChanges; self.mixerAvailable = mixerAvailable; self.inventoryAvailable = inventoryAvailable
    }
}
