// swift-tools-version: 6.0
// Everything of the app that needs no screen: talking to Ablago's API v1, reading its answers, writing values out.
// Only Foundation, so the tests also run on Linux – there against a real Ablago (.github/workflows/ios.yml).
import PackageDescription

let package = Package(
    name: "AblagoCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "AblagoCore", targets: ["AblagoCore"])],
    targets: [
        .target(name: "AblagoCore"),
        .testTarget(name: "AblagoCoreTests", dependencies: ["AblagoCore"]),
    ]
)
