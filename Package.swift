// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "iSessions",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "iSessions",
            path: "Sources/iSessions"
        ),
        .testTarget(
            name: "iSessionsTests",
            dependencies: ["iSessions"],
            path: "Tests/iSessionsTests",
            resources: [
                .copy("Fixtures")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
