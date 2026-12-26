// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Quiver",
    platforms: [.macOS(.v14)],
    targets: [
        // 하는 일이 가벼운 앱이라 속도보다 크기를 줄인다
        .target(name: "QuiverCore", swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]),
        .executableTarget(name: "Quiver", dependencies: ["QuiverCore"],
                          swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]),
        .testTarget(name: "QuiverCoreTests", dependencies: ["QuiverCore"]),
    ]
)
