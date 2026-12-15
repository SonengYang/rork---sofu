// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StylingCoreValidation",
    platforms: [.macOS(.v13)],
    products: [.library(name: "StylingCore", targets: ["StylingCore"])],
    targets: [
        .target(name: "StylingCore"),
        .testTarget(name: "StylingCoreTests", dependencies: ["StylingCore"], path: "Tests/StylingCoreTests")
    ]
)
