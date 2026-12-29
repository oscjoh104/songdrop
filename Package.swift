// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Songdrop",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SongdropCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "Songdrop", dependencies: ["SongdropCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "SongdropCoreTests", dependencies: ["SongdropCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
