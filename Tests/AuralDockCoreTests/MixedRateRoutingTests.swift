import Foundation
import Testing
@testable import AuralDockCore

struct MixedRateRoutingTests {
    @Test func legacySameRateAndExplicitMixedRateOptIn() throws {
        let legacy = try JSONDecoder().decode(AppMix.self, from: Data(#"{"gain":1,"muted":false}"#.utf8))
        #expect(legacy.experimentalMixedRates == nil)
        let same = try MixedRateRoutingPlan(outputUIDs:["a","b"],streamRates:[48000,48000],nominalRates:[48000,48000],optedIn:false)
        #expect(!same.requiresConversion)
        #expect(throws: BackendError.self) {
            try MixedRateRoutingPlan(outputUIDs:["a","b"],streamRates:[44100,48000],nominalRates:[44100,48000],optedIn:false)
        }
        let mixed = try MixedRateRoutingPlan(outputUIDs:["a","b","c"],streamRates:[44100,48000,96000],nominalRates:[44100,48000,96000],optedIn:true)
        #expect(mixed.requiresConversion)
        #expect(mixed.primaryRate == 44100)
    }

    @Test func rejectsInvalidRoutesAndUnsupportedClocks() {
        for rates in [[Double.nan,48000],[0,48000],[24000,48000],[48000,192001]] {
            #expect(throws: BackendError.self) {
                try MixedRateRoutingPlan(outputUIDs:["a","b"],streamRates:rates,nominalRates:rates,optedIn:true)
            }
        }
        #expect(throws: BackendError.self) {
            try MixedRateRoutingPlan(outputUIDs:["a","a"],streamRates:[48000,44100],nominalRates:[48000,44100],optedIn:true)
        }
        #expect(throws: BackendError.self) {
            try MixedRateRoutingPlan(outputUIDs:["a","b"],streamRates:[48000],nominalRates:[48000,44100],optedIn:true)
        }
        #expect(throws: BackendError.self) {
            try MixedRateRoutingPlan(outputUIDs:["a",VirtualDevicePolicy.cableUID],streamRates:[44100,48000],nominalRates:[44100,48000],optedIn:true)
        }
        #expect(throws: BackendError.self) {
            try MixedRateRoutingPlan(outputUIDs:["a"],streamRates:[48000],nominalRates:[44100],optedIn:true)
        }
        #expect(throws: BackendError.self) {
            try MixedRateRoutingPlan(outputUIDs:["a","b","c","d","e"],streamRates:Array(repeating:48000,count:5),nominalRates:Array(repeating:48000,count:5),optedIn:true)
        }
    }

    @Test func acceptsOnlyVerifiedCommonCallbackDomain() throws {
        let plan = try MixedRateRoutingPlan(outputUIDs:["a","b","c"],streamRates:[48000,44100,96000],nominalRates:[48000,44100,96000],optedIn:true)
        func accepts(primary: String = "a", flags: [String:Bool] = ["a":false,"b":true,"c":true],
                     rate: Double = 48000, callback: [Double] = [48000,48000,48000,48000],
                     physical: [Double] = [48000,44100,96000],
                     streams: [Double] = [48000,44100,96000]) -> Bool {
            plan.accepts(primaryUID:primary,driftFlags:flags,aggregateRate:rate,
                callbackRates:callback,physicalRates:physical,physicalStreamRates:streams)
        }
        #expect(accepts())
        #expect(!accepts(primary:"b"))
        #expect(!accepts(flags:["a":false,"b":false,"c":true]))
        #expect(!accepts(flags:["a":true,"b":true,"c":true]))
        #expect(!accepts(flags:["a":false,"b":true]))
        #expect(!accepts(flags:["a":false,"b":true,"c":true,"unknown":true]))
        #expect(!accepts(rate:44100))
        #expect(!accepts(callback:[48000,48000,44100,48000]))
        #expect(!accepts(callback:[48000,48000]))
        #expect(!accepts(physical:[48000,48000,96000]))
        #expect(!accepts(streams:[48000,48000,96000]))
        #expect(!accepts(physical:[48000,44100]))
        #expect(!accepts(rate:.nan))
    }

    @Test func portablePresetDoesNotCarryExperimentalRouting() throws {
        var profile = Profile(name:"Music")
        profile.appMixes["example.app"] = AppMix(outputUID:"a",additionalOutputUIDs:["b"],experimentalMixedRates:true)
        let archive = PresetArchive(profiles:[.init(profile:profile)])
        #expect(archive.profiles.first?.appMixes["example.app"]?.experimentalMixedRates == nil)
        #expect(archive.profiles.first?.appMixes["example.app"]?.additionalOutputUIDs == nil)
    }
}
