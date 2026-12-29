#!/bin/bash
# Acceptance tests 1 + 4 on the phone (patrol_test/e2e_test.dart), then checks the exports on the Mac:
# clip length vs the selected range, SRT cues timed from 0 and inside the clip.
# Usage: tool/e2e.sh   (E2E_ONLY=vi45.m4a to run one file)
set -uo pipefail
cd "$(dirname "$0")/.."
DEVICE="${DEVICE:?set DEVICE=<iPhone UDID>}"
xcrun devicectl device copy to --device "$DEVICE" --domain-type appDataContainer --domain-identifier com.voxlace.app \
  --source ${TARGETS:-build/targets.json} --destination Library/bench/targets.json >/dev/null
TIMEOUT_MIN=${TIMEOUT_MIN:-150} DEFINES="${E2E_ONLY:+--dart-define=E2E_ONLY=$E2E_ONLY} ${E2E_ONLINE:+--dart-define=E2E_ONLINE=true}" tool/device_test.sh patrol_test/e2e_test.dart
code=$?
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer --domain-identifier com.voxlace.app \
  --source Library/test/e2e.txt --destination build/e2e.txt >/dev/null 2>&1 && cat build/e2e.txt
mkdir -p build/fixtures
for f in vi45 en45; do xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer --domain-identifier com.voxlace.app \
  --source Library/test/fixtures/$f.jsonl --destination build/fixtures/$f.jsonl >/dev/null 2>&1; done
echo "--- exports (Mac check)"
for m in build/test_out/*.m4a; do
  [ -f "$m" ] || continue
  base="${m%.m4a}"
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$m")
  first=$(grep -m1 -- '-->' "$base.srt" | cut -d' ' -f1)
  last=$(grep -- '-->' "$base.srt" | tail -1 | cut -d' ' -f3)
  echo "$(basename "$m"): ${dur}s, SRT first cue $first, last cue ends $last"
done
for f in build/test_out/range_*.txt; do [ -f "$f" ] && echo "$(basename "$f"): $(cat "$f") ms"; done
exit $code
