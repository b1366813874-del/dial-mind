// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DialMindCore",
    platforms: [
        .iOS(.v17),
        .watchOS(.v10),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DialMindCore",
            targets: ["DialMindCore"]
        )
    ],
    targets: [
        .target(
            name: "DialMindCore"
        ),
        .testTarget(
            name: "DialMindCoreTests",
            dependencies: ["DialMindCore"]
        )
    ]
)
