import Foundation

public struct ParametricBand: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var filter: EQFilter
    public init(id: UUID = UUID(), enabled: Bool = true, filter: EQFilter) {
        self.id = id; self.enabled = enabled; self.filter = filter
    }
    public var isValid: Bool { filter.isValid }
}

public enum ParametricPreset: String, CaseIterable, Identifiable, Sendable {
    case flat, warm, vocal, cinema, bright, bass
    public var id: String { rawValue }
    public var title: String {
        switch self { case .flat: "Flat"; case .warm: "Warm"; case .vocal: "Vocal Presence"; case .cinema: "Cinema"; case .bright: "Air & Detail"; case .bass: "Deep Bass" }
    }
    public static let centers: [Double] = [20,25,31.5,40,50,63,80,100,125,160,200,250,315,400,500,630,800,1000,1250,1600,2000,2500,3150,4000,5000,6300,8000,10000,12500,16000,20000]

    public func bands() -> [ParametricBand] {
        var result = Self.centers.map { ParametricBand(filter: EQFilter(kind: .peak, frequency: $0, gain: 0, quality: 4.32)) }
        let changes: [(Int, EQFilter.Kind, Double, Double)] = switch self {
        case .flat: []
        case .warm: [(6,.lowShelf,2.5,0.707),(23,.highShelf,-1.5,0.707)]
        case .vocal: [(9,.lowShelf,-2,0.707),(14,.peak,-2,1.2),(21,.peak,3,1)]
        case .cinema: [(5,.lowShelf,3,0.707),(13,.peak,-1.5,1.2),(22,.peak,2,1.2)]
        case .bright: [(25,.highShelf,2.5,0.707),(15,.peak,-1,1)]
        case .bass: [(5,.lowShelf,4,0.707),(12,.peak,-1.5,1.2)]
        }
        for (index,kind,gain,q) in changes {
            result[index].filter = EQFilter(kind: kind, frequency: Self.centers[index], gain: gain, quality: q)
        }
        return result
    }
}

public extension Equalizer {
    mutating func setParametricEnabled(_ enabled: Bool) {
        if enabled && parametricBands == nil { parametricBands = ParametricPreset.flat.bands() }
        parametricEnabled = enabled
    }
    mutating func applyParametricPreset(_ preset: ParametricPreset) {
        parametricBands = preset.bands()
        parametricEnabled = true
    }

    /// Import a correction without erasing the user's graphic or parametric layer.
    mutating func applyCorrectionLayer(_ imported: Equalizer) {
        correction = imported.correction
        preamp = imported.preamp
        bypassed = false
    }

    /// Preview of the linear EQ only, not dynamic effects, limiter or acoustic response.
    /// Same RBJ coefficients and Nyquist cutoff as native DSP.
    func responseDB(at frequency: Double, sampleRate: Double, includePreamp: Bool = true) -> Double? {
        guard sampleRate.isFinite, (32000...192000).contains(sampleRate),
              frequency.isFinite, frequency > 0, frequency < 0.5 * sampleRate else { return nil }
        if bypassed { return 0 }
        let w = 2 * Double.pi * frequency / sampleRate
        let cos1 = cos(w), sin1 = sin(w), cos2 = cos(2*w), sin2 = sin(2*w)
        var total = includePreamp ? effectivePreamp : 0
        for f in filters where f.gain != 0 && f.frequency < 0.49 * sampleRate {
            guard f.isValid else { return nil }
            let theta = 2 * Double.pi * f.frequency / sampleRate
            let c = cos(theta), a = pow(10, f.gain / 40)
            let alpha = sin(theta) / (2 * f.quality), beta = 2 * sqrt(a) * alpha
            let b0,b1,b2,a0,a1,a2: Double
            switch f.kind {
            case .lowShelf:
                b0 = a*((a+1)-(a-1)*c+beta); b1 = 2*a*((a-1)-(a+1)*c); b2 = a*((a+1)-(a-1)*c-beta)
                a0 = (a+1)+(a-1)*c+beta; a1 = -2*((a-1)+(a+1)*c); a2 = (a+1)+(a-1)*c-beta
            case .highShelf:
                b0 = a*((a+1)+(a-1)*c+beta); b1 = -2*a*((a-1)+(a+1)*c); b2 = a*((a+1)+(a-1)*c-beta)
                a0 = (a+1)-(a-1)*c+beta; a1 = 2*((a-1)-(a+1)*c); a2 = (a+1)-(a-1)*c-beta
            case .peak:
                b0 = 1+alpha*a; b1 = -2*c; b2 = 1-alpha*a
                a0 = 1+alpha/a; a1 = b1; a2 = 1-alpha/a
            }
            let nr = b0+b1*cos1+b2*cos2, ni = -b1*sin1-b2*sin2
            let dr = a0+a1*cos1+a2*cos2, di = -a1*sin1-a2*sin2
            let ratio = (nr*nr+ni*ni)/(dr*dr+di*di)
            guard ratio.isFinite, ratio > 0 else { return nil }
            total += 10*log10(ratio)
        }
        return total.isFinite ? total : nil
    }
}
