// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ReadSnapper",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ReadSnapper",
            path: "Sources/ReadSnapper"
        ),
    ]
)
