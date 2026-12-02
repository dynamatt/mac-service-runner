// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Switchboard",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure Foundation: YAML subset parser + config model. Builds and tests on any platform.
        .target(name: "SwitchboardCore"),
        // The macOS menu bar app (SwiftUI + AppKit).
        .executableTarget(name: "Switchboard", dependencies: ["SwitchboardCore"]),
        .testTarget(name: "SwitchboardCoreTests", dependencies: ["SwitchboardCore"]),
    ]
)
