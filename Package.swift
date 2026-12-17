// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MeridianUpdate",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "MeridianUpdate"),
              .testTarget(name: "MeridianUpdateTests", dependencies: ["MeridianUpdate"])]
)
