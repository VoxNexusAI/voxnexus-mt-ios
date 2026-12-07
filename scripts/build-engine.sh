#!/usr/bin/env bash
# Builds the engine for the iPhone and Mac apps: static libraries for iPhones (arm64), the simulator on Apple silicon
# (arm64) and Macs with Apple silicon (arm64), merged into Engine/build/VoxNexusMT.xcframework with the C header as
# the module CVoxNexusMT. Needs Xcode and CMake.
#
# CPU only, like the Android app, compiled for armv8.2-a with dotprod and fp16: every iPhone that runs iOS 26
# (A13 and later) and every Mac with Apple silicon (M1 and later) has them. NativeEngine.cpuVariant
# (Core/Sources/VoxNexusMTEngine) shows this in About.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS="armv8.2-a+dotprod+fp16"
DEPLOYMENT_TARGET="26.0"
out=Engine/build
jobs=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)

build() {   # build <sdk>: iphoneos, iphonesimulator or macosx
    local sdk=$1 dir="$out/$1" system=()
    [ "$sdk" = macosx ] || system=(-DCMAKE_SYSTEM_NAME=iOS)
    cmake -S Engine -B "$dir" -G "Unix Makefiles" \
        -DCMAKE_BUILD_TYPE=Release \
        ${system[@]+"${system[@]}"} \
        -DCMAKE_OSX_SYSROOT="$sdk" \
        -DCMAKE_OSX_ARCHITECTURES=arm64 \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
        -DBUILD_SHARED_LIBS=OFF \
        -DGGML_NATIVE=OFF \
        -DGGML_CPU_ARM_ARCH="$ARCH_FLAGS" >/dev/null
    cmake --build "$dir" --target voxnexus-mt -j "$jobs"
    # one static library with the engine, llama and ggml
    local libs=()
    for name in voxnexus-mt llama ggml ggml-base ggml-cpu; do
        libs+=("$(find "$dir" -name "lib$name.a" -print -quit)")
    done
    libtool -static -no_warning_for_no_symbols -o "$dir/libvoxnexus-mt-apple.a" "${libs[@]}"
    rm -rf "$dir/include"
    mkdir -p "$dir/include"
    cp Engine/voxnexus-mt.cpp/tools/voxnexus-mt/voxnexus-mt.h "$dir/include/"
    cat > "$dir/include/module.modulemap" <<'MAP'
module CVoxNexusMT {
    header "voxnexus-mt.h"
    link "c++"
    export *
}
MAP
}

build iphoneos
build iphonesimulator
build macosx
rm -rf "$out/VoxNexusMT.xcframework"
xcodebuild -create-xcframework \
    -library "$out/iphoneos/libvoxnexus-mt-apple.a" -headers "$out/iphoneos/include" \
    -library "$out/iphonesimulator/libvoxnexus-mt-apple.a" -headers "$out/iphonesimulator/include" \
    -library "$out/macosx/libvoxnexus-mt-apple.a" -headers "$out/macosx/include" \
    -output "$out/VoxNexusMT.xcframework"
echo "engine: $out/VoxNexusMT.xcframework"
