#!/bin/bash
# Runs the Patrol on-device tests on the connected iPhone and prints the timings.
# Usage: tool/device_test.sh [test file]   (default: every test in patrol_test/)
# Env: DEVICE=<udid> to pick the phone, APP_LANG=vi|en to force the UI language, PRO=1 to show the Pro state.
# Screenshots land in build/shots/.
set -uo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:$HOME/.pub-cache/bin"
DEVICE="${DEVICE:?set DEVICE=<iPhone UDID>}"
TEST="${1:-}"
LOG="build/device_test.log"
mkdir -p build

if xcrun devicectl device info lockState --device "$DEVICE" 2>/dev/null | grep -q "passcodeRequired: true"; then
  echo "iPhone is locked. Unlock it (and keep the screen on), then run again." >&2
  exit 2
fi

APP=(--device "$DEVICE" --domain-type appDataContainer --domain-identifier com.voxlace.app)
rm -rf build/ios_results_*.xcresult build/shots build/test_out build/bench
patrol test ${TEST:+-t "$TEST"} --release --no-label ${APP_LANG:+--dart-define=APP_LANG=$APP_LANG} ${PRO:+--dart-define=PRO=$PRO} ${DEMO:+--dart-define=DEMO=$DEMO} ${DEFINES:-} -d "$DEVICE" >"$LOG" 2>&1 &
pid=$!
# Abort instead of hanging forever if the phone locks mid-run (or after TIMEOUT_MIN minutes, default 12).
start=$SECONDS
while kill -0 $pid 2>/dev/null; do
  sleep 10
  if xcrun devicectl device info lockState --device "$DEVICE" 2>/dev/null | grep -q "passcodeRequired: true"; then
    locked=$(( ${locked:-0} + 1 ))
  else
    locked=0
  fi
  if (( locked >= 3 )); then  # ~30 s locked in a row
    echo "iPhone locked during the run — aborting. Unlock it, set Auto-Lock to Never, and run again." >&2
    pkill -P $pid; kill $pid 2>/dev/null; pkill -f "xcodebuild test-without-building" 2>/dev/null
    exit 2
  fi
  if (( SECONDS - start > ${TIMEOUT_MIN:-12} * 60 )); then
    echo "Timed out after ${TIMEOUT_MIN:-12} minutes — aborting." >&2
    pkill -P $pid; kill $pid 2>/dev/null; pkill -f "xcodebuild test-without-building" 2>/dev/null
    exit 3
  fi
done
wait $pid
code=$?

# Timings written by the test on the phone.
for f in results stress playback; do
  rm -f build/$f.txt
  xcrun devicectl device copy from "${APP[@]}" --source Library/test/$f.txt \
    --destination build/$f.txt >/dev/null 2>&1 && cat build/$f.txt
done
xcrun devicectl device copy from "${APP[@]}" --source Library/test/shots \
  --destination build/shots >/dev/null 2>&1 && echo "Screenshots: $(ls build/shots | wc -l | tr -d ' ') in build/shots"
# Exported files (txt/srt/m4a) for checking on the Mac.
xcrun devicectl device copy from "${APP[@]}" --source Library/test/out \
  --destination build/test_out >/dev/null 2>&1 && echo "Exports: $(ls build/test_out 2>/dev/null | tr '\n' ' ')"
# ASR benchmark transcripts and stats (patrol_test/bench_test.dart).
if [[ "$TEST" == *bench* ]]; then
  xcrun devicectl device copy from "${APP[@]}" --source Library/test/bench \
    --destination build/bench >/dev/null 2>&1 && echo "Bench: $(ls build/bench | wc -l | tr -d ' ') files in build/bench"
fi

# Patrol's own summary can say "Total: 0" on devices; the xcresult is authoritative.
R=$(ls -d build/ios_results_*.xcresult 2>/dev/null | tail -1)
if [ -n "$R" ]; then
  xcrun xcresulttool get test-results summary --path "$R" 2>/dev/null |
    python3 -I tool/xcresult_summary.py || code=1
else
  code=1
fi
[ $code -ne 0 ] && echo "FAILED — full log: $LOG"

# The test build only shows "Test starting..." when opened by hand: put the normal app back.
if flutter build ios --release >build/reinstall.log 2>&1 &&
  xcrun devicectl device install app --device "$DEVICE" build/ios/iphoneos/Runner.app >>build/reinstall.log 2>&1; then
  echo "Normal app reinstalled on the phone."
else
  echo "(Could not reinstall the normal app — see build/reinstall.log)"
fi
exit $code
