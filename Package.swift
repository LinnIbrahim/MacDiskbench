// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "diskbench",
    platforms: [.macOS(.v12)],
    targets: [
        .target(name: "DiskBenchCore"),
        .executableTarget(name: "diskbench", dependencies: ["DiskBenchCore"]),
        .executableTarget(name: "DiskBenchApp", dependencies: ["DiskBenchCore"]),
    ]
)
