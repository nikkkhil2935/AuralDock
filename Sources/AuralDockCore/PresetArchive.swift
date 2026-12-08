import Foundation

public enum PresetArchiveError: LocalizedError, Equatable, Sendable {
    case invalid, unsupportedVersion, tooLarge, capacity
    public var errorDescription: String? {
        switch self {
        case .invalid: "Invalid or unsupported preset contents."
        case .unsupportedVersion: "This preset format version is not supported."
        case .tooLarge: "Preset file exceeds the 2 MiB limit."
        case .capacity: "Import exceeds the profile or saved equalizer limit."
        }
    }
}

public struct PortableAudioProfile: Codable, Equatable, Sendable {
    public let name: String
    public let appMixes: [String: AppMix]
    public let meetingLevels: [String: Double]
    public let duckingRules: [AudioDuckingRule]?
    public let managedGainCeiling: Double

    public init(profile: Profile) {
        name = profile.name
        appMixes = profile.appMixes.mapValues { mix in
            // Explicit whitelist: future AppMix additions are not exported by default.
            AppMix(gain: mix.gain, muted: mix.muted, boost: mix.boost,
                   equalizer: mix.equalizer, loudnessCompensation: mix.loudnessCompensation,
                   voiceClarity: mix.voiceClarity, normalization: mix.normalization,
                   spatial: mix.spatial, bassEnhancement: mix.bassEnhancement,
                   stereoBalance: mix.stereoBalance, monoAudio: mix.monoAudio,
                   listeningLimit: mix.listeningLimit, audioDelay: mix.audioDelay,
                   audioUnitChain: mix.audioUnitChain)
        }
        meetingLevels = profile.meetingLevels
        duckingRules = profile.duckingRules
        managedGainCeiling = profile.managedGainCeiling
    }

    public var isValid: Bool {
        PresetArchive.validName(name) && appMixes.count <= 64 && meetingLevels.count <= 64 &&
        appMixes.keys.allSatisfy(PresetArchive.validBundle) &&
        meetingLevels.keys.allSatisfy(PresetArchive.validBundle) &&
        appMixes.values.allSatisfy { $0.outputUID == nil && $0.additionalOutputUIDs == nil && $0.experimentalMixedRates != true } &&
        (duckingRules?.allSatisfy {
            PresetArchive.validBundle($0.triggerBundleID) && PresetArchive.validBundle($0.targetBundleID)
        } ?? true) && originalValuesAreValid
    }

    private var originalValuesAreValid: Bool {
        // Validate before re-keying: duplicate rule/stage IDs and invalid
        // original configurations must not become valid by materialization.
        var profile = Profile(name: name)
        profile.appMixes = appMixes
        profile.meetingLevels = meetingLevels
        profile.duckingRules = duckingRules
        profile.managedGainCeiling = managedGainCeiling
        return profile.isValid
    }

    fileprivate func materialize(name: String) -> Profile {
        var profile = Profile(name: name)
        profile.managedGainCeiling = managedGainCeiling
        profile.appMixes = appMixes.mapValues { original in
            var mix = original
            mix.outputUID = nil
            mix.additionalOutputUIDs = nil
            // Imported plugin chains remain configured but disabled until reviewed.
            if var chain = mix.audioUnitChain {
                chain.stages = chain.stages.map { stage in
                    var copy = stage; copy.id = UUID(); copy.bypassed = true; return copy
                }
                mix.audioUnitChain = chain
            }
            return mix
        }
        profile.meetingLevels = meetingLevels
        profile.duckingRules = duckingRules?.map {
            AudioDuckingRule(triggerBundleID: $0.triggerBundleID, targetBundleID: $0.targetBundleID,
                             level: $0.level, enabled: $0.enabled)
        }
        return profile
    }
}

public struct PortableEqualizer: Codable, Equatable, Sendable {
    public let name: String
    public let equalizer: Equalizer
    public init(name: String, equalizer: Equalizer) {
        self.name = name; self.equalizer = equalizer
    }
    public var isValid: Bool { PresetArchive.validName(name) && equalizer.isValid }
}

