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
    ],
    targets: [
        .target(name: "SonidoKit"),
        .testTarget(
            name: "SonidoKitTests",
            dependencies: ["SonidoKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
