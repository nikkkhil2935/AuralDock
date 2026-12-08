#if os(macOS)
import Foundation
import AVFoundation
import AudioToolbox
import AuralDockCore

struct AudioUnitCatalogEntry: Identifiable, Sendable {
    let id: AudioUnitIdentity
    let name: String
    let manufacturer: String
}

enum AudioUnitCatalog {
    // Query registration metadata only. No instantiation or validation at scan.
    static func entries() -> [AudioUnitCatalogEntry] {
        let desc = AudioComponentDescription(componentType: AudioUnitIdentity.effectType,
            componentSubType: 0, componentManufacturer: 0, componentFlags: 0, componentFlagsMask: 0)
        let found = AVAudioUnitComponentManager.shared().components(matching: desc).map { c in
            let d = c.audioComponentDescription
            return AudioUnitCatalogEntry(id: AudioUnitIdentity(type: d.componentType, subtype: d.componentSubType,
                manufacturer: d.componentManufacturer), name: String(c.name.prefix(160)),
                manufacturer: String(c.manufacturerName.prefix(160)))
        }
        return Dictionary(grouping: found.filter { $0.id.isValid }, by: \.id).values
            .filter { $0.count == 1 }.compactMap(\.first)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
#endif
