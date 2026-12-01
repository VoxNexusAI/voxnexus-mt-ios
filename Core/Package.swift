// swift-tools-version: 6.0
// VoxNexusMTCore: everything of the app that is not SwiftUI, tested with `swift test` on macOS and Linux.
// VoxNexusMTEngine: the Swift binding of the voxnexus-mt C library. The iOS app compiles it together with
// Engine/build/VoxNexusMT.xcframework (project.yml); here it is only built when VOXNEXUS_MT_LIB points at the
// shared libraries of scripts/build-engine-host.sh, for the engine tests with a real model:
//   VOXNEXUS_MT_LIB=$PWD/Engine/build/host/bin VOXNEXUS_MT_MODEL=<model.gguf> swift test --package-path Core
import Foundation
import PackageDescription

var products: [Product] = [.library(name: "VoxNexusMTCore", targets: ["VoxNexusMTCore"])]
var targets: [Target] = [
    .target(name: "VoxNexusMTCore", path: "Sources/VoxNexusMTCore"),
    .testTarget(
        name: "VoxNexusMTCoreTests",
        dependencies: ["VoxNexusMTCore"],
        path: "Tests/VoxNexusMTCoreTests"
    ),
]

if let lib = ProcessInfo.processInfo.environment["VOXNEXUS_MT_LIB"], !lib.isEmpty {
    targets += [
        .systemLibrary(name: "CVoxNexusMT", path: "Sources/CVoxNexusMT"),
        .target(
            name: "VoxNexusMTEngine",
            dependencies: ["VoxNexusMTCore", "CVoxNexusMT"],
            path: "Sources/VoxNexusMTEngine",
            linkerSettings: [.unsafeFlags(["-L\(lib)", "-Xlinker", "-rpath", "-Xlinker", lib])]
        ),
        .testTarget(
            name: "VoxNexusMTEngineTests",
            dependencies: ["VoxNexusMTEngine"],
            path: "Tests/VoxNexusMTEngineTests"
        ),
    ]
}

let package = Package(
    name: "VoxNexusMT",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v5]
)
