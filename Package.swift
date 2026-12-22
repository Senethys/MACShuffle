// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MACShuffle",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MACShuffle", targets: ["MACShuffle"])
    ],
    targets: [
        .target(
            name: "MACShuffleCore",
            path: "Sources/MACShuffleCore",
            linkerSettings: [
                .linkedFramework("CoreWLAN"),
                .linkedFramework("Network"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "MACShuffle",
            dependencies: ["MACShuffleCore"],
            path: "Sources/MACShuffle",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "MACShuffleTests",
            dependencies: ["MACShuffleCore"],
            path: "Tests/MACShuffleTests"
        )
    ]
)
