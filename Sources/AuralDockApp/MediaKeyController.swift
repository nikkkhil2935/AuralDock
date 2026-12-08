#if os(macOS)
import AppKit
import ApplicationServices

enum MediaVolumeKey: Int, Hashable {
    case up = 0, down = 1, mute = 7
}

@MainActor
final class MediaKeyController {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var capturedKeys: Set<MediaVolumeKey> = []
    private let perform: (MediaVolumeKey) -> Bool

    init(perform: @escaping (MediaVolumeKey) -> Bool) { self.perform = perform }

    func update(enabled: Bool) {
        guard enabled else {
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            if let tap { CFMachPortInvalidate(tap) }
            tap = nil
            source = nil
            capturedKeys.removeAll()
            return
        }
        guard tap == nil, AXIsProcessTrusted() else { return }
        // AppKit system-defined events carry the keyboard's media key state.
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                    options: .defaultTap, eventsOfInterest: mask,
                                    callback: { _, type, event, context in
            // This tap's run-loop source is installed on the main run loop below.
            // Never transfer the borrowed CGEvent or its unmanaged return value
            // across an isolation boundary; only the synchronous consume decision.
            guard Thread.isMainThread, let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<MediaKeyController>.fromOpaque(context).takeUnretainedValue()
            nonisolated(unsafe) let mainThreadEvent = event
            let consumed = MainActor.assumeIsolated {
                owner.shouldConsume(type, event: mainThreadEvent)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func shouldConsume(_ type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            capturedKeys.removeAll()
        }
        guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
              let native = NSEvent(cgEvent: event), native.subtype.rawValue == 8,
              let key = MediaVolumeKey(rawValue: (native.data1 >> 16) & 0xffff) else {
            return false
        }
        let state = (native.data1 >> 8) & 0xff
        if state == 0x0b, capturedKeys.remove(key) != nil { return true }
        if state == 0x0a {
            if key == .mute && capturedKeys.contains(key) { return true }
            if perform(key) {
                capturedKeys.insert(key)
                return true
            }
        }
        return false
    }
}
#endif
