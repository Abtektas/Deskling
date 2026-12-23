// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LocalAssistant",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "AssistantCore"),
        .executableTarget(name: "LocalAssistant", dependencies: ["AssistantCore"]),
        .target(name: "FakeMac", dependencies: ["AssistantCore"]),
        .executableTarget(name: "Probe", dependencies: ["AssistantCore", "FakeMac"]),
        .testTarget(name: "AssistantCoreTests", dependencies: ["AssistantCore", "FakeMac"]),
    ]
)
