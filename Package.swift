// swift-tools-version:6.0
import PackageDescription

// INSTINCT has no third-party dependencies, by design: nothing to audit but this repository.
let package = Package(
    name: "Instinct",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "InstinctCore", targets: ["InstinctCore"]),
        .executable(name: "InstinctApp", targets: ["InstinctApp"]),
        .executable(name: "instinct", targets: ["instinct"]),
        .executable(name: "instinct-bench", targets: ["instinct-bench"]),
    ],
    targets: [
        .target(name: "InstinctCore"),
        .target(name: "InstinctMac", dependencies: ["InstinctCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "InstinctApp", dependencies: ["InstinctCore", "InstinctMac"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "instinct", dependencies: ["InstinctCore", "InstinctMac"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "instinct-bench", dependencies: ["InstinctCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // A window with a few controls, so app steps can be tested for real without touching anyone's apps.
        .executableTarget(name: "InstinctTestApp", path: "Tests/InstinctTestApp", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "InstinctCoreTests", dependencies: ["InstinctCore"]),
    ]
)
