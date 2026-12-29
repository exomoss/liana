// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Liana",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Liana"),
        .testTarget(name: "LianaTests", dependencies: ["Liana"]),
    ]
)
