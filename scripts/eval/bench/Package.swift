// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "bench",
    platforms: [.macOS("26.0")],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.5")],
    targets: [
        .executableTarget(
            name: "bench",
            dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
