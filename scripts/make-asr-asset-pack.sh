#!/usr/bin/env bash
# Packs the speech models into the Apple-hosted asset pack "asr" (assets/Manifest-asr.json: essential download
# policy, iOS), separate from the translation model's pack "model" (scripts/make-asset-pack.sh):
#
#   scripts/make-asr-asset-pack.sh <dir> [out-dir]    # default out-dir: build/asset-pack
#
# <dir> has zh/ and en/ with the files of the speech model zips (VoxNexus-ASR-<language>-mnn.zip: encoder.mnn,
# decoder.mnn, joiner.mnn, tokens.txt, LICENSE, NOTICE); they go into asr/<language>/ of the pack, where
# AsrModelStore finds them, with the LICENSE and NOTICE of each zip unchanged (VoxNexus ASR Community License 1.0).
# The packaging tool is `xcrun ba-package` (Xcode 26) or `ba-package` on the PATH. Upload the archive with
# tools/asc/asc.py upload-asset-pack --pack asr.
set -euo pipefail
models="${1:?usage: scripts/make-asr-asset-pack.sh <dir with zh/ and en/> [out-dir]}"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${2:-$root/build/asset-pack}"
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
stage="$out/stage-asr"
rm -rf "$stage"
for lang in zh en; do
    mkdir -p "$stage/asr/$lang"
    for f in encoder.mnn decoder.mnn joiner.mnn tokens.txt LICENSE NOTICE; do
        if [ ! -s "$models/$lang/$f" ]; then
            echo "error: $models/$lang/$f is missing (unzip VoxNexus-ASR-$lang-mnn.zip there)"
            exit 1
        fi
        cp "$models/$lang/$f" "$stage/asr/$lang/$f"
    done
    echo "speech model $lang: $(du -sh "$stage/asr/$lang" | cut -f1)"
done
mkdir -p "$out"
# the manifest's file selectors are relative to the directory the tool runs in
(cd "$stage" && "${pack[@]}" "$root/assets/Manifest-asr.json" -o "$out/asr.aar")
rm -rf "$stage"
echo "$out/asr.aar: $(filesize "$out/asr.aar") bytes"
