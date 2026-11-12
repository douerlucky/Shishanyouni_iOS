// swift-tools-version: 6.0
import PackageDescription

// PaletteKit 2.2.0 的本地兼容版本；改动与上游版本记录在 README.md 中。
let package = Package(
    name: "PaletteKit",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [.library(name: "PaletteKit", targets: ["PaletteKit"])],
    targets: [
        .target(
            name: "PaletteKit",
            path: "Sources/PaletteKit",
            exclude: ["Metal/Histogram.metal"],
            resources: [.copy("Resources/PaletteKit-LICENSE.txt")],
            swiftSettings: [.swiftLanguageMode(.v6), .enableUpcomingFeature("ExistentialAny")]
        ),
        .testTarget(name: "PaletteKitCompatibilityTests", dependencies: ["PaletteKit"])
    ]
)
