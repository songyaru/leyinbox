// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LeyinBoxMac",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "LeyinBoxMac", path: "Sources/LeyinBoxMac")
    ]
)