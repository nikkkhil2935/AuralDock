import Foundation
import Testing
@testable import AuralDockCore

struct PresetArchiveTests {
    @Test func profileExportOmitsHardwareAndRestoresAsInactiveCopy() throws {
        var profile = Profile(id: "work", name: "Work")
        profile.inputUID = "PRIVATE-MIC"
        profile.outputUID = "PRIVATE-SPEAKER"
        profile.guardInput = true
        profile.softwareOutputLevels = ["PRIVATE-SPEAKER":0.2]
        profile.equalizers = ["PRIVATE-SPEAKER":.bass]
        let rule = AudioDuckingRule(triggerBundleID: "com.example.call", targetBundleID: "com.example.player")
        profile.duckingRules = [rule]
        profile.meetingLevels = ["com.example.player":0.2]
        let stage = AudioUnitStage(component: AudioUnitIdentity(type: 0x61756678, subtype: 1, manufacturer: 2))
        profile.appMixes["com.example.player"] = AppMix(gain: 0.4, muted: true,
            outputUID: "PRIVATE-SPEAKER", additionalOutputUIDs: ["PRIVATE-SECOND"],
            boost: .double, equalizer: .bass, audioDelay: AudioDelay(milliseconds: 100),
            audioUnitChain: AudioUnitChain(stages: [stage]))
        let archive = PresetArchive(profiles: [.init(profile: profile)])
        let encoded = try archive.encode()
        let json = String(decoding: encoded, as: UTF8.self)
        #expect(!json.contains("PRIVATE-"))
        #expect(!json.contains("outputUID"))
        #expect(try PresetArchive.decode(encoded) == archive)
        var settings = Settings()
        settings.profiles[0] = profile
        let imported = try archive.appending(to: settings)
        #expect(imported.activeProfileID == settings.activeProfileID)
        #expect(Array(imported.profiles.dropLast()) == settings.profiles)
        let copy = try #require(imported.profiles.last)
        #expect(copy.id != profile.id)
        #expect(copy.name == "Work (Imported)")
        #expect(copy.inputUID == nil && copy.outputUID == nil && !copy.guardInput)
        #expect(copy.equalizers.isEmpty && copy.softwareOutputLevels == nil)
        let mix = try #require(copy.appMixes["com.example.player"])
        #expect(mix.gain == 0.4 && mix.muted && mix.boost == .double)
        #expect(mix.outputUID == nil && mix.additionalOutputUIDs == nil)
        #expect(mix.equalizer == .bass)
        #expect(mix.audioDelay?.milliseconds == 100)
        #expect(mix.audioUnitChain?.stages.first?.bypassed == true)
        #expect(mix.audioUnitChain?.stages.first?.id != stage.id)
        #expect(copy.duckingRules?.first?.id != rule.id)
        #expect(copy.meetingLevels == profile.meetingLevels)
    }

    @Test func equalizerRoundTripAndNameCollisions() throws {
        var eq = Equalizer(bypassed: false)
        eq.applyParametricPreset(.warm)
        var settings = Settings()
        let original = SavedEqualizer(name: "Warm", equalizer: .bass)
        settings.savedEqualizers = [original]
        let archive = PresetArchive(equalizers: [.init(name: "warm", equalizer: eq),
                                                 .init(name: "Warm", equalizer: .treble)])
        let decoded = try PresetArchive.decode(archive.encode())
        let next = try decoded.appending(to: settings)
        #expect(next.profiles == settings.profiles)
        #expect(next.savedEqualizers?.first == original)
        #expect(next.savedEqualizers?[1].name == "warm (Imported)")
        #expect(next.savedEqualizers?[2].name == "Warm (Imported 2)")
        #expect(next.savedEqualizers?[1].equalizer == eq)
        #expect(next.savedEqualizers?[1].id != original.id)
    }

    @Test func rejectsInvalidEnvelopeAndOversizedOrDeepFiles() throws {
        #expect(throws: PresetArchiveError.tooLarge) {
            try PresetArchive.decode(Data(repeating: 32, count: PresetArchive.maximumBytes+1))
        }
        #expect(throws: PresetArchiveError.self) {
            try PresetArchive.decode(Data((String(repeating: "[", count: 25) + String(repeating: "]", count: 25)).utf8))
        }
        #expect(throws: PresetArchiveError.self) { try PresetArchive.decode(Data("{}".utf8)) }
        #expect(throws: PresetArchiveError.unsupportedVersion) {
            try PresetArchive.decode(Data(#"{"format":"auraldock.presets","version":2,"profiles":[],"equalizers":[]}"#.utf8))
        }
        #expect(throws: PresetArchiveError.self) {
            try PresetArchive.decode(Data(#"{"format":"auraldock.presets","version":1,"profiles":[],"equalizers":[]}"#.utf8))
        }
    }

    @Test func rejectsRouteInjectionAndInvalidMixes() throws {
        let source = PresetArchive(profiles: [.init(profile: Profile(name: "Music"))])
        var root = try #require(JSONSerialization.jsonObject(with: source.encode()) as? [String:Any])
        var profiles = try #require(root["profiles"] as? [[String:Any]])
        for mix: [String:Any] in [["gain":0.5,"muted":false,"outputUID":"device"],
                                   ["gain":2,"muted":false],
                                   ["gain":0.5,"muted":false,"additionalOutputUIDs":["device"]]] {
            profiles[0]["appMixes"] = ["com.example.player":mix]
            root["profiles"] = profiles
            let data = try JSONSerialization.data(withJSONObject: root)
            #expect(throws: PresetArchiveError.invalid) { try PresetArchive.decode(data) }
        }
        var profile = Profile(name: "bad")
        profile.appMixes["bad/path"] = AppMix()
        #expect(!PresetArchive(profiles:[.init(profile:profile)]).isValid)
        #expect(!PresetArchive(equalizers:[.init(name:"invalid",equalizer:Equalizer(bandGains:[99]))]).isValid)
    }

    @Test func validatesBeforeRekeyAndEnforcesCapacity() throws {
        let rule = AudioDuckingRule(triggerBundleID:"a",targetBundleID:"b")
        var profile = Profile(name:"bad")
        profile.duckingRules = [rule,rule]
        #expect(!PresetArchive(profiles:[.init(profile:profile)]).isValid)
        profile.duckingRules = nil
        let stage = AudioUnitStage(component:.init(type:0x61756678,subtype:1,manufacturer:2))
        profile.appMixes["a"] = AppMix(audioUnitChain:.init(stages:[stage,stage]))
        #expect(!PresetArchive(profiles:[.init(profile:profile)]).isValid)
        let portable = PortableAudioProfile(profile:Profile(name:"Work"))
        #expect(!PresetArchive(profiles:Array(repeating:portable,count:33)).isValid)
        var settings = Settings()
        settings.profiles += (0..<123).map { Profile(name:"Profile \($0)") }
        #expect(throws: PresetArchiveError.capacity) {
            try PresetArchive(profiles:[portable]).appending(to:settings)
        }
        #expect(settings.profiles.count == 128)
    }
}
