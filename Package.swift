// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FormosaWeather",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "FormosaWeather", targets: ["FormosaWeather"])],
    targets: [
        .executableTarget(name: "FormosaWeather", resources: [.process("Resources")]),
        .testTarget(name: "FormosaWeatherTests", dependencies: ["FormosaWeather"])
    ]
)
