// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NOVAKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NOVACore", targets: ["NOVACore"]),
        .library(name: "NOVASystem", targets: ["NOVASystem"]),
    ],
    targets: [
        // Pure Swift. No AppKit, IOKit, or UserNotifications imports.
        .target(
            name: "NOVACore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Adapters for Apple power and activity APIs.
        .target(
            name: "NOVASystem",
            dependencies: ["NOVACore"],
            swiftSettings: [.swiftLanguageMode(.v6)],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .testTarget(
            name: "NOVACoreTests",
            dependencies: ["NOVACore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "NOVASystemTests",
            dependencies: ["NOVASystem"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
