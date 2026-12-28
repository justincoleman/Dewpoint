// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ProbeKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ProbeKit", targets: ["ProbeKit"]),
    ],
    targets: [
        .target(name: "ProbeKit"),
        .testTarget(name: "ProbeKitTests", dependencies: ["ProbeKit"]),
    ]
)
