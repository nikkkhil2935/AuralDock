import Foundation

public struct SpatialSimulation: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var width: Double
    public var crossfeed: Double
    public var ambience: Double
    public init(enabled: Bool = false, width: Double = 1, crossfeed: Double = 0, ambience: Double = 0) {
        self.enabled = enabled
        self.width = width
        self.crossfeed = crossfeed
        self.ambience = ambience
    }
    public var isValid: Bool {
        (0.5...1.8).contains(width) && (0...1).contains(crossfeed) && (0...1).contains(ambience)
    }
    public static let off = SpatialSimulation()
}

public enum SpatialPreset: String, CaseIterable, Identifiable, Sendable {
    case natural, wide, cinema, headphones, focus
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .natural: "Natural stereo"
        case .wide: "Wide stereo"
        case .cinema: "Virtual cinema"
        case .headphones: "Headphone crossfeed"
        case .focus: "Center focus"
        }
    }
    public var configuration: SpatialSimulation {
        switch self {
        case .natural: SpatialSimulation(enabled: true)
        case .wide: SpatialSimulation(enabled: true, width: 1.4)
        case .cinema: SpatialSimulation(enabled: true, width: 1.35, crossfeed: 0.10, ambience: 0.55)
        case .headphones: SpatialSimulation(enabled: true, width: 1, crossfeed: 0.65)
        case .focus: SpatialSimulation(enabled: true, width: 0.75, crossfeed: 0.20)
        }
    }
}
