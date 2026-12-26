// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScrollSeeCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "ScrollSeeCore"),
        .testTarget(name: "ScrollSeeCoreTests", dependencies: ["ScrollSeeCore"]),
    ]
)
