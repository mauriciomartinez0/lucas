// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulsoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PulsoCore", targets: ["PulsoCore"]),
        // Only the app links it: the widget needs neither the network nor the account.
        .library(name: "BitacoraLink", targets: ["BitacoraLink"]),
    ],
    targets: [
        .target(name: "PulsoCore"),
        .target(name: "BitacoraLink", dependencies: ["PulsoCore"]),
        .testTarget(name: "PulsoCoreTests", dependencies: ["PulsoCore"]),
        .testTarget(name: "BitacoraLinkTests", dependencies: ["BitacoraLink", "PulsoCore"]),
    ]
)
