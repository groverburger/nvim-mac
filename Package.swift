// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NvimApp",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0"),
    ],
    targets: [
        .executableTarget(
            name: "NvimApp",
            dependencies: ["SwiftTerm"],
            path: "Sources/NvimApp"
        ),
    ]
)
