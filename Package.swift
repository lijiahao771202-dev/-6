// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MomentumGlass",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MomentumGlass", targets: ["MomentumGlass"])
    ],
    targets: [
        .executableTarget(
            name: "MomentumGlass",
            path: "Sources/MomentumGlass"
        )
    ]
)
