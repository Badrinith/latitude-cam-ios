// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LatitudeKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "LatitudeKit", targets: ["LatitudeKit"])],
    targets: [
        .target(name: "LatitudeKit", resources: [.copy("Shaders"), .process("CameraProfiles.json"), .process("FilmModels.json")]),
        // A command-line tool for the Mac; not a product, so nothing that depends on the library (the iOS app) links it.
        .executableTarget(name: "latitude-develop", dependencies: ["LatitudeKit"]),
        .executableTarget(name: "latitude-chart", dependencies: ["LatitudeKit"]),
        .executableTarget(name: "latitude-film", dependencies: ["LatitudeKit"]),
        .testTarget(name: "LatitudeKitTests", dependencies: ["LatitudeKit"]),
    ],
    swiftLanguageModes: [.v6]
)
