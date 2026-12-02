// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "BoostEval", platforms: [.macOS("15.0")],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.17.7")],
    targets: [.executableTarget(name: "BoostEval", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])]
)
