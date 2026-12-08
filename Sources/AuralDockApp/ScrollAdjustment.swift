#if os(macOS)
import AppKit
import SwiftUI

struct ScrollAdjustment: ViewModifier {
    let enabled: Bool
    let adjust: (Double) -> Void

    func body(content: Content) -> some View {
        content.background {
            WheelRegion(enabled: enabled, adjust: adjust).allowsHitTesting(false)
        }
    }
}

private struct WheelRegion: NSViewRepresentable {
    let enabled: Bool
    let adjust: (Double) -> Void

    func makeNSView(context: Context) -> WheelRegionView { WheelRegionView() }

    func updateNSView(_ view: WheelRegionView, context: Context) {
        view.adjust = enabled ? adjust : nil
    }

    static func dismantleNSView(_ view: WheelRegionView, coordinator: ()) {
        view.removeMonitor()
    }
}

private final class WheelRegionView: NSView {
    var adjust: ((Double) -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // AppKit delivers local event monitors synchronously on the main thread.
            // Keep the non-Sendable NSEvent within this callback, and return only
            // a Sendable decision from the checked main-actor scope.
            guard Thread.isMainThread else { return event }
            nonisolated(unsafe) let mainThreadEvent = event
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.shouldConsume(mainThreadEvent)
            }
            return consumed ? nil : event
        }
    }

    func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func shouldConsume(_ event: NSEvent) -> Bool {
        guard let adjust, window != nil, event.window == window, !isHiddenOrHasHiddenAncestor,
              bounds.contains(convert(event.locationInWindow, from: nil)),
              abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return false }
        if event.momentumPhase.isEmpty {
            let scale = event.hasPreciseScrollingDeltas ? 10.0 : 1.0
            adjust(min(4, max(-4, event.scrollingDeltaY / scale)))
        }
        return true
    }
}
#endif
