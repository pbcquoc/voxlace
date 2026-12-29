#!/bin/bash
# Copies test fixtures into the app's container on the phone:
#   Library/bench/   long FLEURS recordings (+ reference .json, targets.json) from $BENCH (tool/bench/make_bench_audio.py)
#   Library/test/fixtures/  engine transcripts used by the UX test (build/fixtures/*.jsonl)
set -uo pipefail
cd "$(dirname "$0")/.."
DEVICE="${DEVICE:?set DEVICE=<iPhone UDID>}"
BENCH="${BENCH:-$HOME/Downloads/whisper_dl/bench}"
APP=(--device "$DEVICE" --domain-type appDataContainer --domain-identifier com.voxlace.app)
put() { xcrun devicectl device copy to "${APP[@]}" --source "$1" --destination "$2" >/dev/null 2>&1 && echo "  $2" || echo "  FAILED $2"; }
for f in vi5 en5 mix6 vi45 en45 vi45s en45s ja1 ko1 mixko owner_short; do
  [ -f "$BENCH/$f.m4a" ] && put "$BENCH/$f.m4a" "Library/bench/$f.m4a"
  [ -f "$BENCH/$f.json" ] && put "$BENCH/$f.json" "Library/bench/$f.json"
done
[ -f build/targets.json ] && put build/targets.json Library/bench/targets.json
for f in build/fixtures/*.jsonl; do [ -f "$f" ] && put "$f" "Library/test/fixtures/$(basename "$f")"; done
