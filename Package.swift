// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "o",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "o",
            targets: ["O"]
        ),
        .library(
            name: "OCore",
            targets: ["OCore"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "OCore",
            dependencies: [],
            path: "Sources/OCore"
        ),
        .executableTarget(
            name: "O",
            dependencies: ["OCore"],
            path: "Sources/O"
        ),
        .testTarget(
            name: "OTests",
            dependencies: ["OCore"],
            path: "Tests/OTests"
        )
    ]
)
