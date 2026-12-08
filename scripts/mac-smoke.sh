#!/usr/bin/env bash
# Runs the Mac app's debug test hooks with the real models and checks what it logs (CI, or on a Mac):
#   scripts/mac-smoke.sh <VoxNexusMT.app> <model.gguf> [<speech models dir with zh/ and en/> <zh.wav>]
# 1. the cases of tools/cases.tsv through the UI path (-vnmtCases): every case translated, no error;
# 2. with the speech models, the WAV file recognized as a hold in Chinese would be and translated (-vnmtSpeech);
# 3. the Services menu's two entries with an English sentence (VNMT_QUICK_TEXT): "Translate and Replace" returns a
#    Chinese translation, "Translate" shows it in the quick translate panel.
# The app must be a Debug build without the sandbox (built with CODE_SIGNING_ALLOWED=NO): it reads the files named in
# its environment and the cases from ~/Documents. The log and a screenshot per run go to build/mac-smoke/.
set -euo pipefail
cd "$(dirname "$0")/.."

app=$1 model=$2 speech=${3:-} wav=${4:-}
exe="$app/Contents/MacOS/VoxNexusMT"
out=build/mac-smoke
rm -rf "$out"
mkdir -p "$out" "$HOME/Documents"

log stream --level info --style compact --predicate 'subsystem == "ai.voxnexus.mt"' > "$out/app.log" 2>&1 &
logger=$!
trap 'kill "$logger" 2>/dev/null || true' EXIT
sleep 2

count() { grep -c "$1" "$out/app.log" || true; }

run() {   # run <name> <seconds> <command...>: starts the app, waits for one more VNMT_DONE line, quits the app
    local name=$1 limit=$2
    shift 2
    local before waited=0
    before=$(count VNMT_DONE)
    "$@" > "$out/$name.out" 2>&1 &
    local pid=$!
    while [ "$(count VNMT_DONE)" -le "$before" ]; do
        if ! kill -0 "$pid" 2>/dev/null; then
            echo "$name: the app quit"
            tail -n 30 "$out/$name.out"
            return 1
        fi
        if [ "$waited" -ge "$limit" ]; then
            echo "$name: no VNMT_DONE after $limit s"
            kill "$pid" 2>/dev/null || true
            return 1
        fi
        sleep 2
        waited=$((waited + 2))
    done
    sleep 1
    screencapture -x "$out/$name.png" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    echo "$name: done after about $waited s"
}

status=0
cp tools/cases.tsv "$HOME/Documents/vnmt-cases.tsv"
run cases 600 env VNMT_MODEL="$model" "$exe" -vnmtCases vnmt-cases.tsv || status=1
cases=$(grep -c '^[^#]' tools/cases.tsv || true)
results=$(count VNMT_RESULT)
if [ "$results" -ne "$cases" ] || grep VNMT_RESULT "$out/app.log" | grep -q '"error"'; then
    echo "cases: $results results for $cases cases, or an error"
    status=1
fi

if [ -n "$speech" ] && [ -f "$wav" ]; then
    run speech 300 env VNMT_MODEL="$model" VNMT_SPEECH_MODELS="$speech" VNMT_SPEECH_WAV="$wav" \
        VNMT_SPEECH_PAIR=zh-Hans:en "$exe" || status=1
    if ! grep 'VNMT_SPEECH' "$out/app.log" | grep -q '"text":"[^"]'; then
        echo "speech: no text recognized"
        status=1
    fi
else
    echo "speech: skipped (no speech models)"
fi

run quick 300 env VNMT_MODEL="$model" VNMT_QUICK_TEXT="Good morning, everyone." VNMT_QUICK_PAIR=en:zh-Hans "$exe" \
    || status=1
# a translation in Chinese characters, from both entries, and the panel on screen
if ! grep 'VNMT_SERVICE' "$out/app.log" | grep '"action":"replace"' | grep -q -E '"text":"[^"G]'; then
    echo "quick: Translate and Replace returned no translation"
    status=1
fi
if ! grep 'VNMT_SERVICE' "$out/app.log" | grep '"action":"panel"' | grep '"panel":true' | grep -q -E '"text":"[^"G]'; then
    echo "quick: the panel shows no translation"
    status=1
fi

grep -E "VNMT_RESULT|VNMT_SPEECH|VNMT_SERVICE|VNMT_DONE|speech model|engine|service" "$out/app.log" | cut -c1-400 || true
exit $status
