// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "HFHub",
    platforms: [
        .macOS(.v27)
    ],
    targets: [
        .executableTarget(
            name: "HFHub",
            path: "Sources/HFHub",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
