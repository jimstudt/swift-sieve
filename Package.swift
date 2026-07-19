// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "swift-sieve",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
        .tvOS(.v26),
        .watchOS(.v26),
        .visionOS(.v26),
    ],
    products: [
        .library(name: "Sieve", targets: ["Sieve"]),
    ],
    targets: [
        .target(name: "Sieve"),
        .testTarget(
            name: "SieveTests",
            dependencies: ["Sieve"],
            resources: [.process("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
