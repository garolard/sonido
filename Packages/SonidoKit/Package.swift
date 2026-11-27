// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SonidoKit",
    platforms: [
        .iOS("27.0"),
        .tvOS("27.0"),
        .macOS("27.0"), // lets `swift test` run natively on the Mac, no simulator
    ],
    products: [
        .library(name: "SonidoKit", targets: ["SonidoKit"]),
        .library(name: "SonidoDesign", targets: ["SonidoDesign"]),
    ],
    targets: [
        .target(name: "SonidoKit"),
        // SwiftUI design system ("Ambient", docs/design.md). No UIKit: it must build on macOS.
        .target(
            name: "SonidoDesign",
            dependencies: ["SonidoKit"],
            resources: [.process("Fonts")]
        ),
        .testTarget(
            name: "SonidoKitTests",
            dependencies: ["SonidoKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "SonidoDesignTests",
            dependencies: ["SonidoDesign"]
        ),
    ]
)
