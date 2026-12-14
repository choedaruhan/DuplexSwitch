// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DuplexSwitch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DuplexSwitch",
            path: "Sources/DuplexSwitch",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