public struct PresetArchive: Codable, Equatable, Sendable {
    public static let maximumBytes = 2_097_152
    public static let maximumProfiles = 32
    public static let maximumEqualizers = 128
    public let format: String
    public let version: Int
    public let profiles: [PortableAudioProfile]
    public let equalizers: [PortableEqualizer]

    public init(profiles: [PortableAudioProfile] = [], equalizers: [PortableEqualizer] = []) {
        self.format = "auraldock.presets"; self.version = 1
        self.profiles = profiles; self.equalizers = equalizers
    }

    public var isValid: Bool {
        format == "auraldock.presets" && version == 1 &&
        (!profiles.isEmpty || !equalizers.isEmpty) &&
        profiles.count <= Self.maximumProfiles && equalizers.count <= Self.maximumEqualizers &&
        profiles.allSatisfy(\.isValid) && equalizers.allSatisfy(\.isValid)
    }
    static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        name.count <= 60 && name.utf8.count <= 240 &&
        !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    static func validBundle(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 255 &&
        id.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) ||
                            (48...57).contains($0) || [45,46,95].contains($0) }
    }
    public func encode() throws -> Data {
        guard isValid else { throw PresetArchiveError.invalid }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw PresetArchiveError.tooLarge }
        return data
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw PresetArchiveError.tooLarge }
        guard !data.isEmpty, !data.contains(0), String(data: data, encoding: .utf8) != nil else { throw PresetArchiveError.invalid }
        // Bounded nesting before invoking Foundation JSON parsing. Ignore braces in strings.
        var depth = 0, quoted = false, escaped = false
        for byte in data {
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
            } else {
                if byte == 34 { quoted = true }
                else if byte == 123 || byte == 91 {
                    depth += 1
                    guard depth <= 24 else { throw PresetArchiveError.invalid }
                } else if byte == 125 || byte == 93 {
                    depth -= 1
                    guard depth >= 0 else { throw PresetArchiveError.invalid }
                }
            }
        }
        guard depth == 0, !quoted else { throw PresetArchiveError.invalid }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == "auraldock.presets" else { throw PresetArchiveError.invalid }
        guard root["version"] as? Int == 1 else { throw PresetArchiveError.unsupportedVersion }
        guard Set(root.keys) == ["format","version","profiles","equalizers"],
              let result = try? JSONDecoder().decode(Self.self, from: data), result.isValid else {
            throw PresetArchiveError.invalid
        }
        return result
    }

    /// Existing profiles and global settings are untouched; imported IDs are fresh.
    /// All changes are assembled first, and persisted once by the caller.
    public func appending(to settings: Settings) throws -> Settings {
        guard isValid else { throw PresetArchiveError.invalid }
        guard settings.profiles.count + profiles.count <= 128,
              (settings.savedEqualizers?.count ?? 0) + equalizers.count <= Self.maximumEqualizers else {
            throw PresetArchiveError.capacity
        }
        var next = settings
        var profileNames = Set(next.profiles.map { Self.fold($0.name) })
        for entry in profiles {
            let name = Self.uniqueName(entry.name, used: &profileNames)
            next.profiles.append(entry.materialize(name: name))
        }
        var saved = next.savedEqualizers ?? []
        var eqNames = Set(saved.map { Self.fold($0.name) })
        for entry in equalizers {
            saved.append(SavedEqualizer(name: Self.uniqueName(entry.name, used: &eqNames), equalizer: entry.equalizer))
        }
        if !equalizers.isEmpty { next.savedEqualizers = saved }
        guard next.isValid else { throw PresetArchiveError.invalid }
        return next
    }
    private static func fold(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    private static func uniqueName(_ raw: String, used: inout Set<String>) -> String {
        let base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if used.insert(fold(base)).inserted { return base }
        for n in 1...512 {
            let suffix = n == 1 ? " (Imported)" : " (Imported \(n))"
            var prefix = String(base.prefix(60 - suffix.count))
            while (prefix + suffix).utf8.count > 240 { prefix.removeLast() }
            let candidate = prefix + suffix
            if used.insert(fold(candidate)).inserted { return candidate }
        }
        return "Imported " + UUID().uuidString
    }
}
