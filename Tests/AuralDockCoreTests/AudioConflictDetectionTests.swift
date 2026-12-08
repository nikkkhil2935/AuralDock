import Foundation
import Testing
@testable import AuralDockCore

struct AudioConflictDetectionTests {
    private let date = Date(timeIntervalSince1970: 100)
    private let physical = Endpoint(id:"speaker", name:"Speakers", transport:.builtIn,inputChannels:0,outputChannels:2)
    private let virtual = Endpoint(id:"virtual", name:"Loopback device",transport:.virtual,inputChannels:2,outputChannels:2)
    private func scan(_ inventory: Inventory?, observations: [ConflictDeviceObservation] = [],
                      apps: [ConflictProcess] = [], processes: [AudioProcess]? = [],
                      total: Int? = nil) -> AudioConflictReport {
        AudioConflictDetector.evaluate(inventory:inventory,processes:processes,runningApps:apps,
            observations:observations,targetCount:total ?? observations.count,selfPID:99,at:date)
    }

    @Test func distinctOwnershipStates() {
        let inventory = Inventory(devices:[physical,virtual],routes:.init(input:"virtual",output:"speaker"))
        let target = ConflictTarget(uid:"speaker",direction:.output)
        let input = ConflictTarget(uid:"virtual",direction:.input)
        let report = scan(inventory,observations:[.init(target:target,ownerPID:12),.init(target:input,ownerPID:nil)],
            apps:[.init(pid:12,bundleID:"com.example.daw",name:"DAW")])
        #expect(report.unknownOwnershipCount == 1)
        let owner = report.findings.first { $0.kind == .exclusiveAccess }
        #expect(owner?.evidence == .observed)
        #expect(owner?.detail.contains("DAW (PID 12)") == true)
        for pid: Int32 in [-1,99] {
            let result = scan(inventory,observations:[.init(target:target,ownerPID:pid)])
            #expect(!result.findings.contains { $0.kind == .exclusiveAccess })
            #expect(result.unknownOwnershipCount == 0)
        }
        #expect(scan(inventory,observations:[.init(target:target,ownerPID:0)]).unknownOwnershipCount == 1)
    }

    @Test func utilitiesArePossibilitiesNotConfirmedConflicts() {
        let result = scan(nil,apps:[
            .init(pid:1,bundleID:"com.rogueamoeba.SoundSource"),
            .init(pid:2,bundleID:"COM.ROGUEAMOEBA.SOUNDSOURCE"),
            .init(pid:3,bundleID:"com.bitgapp.eqmac"),
            .init(pid:4,bundleID:"example.soundsource"),
            .init(pid:99,bundleID:"com.bearisdriving.BGM.App")
        ],processes:[.init(id:1,pid:5,bundleID:"com.rogueamoeba.audiohijack3",isPlaying:false)])
        #expect(result.findings.count == 3)
        #expect(result.findings.allSatisfy { $0.kind == .utilityRunning && $0.evidence == .possible })
        #expect(!result.inventoryAvailable)
    }

    @Test func virtualRoutesAndFeedbackAreSeparate() {
        let shared = Inventory(devices:[physical,virtual],routes:.init(input:"virtual",output:"virtual"))
        let result = scan(shared)
        #expect(result.findings.filter { $0.kind == .virtualDefault }.count == 2)
        #expect(result.findings.first { $0.kind == .sharedVirtualRoute }?.evidence == .possible)
        #expect(result.virtualDeviceNames == ["Loopback device"])
        let split = Inventory(devices:[physical,virtual],routes:.init(input:"virtual",output:"speaker"))
        #expect(!scan(split).findings.contains { $0.kind == .sharedVirtualRoute })
        let idleVirtual = Inventory(devices:[physical,virtual],routes:.init(output:"speaker"))
        #expect(scan(idleVirtual).findings.isEmpty)
        #expect(scan(idleVirtual).virtualDeviceNames.count == 1)
    }

    @Test func unavailableAndTruncatedCoverage() {
        let inventory = Inventory(devices:[physical],routes:.init(output:"speaker"))
        let missing = ConflictTarget(uid:"missing",direction:.output)
        let report = scan(inventory,observations:[.init(target:missing,ownerPID:nil)],processes:nil,total:40)
        #expect(report.checkedCount == 1 && report.targetCount == 40)
        #expect(report.unknownOwnershipCount == 1)
        #expect(!report.processInventoryAvailable)
        #expect(report.findings.first?.kind == .unavailableRoute)
    }

    @Test func targetsPrioritizeDefaultsAndDeduplicate() {
        let inventory = Inventory(devices:[physical,virtual],routes:.init(input:"virtual",output:"speaker"))
        var profile = Profile(name:"Work")
        profile.appMixes["armed"] = AppMix(outputUID:"speaker",additionalOutputUIDs:["virtual"])
        profile.appMixes["inactive"] = AppMix(outputUID:"not-scanned")
        let targets = AudioConflictDetector.targets(inventory:inventory,profile:profile,armed:["armed"],
            managed:["armed":["speaker","extra"]],microphoneSource:"virtual",microphoneDestination:"virtual")
        #expect(targets == [
            .init(uid:"virtual",direction:.input),.init(uid:"speaker",direction:.output),
            .init(uid:"virtual",direction:.output),.init(uid:"extra",direction:.output)
        ])
    }
}
