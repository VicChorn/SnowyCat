// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SnowyCat",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SnowyCat",
            path: "Sources/SnowyCat"
        )
    ]
)
