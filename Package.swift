// swift-tools-version:5.8
import PackageDescription

let package = Package(
    name: "FileExplorer",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "FileExplorer"),
        .testTarget(name: "FileExplorerTests", dependencies: ["FileExplorer"]),
    ]
)
