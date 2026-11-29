// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LatitudeKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "LatitudeKit", targets: ["LatitudeKit"])],
    targets: [
        .target(name: "LatitudeKit", resources: [.process("Shaders")]),
        .testTarget(name: "LatitudeKitTests", dependencies: ["LatitudeKit"]),
    ],
    swiftLanguageModes: [.v6]
)
