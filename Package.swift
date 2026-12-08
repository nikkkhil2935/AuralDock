// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AuralDock",
    platforms: [.macOS("14.2")],
    products: [
        .library(name: "AuralDockCore", targets: ["AuralDockCore"]),
        .library(name: "AuralDockMac", targets: ["AuralDockMac"]),
        .library(name: "AuralDockPresentation", targets: ["AuralDockPresentation"]),
        .executable(name: "auraldock-audio-check", targets: ["AudioCheck"]),
        .executable(name: "AuralDock", targets: ["AuralDockApp"]),
        .executable(name: "auraldock-au-probe", targets: ["AuralDockAUProbe"]),
    ],
    targets: [
        .target(name: "AuralDockCore"),
        .target(name: "AudioDSP"),
        .target(name: "AuralDockMac", dependencies: ["AuralDockCore", "AudioDSP"]),
        .target(name: "AuralDockPresentation", dependencies: ["AuralDockCore"]),
        .executableTarget(name: "AudioCheck", dependencies: ["AuralDockMac", "AuralDockCore"]),
        .executableTarget(name: "AuralDockAUProbe", dependencies: ["AuralDockCore"]),
        .executableTarget(
            name: "AuralDockApp",
            dependencies: ["AuralDockCore", "AuralDockMac", "AuralDockPresentation"]
        ),
        .testTarget(name: "AuralDockCoreTests", dependencies: ["AuralDockCore", "AudioDSP"]),
        .testTarget(name: "AuralDockPresentationTests", dependencies: ["AuralDockPresentation", "AuralDockCore"]),
    ],
    cLanguageStandard: .c11
)
