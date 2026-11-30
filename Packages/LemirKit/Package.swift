// swift-tools-version: 6.0
import PackageDescription

// Everything in this package is free of UI and Apple-only frameworks so that it
// builds and tests on Linux as well as on Apple platforms.
let package = Package(
    name: "LemirKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LemirCore", targets: ["LemirCore"]),
        .library(name: "LemirData", targets: ["LemirData"]),
        .library(name: "LemirFeatures", targets: ["LemirFeatures"]),
    ],
    targets: [
        .target(name: "LemirCore"),
        .target(name: "LemirData", dependencies: ["LemirCore"]),
        .target(name: "LemirFeatures", dependencies: ["LemirCore"]),
        .target(name: "LemirTestSupport", dependencies: ["LemirCore"], path: "Tests/Support"),
        .testTarget(name: "LemirCoreTests", dependencies: ["LemirCore", "LemirTestSupport"]),
        .testTarget(name: "LemirDataTests", dependencies: ["LemirData", "LemirTestSupport"]),
        .testTarget(name: "LemirFeaturesTests", dependencies: ["LemirFeatures", "LemirTestSupport"]),
        .testTarget(name: "PublicAPITests", dependencies: ["LemirCore", "LemirData", "LemirFeatures"]),
    ],
    swiftLanguageModes: [.v6]
)
