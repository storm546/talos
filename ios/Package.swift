// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TalosCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "TalosCore", targets: ["TalosCore"])],
    targets: [
        .target(name: "TalosCore"),
        .testTarget(name: "TalosCoreTests", dependencies: ["TalosCore"], resources: [.copy("Fixtures")])
    ]
)
