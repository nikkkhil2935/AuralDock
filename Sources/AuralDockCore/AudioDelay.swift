import Foundation

public struct AudioDelay: Codable, Equatable, Sendable {
    public let milliseconds: Int
    public init(milliseconds: Int = 0) { self.milliseconds = milliseconds }
    public var isValid: Bool { (0...1000).contains(milliseconds) }
    public static let off = AudioDelay()
}

public enum AudioDelayPreset: Int, CaseIterable, Identifiable, Sendable {
    case off = 0, fine = 20, slight = 50, medium = 100, large = 200, extended = 500
    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .off: "No added delay"
        case .fine: "Fine · 20 ms"
        case .slight: "Slight · 50 ms"
        case .medium: "Medium · 100 ms"
        case .large: "Large · 200 ms"
        case .extended: "Extended · 500 ms"
        }
    }
}
