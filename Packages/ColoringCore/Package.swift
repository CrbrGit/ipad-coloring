// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ColoringCore",
    platforms: [.iOS("26.0"), .macOS("14.0")],
    products: [.library(name: "ColoringCore", targets: ["ColoringCore"])],
    targets: [
        // Always optimised: turning a photo into a drawing would take minutes in a debug build.
        .target(name: "ColoringCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "ColoringCoreTests", dependencies: ["ColoringCore"], resources: [.copy("Resources")]),
    ]
)
