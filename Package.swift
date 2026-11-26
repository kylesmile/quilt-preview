// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuiltPreview",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "QuiltPreview", targets: ["QuiltPreview"]),
        .library(name: "QuiltKit", targets: ["QuiltKit"]),
    ],
    targets: [
        .target(name: "QuiltKit"),
        .executableTarget(name: "QuiltPreview", dependencies: ["QuiltKit"]),
        .testTarget(name: "QuiltKitTests", dependencies: ["QuiltKit"]),
    ],
    swiftLanguageModes: [.v5]
)
