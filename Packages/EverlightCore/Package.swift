// swift-tools-version:5.9
// EverlightCore: the pure rules engine for The Chronicles of Everlight.
// No UI, storage or CloudKit dependencies, so its tests run on Linux and macOS.

import PackageDescription

let package = Package(
    name: "EverlightCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "EverlightCore", targets: ["EverlightCore"])
    ],
    targets: [
        .target(name: "EverlightCore"),
        .testTarget(name: "EverlightCoreTests", dependencies: ["EverlightCore"])
    ]
)
