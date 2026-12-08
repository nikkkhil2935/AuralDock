import Foundation

public struct SavedEqualizer: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public let equalizer: Equalizer

    public init(name: String, equalizer: Equalizer) {
        self.id = UUID()
        self.name = name
        self.equalizer = equalizer
    }
}

public enum HeadphoneCorrection {
    public static func parseParametricEQ(_ text: String) throws -> Equalizer {
        guard text.utf8.count <= 65_536 else { throw BackendError.invalidSettings }
        var filters: [EQFilter] = []
        var preamp: Double?
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard let first = parts.first?.lowercased() else { continue }
            if first == "preamp:" {
                guard parts.count >= 2, let gain = Double(parts[1]), (-40...12).contains(gain) else {
                    throw BackendError.invalidSettings
                }
                preamp = gain
            } else if first == "filter" {
                guard parts.count >= 4 else { throw BackendError.invalidSettings }
                if parts[2].uppercased() == "OFF" { continue }
                guard parts[2].uppercased() == "ON" else { throw BackendError.invalidSettings }
                let kind: EQFilter.Kind
                switch parts[3].uppercased() {
                case "PK": kind = .peak
                case "LS", "LSC": kind = .lowShelf
                case "HS", "HSC": kind = .highShelf
                default: throw BackendError.unsupported
                }
                guard let frequency = value(after: "Fc", in: parts),
                      let gain = value(after: "Gain", in: parts),
                      let quality = value(after: "Q", in: parts),
                      filters.count < 16 else { throw BackendError.invalidSettings }
                let filter = EQFilter(kind: kind, frequency: frequency, gain: gain, quality: quality)
                guard filter.isValid else { throw BackendError.invalidSettings }
                filters.append(filter)
            }
        }
        guard !filters.isEmpty else { throw BackendError.invalidSettings }
        return Equalizer(bypassed: false, correction: filters, preamp: preamp)
    }

    private static func value(after key: String, in parts: [Substring]) -> Double? {
        guard let index = parts.firstIndex(where: { $0.caseInsensitiveCompare(key) == .orderedSame }),
              parts.indices.contains(index + 1) else { return nil }
        return Double(parts[index + 1])
    }
}
