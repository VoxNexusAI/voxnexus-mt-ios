#!/usr/bin/env bash
# Xcode build phase: bundles the model VOXNEXUS_MT_MODEL (a build setting, e.g. in Local.xcconfig, or an
# environment variable) into the app as models/voxnexus-mt.gguf with models/model.json. Without it the app asks the
# user to import a model.
#
# The model's license (VoxNexus MT Community License 1.0, section 5.1) requires its LICENSE, the Gemma Terms of Use
# (GEMMA_TERMS) and the unmodified NOTICE to go with every copy: they have to sit next to the GGUF, as
# `hf download` of the model repository leaves them, and are copied unchanged into models/. The build fails without
# them.
set -euo pipefail
dest="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/models"
model="${VOXNEXUS_MT_MODEL:-}"
if [ -z "$model" ]; then
    rm -rf "$dest"
    exit 0
fi
if [ ! -f "$model" ]; then
    echo "error: VOXNEXUS_MT_MODEL: $model not found"
    exit 1
fi
src=$(dirname "$model")
missing=()
for f in LICENSE NOTICE GEMMA_TERMS; do
    [ -f "$src/$f" ] || missing+=("$f")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "error: VOXNEXUS_MT_MODEL: ${missing[*]} not found next to $(basename "$model"). Download the whole model" \
         "repository, e.g. \`hf download cybernexusai/VoxNexus-MT-0.6B-GGUF --local-dir <dir>\`: its license files" \
         "must ship with the model (see the README, Model)."
    exit 1
fi
filesize() {
    if [ "$(uname)" = Darwin ]; then stat -f %z "$1"; else stat -c %s "$1"; fi
}
mkdir -p "$dest"
size=$(filesize "$model")
# copy the 363 MB file only when it changed (clonefile on APFS makes it cheap anyway)
if [ ! -f "$dest/voxnexus-mt.gguf" ] || [ "$model" -nt "$dest/voxnexus-mt.gguf" ] ||
   [ "$(filesize "$dest/voxnexus-mt.gguf")" != "$size" ]; then
    cp -c "$model" "$dest/voxnexus-mt.gguf" 2>/dev/null || cp "$model" "$dest/voxnexus-mt.gguf"
fi
for f in LICENSE NOTICE GEMMA_TERMS; do
    cp "$src/$f" "$dest/$f"
done
name=$(basename "$model")
printf '{"file":"voxnexus-mt.gguf","name":"%s","size":%s}\n' "$name" "$size" > "$dest/model.json"
echo "bundled $name ($size bytes) with LICENSE, NOTICE and GEMMA_TERMS"
