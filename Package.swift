// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Tempo",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Tempo", targets: ["TempoApp"]),
        .executable(name: "tempo-emit", targets: ["tempo-emit"]),
    ],
    targets: [
        .target(name: "TempoCore"),
        .target(name: "TempoEngine", dependencies: ["TempoCore"]),
        .target(name: "TempoHooks", dependencies: ["TempoCore"]),
        .target(name: "TempoChats", dependencies: ["TempoCore"]),
        .target(name: "TempoSync", dependencies: ["TempoCore"]),
        .target(name: "TempoUpdate"),
        .target(name: "TempoUI", dependencies: ["TempoCore"], resources: [.process("Resources")]),
        .executableTarget(name: "TempoApp", dependencies: ["TempoChats", "TempoCore", "TempoEngine", "TempoHooks", "TempoSync", "TempoUI", "TempoUpdate"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        .executableTarget(name: "tempo-emit", dependencies: ["TempoCore"]),
        .testTarget(name: "TempoCoreTests", dependencies: ["TempoCore"]),
        .testTarget(name: "TempoHooksTests", dependencies: ["TempoCore", "TempoHooks", "tempo-emit"]),
        .testTarget(name: "TempoChatsTests", dependencies: ["TempoChats", "TempoCore"]),
        .testTarget(name: "TempoSyncTests", dependencies: ["TempoCore", "TempoSync"]),
        .testTarget(name: "TempoUpdateTests", dependencies: ["TempoUpdate"]),
        .testTarget(name: "TempoEngineTests", dependencies: ["TempoCore", "TempoEngine"]),
    ]
)
