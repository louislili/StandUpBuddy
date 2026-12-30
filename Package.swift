// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StandUpBuddy",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "StandUpBuddy", targets: ["StandUpBuddy"]),
        .library(name: "StandUpCore", targets: ["StandUpCore"])
    ],
    targets: [
        .target(name: "StandUpCore"),
        .executableTarget(
            name: "StandUpBuddy",
            dependencies: ["StandUpCore"],
            path: "Sources/StandUpBuddy"
        ),
        .testTarget(
            name: "StandUpCoreTests",
            dependencies: ["StandUpCore"],
            path: "Tests/StandUpCoreTests"
        )
    ]
)
