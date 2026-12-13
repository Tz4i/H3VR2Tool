// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "H3VR2Tool",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "H3VR2Tool", path: "Sources/H3VR2Tool")
    ]
)
