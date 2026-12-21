// swift-tools-version: 5.10
import PackageDescription

// o — tek süreç, tek menü bar ikonu: clippo, doto, pomo ve writo aynı uygulamanın içinde.
let package = Package(
    name: "o",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "o", targets: ["O"])
    ],
    targets: [
        // Saf mantık: modeller, dosya formatları, arama, metin araçları (AppKit yok, test edilebilir).
        .target(
            name: "OKit",
            path: "Sources/OKit"
        ),
        // Arayüz: AppKit kabuk + SwiftUI paneller + native NSTextView editörler.
        .executableTarget(
            name: "O",
            dependencies: ["OKit"],
            path: "Sources/O"
        ),
        .testTarget(
            name: "OTests",
            dependencies: ["OKit"],
            path: "Tests/OTests"
        )
    ]
)
