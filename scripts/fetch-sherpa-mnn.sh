#!/usr/bin/env bash
# Downloads the prebuilt VoxNexus-sherpa-mnn speech recognition runtime, pinned by version and SHA-256:
#   scripts/fetch-sherpa-mnn.sh         the iOS XCFramework and the static libraries for Macs with Apple silicon ->
#                                       Engine/build/VoxNexusSherpaMnn.xcframework (iPhone, simulator and Mac), with
#                                       the C header as the module CSherpaMnn (in Headers/CSherpaMnn/, so that it does
#                                       not collide with the engine's module map). Needs Xcode.
#   scripts/fetch-sherpa-mnn.sh host    the shared libraries for Linux x86_64 -> Engine/build/sherpa-host, for the
#                                       speech tests of the Swift package (SHERPA_MNN_DIR, see Core/Package.swift)
# The static libraries link nothing but the C and C++ runtimes. Needs curl, tar and shasum or sha256sum.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=v0.1.1
BASE=https://github.com/VoxNexusAI/VoxNexus-sherpa-mnn/releases/download/$VERSION
out=Engine/build

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

fetch() {   # fetch <package> <sha256> <dir>: download, check, unpack into <dir>
    local package=$1 expected=$2 dir=$3 tmp
    tmp=$(mktemp -d)
    curl -fsSL --retry 3 -o "$tmp/$package.tar.gz" "$BASE/$package.tar.gz"
    local actual
    actual=$(sha256 "$tmp/$package.tar.gz")
    if [ "$actual" != "$expected" ]; then
        echo "SHA-256 mismatch for $package.tar.gz: $actual, expected $expected" >&2
        exit 1
    fi
    tar -xzf "$tmp/$package.tar.gz" -C "$tmp"
    rm -rf "$dir"
    mkdir -p "$(dirname "$dir")"
    mv "$tmp/$package" "$dir"
    rm -rf "$tmp"
}

if [ "${1:-}" = "host" ]; then
    dir=$out/sherpa-host
    if [ "$(cat "$dir/VERSION" 2>/dev/null)" = "$VERSION" ]; then echo "sherpa-mnn $VERSION in $dir"; exit 0; fi
    fetch "VoxNexus-sherpa-mnn-$VERSION-linux-x64" e3aaf6ef5b2beffba1500df4e077e98e9d9a2c8c3a64480176a910bc448e8977 "$dir"
    echo "$VERSION" > "$dir/VERSION"
    echo "sherpa-mnn $VERSION in $PWD/$dir (SHERPA_MNN_DIR)"
    exit 0
fi

xcf=$out/VoxNexusSherpaMnn.xcframework
stamp="$VERSION ios macos-arm64"
if [ "$(cat "$out/sherpa-mnn.version" 2>/dev/null)" = "$stamp" ] && [ -d "$xcf" ]; then
    echo "sherpa-mnn $VERSION in $xcf"
    exit 0
fi
ios=$out/sherpa-mnn-ios
mac=$out/sherpa-mnn-macos
fetch "VoxNexus-sherpa-mnn-$VERSION-ios-xcframework" 2a064807a13f457a8018233f232075d8edcf44646a2bca15e23d3e166199005b "$ios"
fetch "VoxNexus-sherpa-mnn-$VERSION-macos-arm64" 2c8821fda37d040344819e880385f38718e2c4d987e0733368841f4d0c19e4a3 "$mac"
# the Mac package has one static library per component: merged into one, like the iOS slices (the C++ API is not used)
macLibs=()
for lib in "$mac"/lib/*.a; do
    case "$lib" in *cxx-api*) ;; *) macLibs+=("$lib") ;; esac
done
libtool -static -no_warning_for_no_symbols -o "$mac/libVoxNexusSherpaMnn.a" "${macLibs[@]}"
slices=()
for slice in "$ios"/VoxNexusSherpaMnn.xcframework/*/; do
    if [ -f "$slice/libVoxNexusSherpaMnn.a" ]; then
        slices+=(-library "$slice/libVoxNexusSherpaMnn.a" -headers "$slice/Headers")
    fi
done
rm -rf "$xcf"
xcodebuild -create-xcframework "${slices[@]}" -library "$mac/libVoxNexusSherpaMnn.a" -headers "$mac/include" \
    -output "$xcf" >/dev/null
rm -rf "$ios" "$mac"
for headers in "$xcf"/*/Headers; do
    # only the C API: the C++ headers of MNN and sherpa are not needed and would only crowd the include path
    rm -rf "$headers/MNN" "$headers/sherpa-mnn/c-api/cxx-api.h"
    mkdir -p "$headers/CSherpaMnn"
    cat > "$headers/CSherpaMnn/module.modulemap" <<'MAP'
module CSherpaMnn {
    header "../sherpa-mnn/c-api/c-api.h"
    link "c++"
    export *
}
MAP
done
echo "$stamp" > "$out/sherpa-mnn.version"
echo "sherpa-mnn: $xcf ($(ls "$xcf" | grep -v Info.plist | tr '\n' ' '))"
