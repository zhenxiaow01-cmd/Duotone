// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DuotoneShaders",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "DuotoneShaders",
            targets: ["DuotoneShaders"]
        )
    ],
    targets: [
        .target(
            name: "DuotoneShaders",
            path: "Sources/DuotoneShaders"
        )
    ]
)
