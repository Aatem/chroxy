// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Chroxy",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "ChroxyShared",
            targets: ["ChroxyShared"]
        ),
        .executable(
            name: "chroxy-ctl",
            targets: ["chroxy-ctl"]
        ),
        .executable(
            name: "Chroxy",
            targets: ["Chroxy"]
        ),
    ],
    targets: [
        .target(
            name: "ChroxyShared",
            path: "src/Shared"
        ),
        .executableTarget(
            name: "chroxy-ctl",
            dependencies: ["ChroxyShared"],
            path: "src/Core",
            linkerSettings: [
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("IOKit"),
            ]
        ),
        .executableTarget(
            name: "Chroxy",
            dependencies: ["ChroxyShared"],
            path: "src/App"
        ),
        .testTarget(
            name: "ChroxyTests",
            dependencies: ["ChroxyShared"],
            path: "Tests/ChroxyTests"
        ),
    ]
)
