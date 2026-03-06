// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "ys-video-player",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/sqlite-data", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "YSVideoPlayerCore",
            dependencies: [
                .product(name: "SQLiteData", package: "sqlite-data")
            ],
            path: "Sources/Core",
            linkerSettings: [
                .linkedFramework("AVKit"),
                .linkedFramework("AVFoundation"),
            ]
        ),
        .executableTarget(
            name: "YSVideoPlayer",
            dependencies: ["YSVideoPlayerCore"],
            path: "Sources/App"
        ),
        .testTarget(
            name: "YSVideoPlayerTests",
            dependencies: [
                "YSVideoPlayerCore",
                .product(name: "SQLiteData", package: "sqlite-data"),
            ],
            path: "Tests"
        ),
    ]
)
