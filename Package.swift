// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Quiver",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "QuiverCore"),
        .executableTarget(name: "Quiver", dependencies: ["QuiverCore"]),
        .testTarget(name: "QuiverCoreTests", dependencies: ["QuiverCore"]),
    ]
)
