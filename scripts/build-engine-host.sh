#!/usr/bin/env bash
# Builds the engine as shared libraries for this machine (Linux or macOS), for the engine tests of the Swift
# package:
#   scripts/build-engine-host.sh
#   VOXNEXUS_MT_LIB=$PWD/Engine/build/host/bin VOXNEXUS_MT_MODEL=<model.gguf> swift test --package-path Core
# ENGINE_CMAKE_ARGS replaces the CPU options, e.g. the flags of the iOS build for a comparison on a Mac:
#   ENGINE_CMAKE_ARGS="-DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16" scripts/build-engine-host.sh
set -euo pipefail
cd "$(dirname "$0")/.."
build=Engine/build/host
read -r -a cpu_args <<< "${ENGINE_CMAKE_ARGS:--DGGML_NATIVE=ON}"
cmake -S Engine -B "$build" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON "${cpu_args[@]}" >/dev/null
cmake --build "$build" --target voxnexus-mt -j "$(getconf _NPROCESSORS_ONLN)"
echo "libraries in $PWD/$build/bin"
