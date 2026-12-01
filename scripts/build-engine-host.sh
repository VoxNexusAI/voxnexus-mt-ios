#!/usr/bin/env bash
# Builds the engine as shared libraries for this machine (Linux or macOS), for the engine tests of the Swift
# package:
#   scripts/build-engine-host.sh
#   VOXNEXUS_MT_LIB=$PWD/Engine/build/host/bin VOXNEXUS_MT_MODEL=<model.gguf> swift test --package-path Core
set -euo pipefail
cd "$(dirname "$0")/.."
build=Engine/build/host
cmake -S Engine -B "$build" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON -DGGML_NATIVE=ON >/dev/null
cmake --build "$build" --target voxnexus-mt -j "$(getconf _NPROCESSORS_ONLN)"
echo "libraries in $PWD/$build/bin"
