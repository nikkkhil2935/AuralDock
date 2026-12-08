import Foundation

#if os(macOS)
import AppKit

@main
struct AuralDockAppMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
#else
@main
struct AuralDockAppCLIStub {
    static func main() {
        print("AuralDock requires an Apple silicon Mac running macOS 14.2 or newer.")
    }
}
#endif
