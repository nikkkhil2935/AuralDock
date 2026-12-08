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
        app.run()
    }
}
#else
@main
struct AuralDockAppCLIStub {
    static func main() {
        print("AuralDock requires macOS 27.0 or newer.")
    }
}
#endif
