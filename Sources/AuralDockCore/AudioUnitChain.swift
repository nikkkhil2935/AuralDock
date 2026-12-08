import Foundation

public struct AudioUnitIdentity: Codable, Hashable, Sendable {
    public static let effectType: UInt32 = 0x61756678 // aufx
    public let type: UInt32
    public let subtype: UInt32
    public let manufacturer: UInt32
    public init(type: UInt32, subtype: UInt32, manufacturer: UInt32) {
        self.type = type; self.subtype = subtype; self.manufacturer = manufacturer
    }
    public var isValid: Bool { type == Self.effectType && subtype != 0 && manufacturer != 0 }
}

public struct AudioUnitParameterValue: Codable, Equatable, Sendable {
    public let address: UInt64
    public let value: Float
    public init(address: UInt64, value: Float) { self.address = address; self.value = value }
    public var isValid: Bool { value.isFinite }
}

public struct AudioUnitStage: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public let component: AudioUnitIdentity
    public var bypassed: Bool
    public var parameters: [AudioUnitParameterValue]
    public init(id: UUID = UUID(), component: AudioUnitIdentity, bypassed: Bool = false,
                parameters: [AudioUnitParameterValue] = []) {
        self.id = id; self.component = component; self.bypassed = bypassed; self.parameters = parameters
    }
    public var isValid: Bool {
        component.isValid && parameters.count <= 64 &&
        Set(parameters.map(\.address)).count == parameters.count && parameters.allSatisfy(\.isValid)
    }
}

public struct AudioUnitChain: Codable, Equatable, Sendable {
    public var stages: [AudioUnitStage]
    public init(stages: [AudioUnitStage] = []) { self.stages = stages }
    public var isValid: Bool {
        stages.count <= 4 && Set(stages.map(\.id)).count == stages.count && stages.allSatisfy(\.isValid)
    }
}

public struct AUProbeParameterDescriptor: Codable, Equatable, Identifiable, Sendable {
    public var id: UInt64 { address }
    public let address: UInt64
    public let name: String
    public let minimum, maximum, value: Float
    public init(address: UInt64, name: String, minimum: Float, maximum: Float, value: Float) {
        self.address = address; self.name = name; self.minimum = minimum; self.maximum = maximum; self.value = value
    }
    public var isValid: Bool {
        !name.isEmpty && name.count <= 160 && minimum.isFinite && maximum.isFinite && value.isFinite &&
        minimum < maximum && value >= minimum && value <= maximum
    }
    public func permits(_ value: Float) -> Bool { isValid && value.isFinite && value >= minimum && value <= maximum }
}

public struct AudioUnitProbeStage: Codable, Equatable, Sendable {
    public let id: UUID
    public let latencySeconds: Double
    public let parameters: [AUProbeParameterDescriptor]
    public init(id: UUID, latencySeconds: Double, parameters: [AUProbeParameterDescriptor]) {
        self.id = id; self.latencySeconds = latencySeconds; self.parameters = parameters
    }
    public var isValid: Bool {
        latencySeconds.isFinite && (0...60).contains(latencySeconds) && parameters.count <= 128 &&
        Set(parameters.map(\.address)).count == parameters.count && parameters.allSatisfy(\.isValid)
    }
}

public struct AudioUnitProbeResult: Codable, Equatable, Sendable {
    public let chain: AudioUnitChain
    public let stages: [AudioUnitProbeStage]
    public let sampleRate: Double
    public let renderedFrames: Int
    public let peak, rms: Double
    public init(chain: AudioUnitChain, stages: [AudioUnitProbeStage], sampleRate: Double,
                renderedFrames: Int, peak: Double, rms: Double) {
        self.chain = chain; self.stages = stages; self.sampleRate = sampleRate
        self.renderedFrames = renderedFrames; self.peak = peak; self.rms = rms
    }
    public func matches(_ request: AudioUnitChain) -> Bool {
        request.isValid && chain == request && sampleRate == 48000 && renderedFrames == 48000 &&
        stages.map(\.id) == request.stages.filter { !$0.bypassed }.map(\.id) &&
        stages.allSatisfy(\.isValid) && peak.isFinite && rms.isFinite &&
        (0...64).contains(peak) && (0...peak).contains(rms)
    }
}
