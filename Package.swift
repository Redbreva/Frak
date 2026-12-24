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
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "FrakCore",
            dependencies: [.product(name: "BBCHighScores", package: "BBCGameKit")],
            path: "Sources/FrakCore"
        ),
        .executableTarget(
            name: "FrakApp",
            dependencies: [
                "FrakCore",
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCFrame", package: "BBCGameKit"),
                .product(name: "BBCIconMask", package: "BBCGameKit"),
                .product(name: "BBCAppShell", package: "BBCGameKit"),
            ],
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
