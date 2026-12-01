// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CapsTalk",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CapsTalk", targets: ["CapsTalk"])
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "0.9.0")
    ],
    targets: [
        .executableTarget(
            name: "CapsTalk",
            dependencies: [
                .product(name: "WhisperKit", package: "WhisperKit")
            ],
            path: "Sources/CapsTalk",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
