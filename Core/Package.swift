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

// VoxNexusASREngine: the Swift binding of the VoxNexus-sherpa-mnn C API, compiled into the app like VoxNexusMTEngine;
// here built when SHERPA_MNN_DIR points at its Linux package (scripts/fetch-sherpa-mnn.sh host), for the speech tests
// with the real models:
//   SHERPA_MNN_DIR=$PWD/Engine/build/sherpa-host VNMT_ASR_MODELS=<dir with zh/ and en/> VNMT_ASR_WAVS=<dir> \
//       swift test --package-path Core --filter AsrEngineTests
if let sherpa = ProcessInfo.processInfo.environment["SHERPA_MNN_DIR"], !sherpa.isEmpty {
    targets += [
        .systemLibrary(name: "CSherpaMnn", path: "Sources/CSherpaMnn"),
        .target(
            name: "VoxNexusASREngine",
            dependencies: ["VoxNexusMTCore", "CSherpaMnn"],
            path: "Sources/VoxNexusASREngine",
            swiftSettings: [.unsafeFlags(["-Xcc", "-I\(sherpa)/include"])],
            linkerSettings: [.unsafeFlags(["-L\(sherpa)/lib", "-Xlinker", "-rpath", "-Xlinker", "\(sherpa)/lib"])]
        ),
        .testTarget(
            name: "VoxNexusASREngineTests",
            dependencies: ["VoxNexusASREngine"],
            path: "Tests/VoxNexusASREngineTests",
            swiftSettings: [.unsafeFlags(["-Xcc", "-I\(sherpa)/include"])]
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
