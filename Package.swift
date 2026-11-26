// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "Phantasie",
    platforms: [.macOS("27.0")],
    products: [.executable(name: "PhantasieApp", targets: ["PhantasieApp"]), .executable(name: "phantasie", targets: ["PhantasieCLI"])],
    targets: [
        .target(name: "PhantasieCore", resources: [.copy("LivingLight.metal"), .copy("Fonts/OstrichSans-Heavy.otf"), .copy("Fonts/OstrichSans-Medium.otf"), .copy("Fonts/OstrichSans-OFL.txt")]),
        .executableTarget(name: "PhantasieApp", dependencies: ["PhantasieCore"]),
        .executableTarget(name: "PhantasieCLI", dependencies: ["PhantasieCore"]),
        .testTarget(name: "PhantasieCoreTests", dependencies: ["PhantasieCore"])
    ], swiftLanguageModes: [.v5]
)
