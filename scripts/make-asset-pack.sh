#!/usr/bin/env bash
# Packs the translation model (a GGUF) into the Apple-hosted asset pack "model" (assets/Manifest.json: essential
# download policy, iOS):
#
#   scripts/make-asset-pack.sh <dir>/VoxNexus-MT-0.6B-Q4_0.gguf [out-dir]    # default out-dir: build/asset-pack
#
# The pack holds models/ as scripts/bundle-model.sh lays it out in the app bundle: voxnexus-mt.gguf, model.json and
# the model's LICENSE, NOTICE and GEMMA_TERMS, which have to sit next to the GGUF (as `hf download` of the model
# repository leaves them; VoxNexus MT Community License 1.0, section 5.1) and are copied unchanged. The packaging
# tool is `xcrun ba-package` (Xcode 26) or `ba-package` on the PATH (Managed Background Assets Developer Tools for
# Linux). Upload the archive with tools/asc/asc.py upload-asset-pack. The speech models have a pack of their own
# (scripts/make-asr-asset-pack.sh), so that neither pack's update downloads the other's files.
set -euo pipefail
model="${1:?usage: scripts/make-asset-pack.sh <model.gguf> [out-dir]}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${2:-$root/build/asset-pack}"
if [ ! -f "$model" ]; then
    echo "error: $model not found"
    exit 1
fi
src=$(dirname "$model")
for f in LICENSE NOTICE GEMMA_TERMS; do
    if [ ! -f "$src/$f" ]; then
        echo "error: $f not found next to $(basename "$model"). Download the whole model repository, e.g." \
             "\`hf download voxnexusai/VoxNexus-MT-0.6B-GGUF --local-dir <dir>\`."
        exit 1
    fi
done
if [ "$(head -c 4 "$model")" != "GGUF" ]; then
    echo "error: $model is not a GGUF file"
    exit 1
fi
if command -v ba-package > /dev/null; then
    pack=(ba-package)
elif [ "$(uname)" = Darwin ]; then
    pack=(xcrun ba-package)
else
    echo "error: ba-package not found (Xcode 26, or the Managed Background Assets Developer Tools for Linux)"
    exit 1
fi
filesize() {
    if [ "$(uname)" = Darwin ]; then stat -f %z "$1"; else stat -c %s "$1"; fi
}
stage="$out/stage"
rm -rf "$stage"
mkdir -p "$stage/models"
# a hard link (or clone) instead of a 346 MiB copy where the file system allows it
ln "$model" "$stage/models/voxnexus-mt.gguf" 2>/dev/null || cp -c "$model" "$stage/models/voxnexus-mt.gguf" \
    2>/dev/null || cp "$model" "$stage/models/voxnexus-mt.gguf"
for f in LICENSE NOTICE GEMMA_TERMS; do
    cp "$src/$f" "$stage/models/$f"
done
size=$(filesize "$model")
printf '{"file":"voxnexus-mt.gguf","name":"%s","size":%s}\n' "$(basename "$model")" "$size" > "$stage/models/model.json"
# the manifest's file selectors are relative to the directory the tool runs in
(cd "$stage" && "${pack[@]}" "$root/assets/Manifest.json" -o "$out/model.aar")
rm -rf "$stage"
echo "$out/model.aar: $(filesize "$out/model.aar") bytes, from $(basename "$model") ($size bytes)"
