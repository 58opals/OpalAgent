// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "OpalAgent",
    platforms: [.macOS("27.2")],
    products: [
        .library(name: "AgentValues", targets: ["AgentValues"]),
        .library(name: "AgentClient", targets: ["AgentClient"]),
        .library(name: "AgentAppIntents", targets: ["AgentAppIntents"]),
        .executable(name: "AgentService", targets: ["AgentService"]),
        .executable(name: "StoreLockProbe", targets: ["StoreLockProbe"]),
        .executable(name: "AgentServiceFixture", targets: ["AgentServiceFixture"])
    ],
    dependencies: [
        .package(url: "https://github.com/58opals/OpalBase.git", revision: "1c1f90807110cca32afc6caebbdf218f750c3b67"),
        .package(url: "https://github.com/58opals/OpalDiagnostics.git", revision: "393325d11591bf87c65288f7755337491b4b41b1")
    ],
    targets: [
        .target(name: "AgentValues"),
        .target(name: "AgentNativeIPC", dependencies: ["AgentValues"]),
        .target(name: "AgentClient", dependencies: ["AgentValues", "AgentNativeIPC"]),
        .target(name: "AgentAppIntents", dependencies: ["AgentClient", "AgentValues"]),
        .systemLibrary(name: "CSQLite"),
        .target(name: "AgentServiceCore", dependencies: [.product(name: "OpalDiagnostics", package: "OpalDiagnostics"), "AgentValues", "AgentNativeIPC", "CSQLite", .product(name: "OpalBase", package: "OpalBase")]),
        .executableTarget(name: "AgentService", dependencies: [.product(name: "OpalDiagnostics", package: "OpalDiagnostics"), "AgentValues", "AgentServiceCore"]),
        .executableTarget(name: "AgentServiceFixture", dependencies: ["AgentNativeIPC", "AgentClient", "AgentValues", "AgentServiceCore", .product(name: "OpalBase", package: "OpalBase")]),
        .executableTarget(name: "StoreLockProbe", dependencies: ["AgentServiceCore"]),
        .testTarget(name: "AgentNativeIPCTests", dependencies: ["AgentNativeIPC", "AgentClient", "AgentValues"]),
        .testTarget(name: "AgentServiceIntegrationTests", dependencies: ["AgentNativeIPC", "AgentServiceFixture", "AgentClient", "AgentValues", "AgentServiceCore", .product(name: "OpalBase", package: "OpalBase")]),
        .testTarget(name: "AgentClientTests", dependencies: ["AgentClient", "AgentValues"]),
        .testTarget(name: "AgentAppIntentsTests", dependencies: ["AgentAppIntents", "AgentClient", "AgentValues"]),
        .testTarget(name: "AgentServiceCoreTests", dependencies: [.product(name: "OpalDiagnostics", package: "OpalDiagnostics"), "AgentServiceCore", "AgentClient", "AgentAppIntents", "AgentNativeIPC", "AgentValues", "CSQLite", .product(name: "OpalBase", package: "OpalBase")], resources: [.copy("Fixtures/LegacyGrantV2")])
    ],
    swiftLanguageModes: [.v6]
)
