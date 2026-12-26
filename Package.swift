// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Holdpad",
    platforms: [.macOS(.v14)],
    targets: [
        // Thin Objective-C layer over the system frameworks that have no public Swift API.
        .target(name: "CTrackpad", linkerSettings: [
            .linkedFramework("CoreFoundation"), .linkedFramework("CoreGraphics"),
            .linkedFramework("Foundation"), .linkedFramework("IOKit"),
        ]),
        // Pure logic: layouts, gesture engine, shape recognition. No UI, fully testable.
        .target(name: "HoldpadCore"),
        .executableTarget(name: "Holdpad", dependencies: ["CTrackpad", "HoldpadCore"]),
        .testTarget(name: "HoldpadCoreTests", dependencies: ["HoldpadCore"]),
        .testTarget(name: "HoldpadTests", dependencies: ["Holdpad"]),
    ]
)
