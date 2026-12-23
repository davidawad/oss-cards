// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "table_sound",
    platforms: [.iOS("13.0"), .macOS("10.15")],
    products: [.library(name: "table-sound", targets: ["table_sound"])],
    dependencies: [.package(name: "FlutterFramework", path: "../FlutterFramework")],
    targets: [
        .target(
            name: "table_sound",
            dependencies: [.product(name: "FlutterFramework", package: "FlutterFramework")])
    ]
)
