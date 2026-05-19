// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mousedrives",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "mousedrives", targets: ["mousedrives"])
    ],
    targets: [
        .executableTarget(
            name: "mousedrives",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("IOKit")
            ]
        )
    ]
)
