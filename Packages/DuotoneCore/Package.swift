// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DuotoneCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DuotoneCore",
            targets: ["DuotoneCore"]
        )
    ],
    targets: [
        .target(
            name: "DuotoneCore",
            path: "Sources/DuotoneCore"
        ),
        .testTarget(
            name: "DuotoneCoreTests",
            dependencies: ["DuotoneCore"],
            path: "Tests/DuotoneCoreTests"
        )
    ]
)
