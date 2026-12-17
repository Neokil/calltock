// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CallTock",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CallTock", targets: ["CallTock"])
    ],
    targets: [
        .executableTarget(
            name: "CallTock",
            path: "Sources/CallTock",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "CallTockTests", dependencies: ["CallTock"])
    ]
)
