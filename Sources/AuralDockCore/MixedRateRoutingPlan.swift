import Foundation

/// A bounded plan for the existing one-primary-clock stereo aggregate mixer.
/// This does not claim that every device can negotiate a mixed-rate aggregate.
public struct MixedRateRoutingPlan: Equatable, Sendable {
    public let outputUIDs: [String]
    public let streamRates: [Double]
    public let nominalRates: [Double]
    public let optedIn: Bool
    public var primaryRate: Double { streamRates[0] }
    public var requiresConversion: Bool {
        streamRates.contains { !Self.sameRate($0, primaryRate) } ||
        nominalRates.contains { !Self.sameRate($0, primaryRate) }
    }
    public static func sameRate(_ a: Double, _ b: Double) -> Bool {
        a.isFinite && b.isFinite && abs(a-b) < 0.5
    }
    public init(outputUIDs: [String], streamRates: [Double], nominalRates: [Double], optedIn: Bool) throws {
        guard (1...4).contains(outputUIDs.count), Set(outputUIDs).count == outputUIDs.count,
              outputUIDs.allSatisfy({ !$0.isEmpty }), streamRates.count == outputUIDs.count,
              nominalRates.count == outputUIDs.count,
              (streamRates + nominalRates).allSatisfy({ $0.isFinite && (32000...192000).contains($0) }),
              let rate = streamRates.first,
              Self.sameRate(rate, nominalRates[0]) else { throw BackendError.unsupported }
        let mixed = (streamRates + nominalRates).contains { !Self.sameRate($0, rate) }
        guard !mixed || (optedIn && outputUIDs.count > 1 &&
                         outputUIDs.allSatisfy({ !VirtualDevicePolicy.isOwned($0) })) else {
            throw BackendError.unsupported
        }
        self.outputUIDs = outputUIDs; self.streamRates = streamRates
        self.nominalRates = nominalRates; self.optedIn = optedIn
    }
    public func accepts(primaryUID: String, driftFlags: [String: Bool], aggregateRate: Double,
                        callbackRates: [Double], physicalRates: [Double],
                        physicalStreamRates: [Double]) -> Bool {
        guard requiresConversion, optedIn, primaryUID == outputUIDs[0],
              Set(driftFlags.keys) == Set(outputUIDs), driftFlags[primaryUID] == false,
              outputUIDs.dropFirst().allSatisfy({ driftFlags[$0] == true }),
              Self.sameRate(aggregateRate, primaryRate),
              callbackRates.count == outputUIDs.count + 1,
              callbackRates.allSatisfy({ Self.sameRate($0, primaryRate) }),
              physicalRates.count == nominalRates.count, physicalStreamRates.count == streamRates.count,
              zip(physicalRates, nominalRates).allSatisfy({ Self.sameRate($0.0, $0.1) }),
              zip(physicalStreamRates, streamRates).allSatisfy({ Self.sameRate($0.0, $0.1) }) else { return false }
        return true
    }
}
