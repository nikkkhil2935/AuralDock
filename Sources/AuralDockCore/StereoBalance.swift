import Foundation

public struct StereoBalance: Codable, Equatable, Sendable {
    public var left: Double
    public var right: Double
    public init(left: Double = 1, right: Double = 1) {
        self.left = left
        self.right = right
    }
    public var isValid: Bool { (0...1).contains(left) && (0...1).contains(right) }
    public static let center = StereoBalance()

    /// A conventional balance (not pan) attenuates only the opposite channel.
    public init(position: Double) {
        let p = position.isFinite ? min(1, max(-1, position)) : 0
        self.init(left: 1 - max(0, p), right: 1 + min(0, p))
    }

    /// Relative balance is undefined when both channels are silent.
    public var position: Double {
        guard isValid, max(left, right) > 0 else { return 0 }
        return (right - left) / max(left, right)
    }
}
