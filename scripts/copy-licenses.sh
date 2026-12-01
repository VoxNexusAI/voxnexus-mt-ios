#!/usr/bin/env bash
# Xcode build phase: copies the license texts shown under About > Open-source licenses into the app (licenses/).
set -euo pipefail
dest="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/licenses"
rm -rf "$dest"
mkdir -p "$dest"
cp "$SRCROOT/LICENSE" "$dest/voxnexus-mt-ios.txt"
cp "$SRCROOT/Engine/voxnexus-mt.cpp/LICENSE" "$dest/voxnexus-mt-cpp.txt"
cp "$SRCROOT"/licenses/*.txt "$dest/"
