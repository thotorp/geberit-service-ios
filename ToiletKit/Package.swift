// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ToiletKit",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "ToiletKit", targets: ["ToiletKit"])],
    targets: [
        .target(name: "ToiletKit"),
        .testTarget(
            name: "ToiletKitTests",
            dependencies: ["ToiletKit"],
            resources: [.copy("Resources/expected.json")]
        )
    ]
)
