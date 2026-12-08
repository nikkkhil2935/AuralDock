import Foundation

public struct BassEnhancement: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var frequency: Double
    public var bassDB: Double
    public var subDB: Double
    public init(enabled: Bool = false, frequency: Double = 100, bassDB: Double = 3, subDB: Double = 0) {
        self.enabled = enabled; self.frequency = frequency; self.bassDB = bassDB; self.subDB = subDB
    }
    public var isValid: Bool {
        (60...180).contains(frequency) && (0...9).contains(bassDB) && (0...6).contains(subDB)
    }
    public static let off = BassEnhancement()
}

public enum BassPreset: String, CaseIterable, Identifiable, Sendable {
    case subtle, punch, deep, cinema, warm
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .subtle: "Subtle"
        case .punch: "Punch"
        case .deep: "Deep Bass"
        case .cinema: "Cinema"
        case .warm: "Warm"
        }
    }
    public var configuration: BassEnhancement {
        switch self {
        case .subtle: BassEnhancement(enabled: true, frequency: 90, bassDB: 2)
        case .punch: BassEnhancement(enabled: true, frequency: 150, bassDB: 5)
        case .deep: BassEnhancement(enabled: true, frequency: 75, bassDB: 4, subDB: 5)
        case .cinema: BassEnhancement(enabled: true, frequency: 100, bassDB: 4, subDB: 3)
        case .warm: BassEnhancement(enabled: true, frequency: 180, bassDB: 3, subDB: 1)
        }
    }
}
