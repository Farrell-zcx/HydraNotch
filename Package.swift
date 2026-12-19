// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HydraNotch",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "HydraNotchCore", targets: ["HydraNotchCore"]),
        .executable(name: "HydraNotch", targets: ["HydraNotch"]),
        .executable(name: "HydraNotchTestRunner", targets: ["HydraNotchTestRunner"])
    ],
    targets: [
        .target(
            name: "HydraNotchCore",
            path: "Sources/HydraNotchCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Vision"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("IOKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("QuickLookUI")
            ]
        ),
        .executableTarget(
            name: "HydraNotch",
            dependencies: ["HydraNotchCore"],
            path: "Sources/HydraNotch",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "HydraNotchTestRunner",
            dependencies: ["HydraNotchCore"],
            path: "Sources/HydraNotchTestRunner",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
