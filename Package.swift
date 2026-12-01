// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Frak",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "FrakCore",
            targets: ["FrakCore"]
        ),
        .executable(
            name: "FrakApp",
            targets: ["FrakApp"]
        )
    ],
    targets: [
        .target(
            name: "FrakCore",
            path: "Sources/FrakCore"
        ),
        .executableTarget(
            name: "FrakApp",
            dependencies: ["FrakCore"],
            path: "Sources/FrakApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("GameController"),
                .linkedFramework("CoreHaptics")
            ]
        ),
        .testTarget(
            name: "FrakCoreTests",
            dependencies: ["FrakCore"],
            path: "Tests/FrakCoreTests"
        )
    ]
)
