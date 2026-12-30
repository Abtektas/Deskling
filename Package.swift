// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Assistant",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "AssistantCore"),
        // The app's real name is set in scripts/build-app.sh.
        .executableTarget(name: "App", dependencies: ["AssistantCore"]),
        .target(name: "FakeMac", dependencies: ["AssistantCore"]),
        .executableTarget(name: "Probe", dependencies: ["AssistantCore", "FakeMac"]),
        .testTarget(name: "AssistantCoreTests", dependencies: ["AssistantCore", "FakeMac"]),
        .testTarget(name: "AppTests", dependencies: ["App", "AssistantCore"]),
    ]
)
