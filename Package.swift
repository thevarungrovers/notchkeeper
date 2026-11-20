// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Notchkeeper",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "Notchkeeper",
            path: "Sources/Notchkeeper"
        )
    ]
)
