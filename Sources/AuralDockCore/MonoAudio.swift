import Foundation

public enum MonoAudioMode: UInt32, Codable, CaseIterable, Sendable {
    case stereo = 0, mix = 1, left = 2, right = 3
    public var title: String {
        switch self {
        case .stereo: "Stereo (off)"
        case .mix: "Mix both channels"
        case .left: "Left to both"
        case .right: "Right to both"
        }
    }
}

public struct MonoAudio: Codable, Equatable, Sendable {
    public var mode: MonoAudioMode
    public var rightWeight: Double
    public init(mode: MonoAudioMode = .stereo, rightWeight: Double = 0.5) {
        self.mode = mode
        self.rightWeight = rightWeight
    }
    public var isValid: Bool { (0...1).contains(rightWeight) }
    public static let off = MonoAudio()
}
