// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Fleet",
    platforms: [.macOS(.v14)],
    targets: [
        // Model, collectors and system glue. Kept separate from the executable
        // so it can be exercised headlessly by the tests.
        .target(name: "FleetKit", path: "Sources/FleetKit"),

        // Thin SwiftUI shell. Everything testable lives in FleetKit.
        .executableTarget(
            name: "Fleet",
            dependencies: ["FleetKit"],
            path: "Sources/Fleet"
        ),

        .testTarget(
            name: "FleetKitTests",
            dependencies: ["FleetKit"],
            path: "Tests/FleetKitTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
