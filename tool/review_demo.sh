#!/bin/bash
# Records the demo videos: the Mac captures the iPhone screen over USB while
# patrol_test/review_demo_test.dart drives the app.
#   DEMO=review  (default) -> build/review_demo.mp4      App Review attachment (Guideline 2.1), 720x1280-ish
#   DEMO=preview           -> build/preview_<lang>.mp4   App Store app preview: 886x1920, 30 fps, <= 30 s, stereo AAC
# The test writes "start"/"end" to Library/test/demo_marks.txt; we poll it so the cut uses Mac time (the phone clock can
# differ) and recording stops the moment the test ends (nothing personal that happens afterwards gets captured).
# Env: DEVICE=<udid>, APP_LANG=en|vi.
set -uo pipefail
cd "$(dirname "$0")/.."
DEVICE="${DEVICE:?set DEVICE=<iPhone UDID>}"
DEMO="${DEMO:-review}"
LANG_="${APP_LANG:-en}"
APP=(--device "$DEVICE" --domain-type appDataContainer --domain-identifier com.voxlace.app)
mkdir -p build tool/bin
[ tool/bin/screen_rec -nt tool/screen_rec.swift ] || swiftc -O tool/screen_rec.swift -o tool/bin/screen_rec || exit 1
OUT=build/review_demo.mp4
[ "$DEMO" = preview ] && OUT="build/preview_$LANG_.mp4"
rm -f build/review_raw*.mov build/review_raw.mov.parts.txt build/parts.txt "$OUT" build/demo_marks.txt

# Fixtures (Library/bench/en5.m4a, vi5.m4a, transcripts in Library/test/fixtures) were pushed by tool/push_fixtures.sh.

# Clear old marks on the phone so polling doesn't pick up a previous run.
: >build/empty.txt
xcrun devicectl device copy to "${APP[@]}" --source build/empty.txt --destination Library/test/demo_marks.txt >/dev/null 2>&1

tool/bin/screen_rec build/review_raw.mov 900 >build/screen_rec.log 2>&1 &
rec=$!
until grep -q recording build/screen_rec.log || ! kill -0 $rec 2>/dev/null; do sleep 0.5; done
grep -q recording build/screen_rec.log || { cat build/screen_rec.log; exit 1; }
REC0=$(awk '/^recording/{print $2}' build/screen_rec.log)  # wall time the recorder actually started

DEVICE=$DEVICE APP_LANG=$LANG_ DEMO=$DEMO tool/device_test.sh patrol_test/review_demo_test.dart &
run=$!

START="" END=""
while kill -0 $run 2>/dev/null; do
  if xcrun devicectl device copy from "${APP[@]}" --source Library/test/demo_marks.txt \
    --destination build/demo_marks.txt >/dev/null 2>&1; then
    now=$(python3 -c 'import time;print(time.time())')
    [ -z "$START" ] && grep -q '^start' build/demo_marks.txt && START=$now
    if grep -q '^end' build/demo_marks.txt; then END=$now; break; fi
  fi
  sleep 0.5
done
kill -INT $rec; wait $rec
# The recorder starts a new part whenever the phone's capture stream stops (audio playback does that): join them.
# Parts: build/review_raw.mov, review_raw.part1.mov, ... (listed from disk; the recorder's own list can miss the last).
STOP_WALL=$(python3 -c 'import time;print(time.time())')
ls build/review_raw.part*.mov >/dev/null 2>&1 && {
  cp build/review_raw.mov build/review_raw.part0.mov
  : >build/parts.txt
  n=0
  while [ -f "build/review_raw.part$n.mov" ]; do
    f="build/review_raw.part$n.mov"
    ffprobe -v error -show_entries format=duration -of csv=p=0 "$f" >/dev/null 2>&1 && echo "file '$PWD/$f'" >>build/parts.txt
    n=$((n + 1))
  done
  ffmpeg -y -loglevel error -f concat -safe 0 -i build/parts.txt -an -c:v libx264 -crf 18 -preset fast \
    -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2,setsar=1" build/review_joined.mov && mv build/review_joined.mov build/review_raw.mov
  echo "joined $(wc -l <build/parts.txt | tr -d ' ') parts"
}
cat build/screen_rec.log
wait $run
code=$?

[ -n "$START" ] || { echo "no start mark — nothing to cut"; exit 1; }
python3 -I - "$REC0" "$START" "${END:-0}" "$DEMO" "$OUT" "$STOP_WALL" <<'PY'
import sys, subprocess, re
from datetime import datetime
rec, start, end = map(float, sys.argv[1:4]); demo, out = sys.argv[4:6]
dur = float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0',
                            'build/review_raw.mov'], capture_output=True, text=True).stdout)
ss = max(0, start - rec - 2.5)  # polling lag ≈ 1–2 s; the test idles before the mark
to = min(dur, end - rec) if end else dur
# The recorder drops frames while the phone shows the UI Automation passcode prompt / Patrol's "Test starting" screen,
# so the raw file is shorter than wall time and a wall-clock cut lands late. Recording stops right after the end
# mark, so cut backwards from the file's end, using the phone's own start→end span (no frame loss inside the test).
marks = {}
for line in open('build/demo_marks.txt'):
    k, v = line.split()
    marks[k] = datetime.fromisoformat(v.replace('Z', '+00:00')).timestamp()
if end and 'start' in marks and 'end' in marks:
    lag = min(max(end - marks['end'], 0), 3)  # poll delay between the end mark and stopping the recorder
    to = max(0, dur - lag)
    # The start mark is written 1 s after pressHome: begin right at it, already on the home screen.
    ss = max(0, to - (marks['end'] - marks['start']))
# Several parts (the capture restarted): map Mac wall times onto the joined file. Each part is counted backwards
# from the moment it stopped, because frames drop at the front (passcode prompt, "Test starting") but not later.
import os
if os.path.exists('build/parts.txt'):
    files = [l.split("'")[1] for l in open('build/parts.txt') if l.strip()]
    durs = [float(subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', f],
                                 capture_output=True, text=True).stdout) for f in files]
    starts = [rec] + [float(m) for m in re.findall(r'restarted part \d+ ([0-9.]+)', open('build/screen_rec.log').read())]
    starts = starts[:len(files)]
    stops = [x - 0.2 for x in starts[1:]] + [float(sys.argv[6])]
    def pos(t):
        cum = 0
        for k in range(len(files)):
            if k == len(files) - 1 or t < starts[k + 1]:
                return max(cum, cum + durs[k] - (stops[k] - t))
            cum += durs[k]
    ss = pos(start + 0.2)  # START: when the Mac saw the mark; measured: home screen shows ~1.3 s after pos(start - 1.2)
    to = pos(end - 0.5) if end else sum(durs)
    print('parts', [round(d, 1) for d in durs], f'cut {ss:.1f}-{to:.1f}')
vf = 'scale=-2:1280'
if demo == 'review':
    # The iOS home screen: blur the widget row (Photos widget, Weather location) until the app has launched.
    # The launch is the first big scene change after the start (openApp comes 2 s after the mark).
    sc = subprocess.run(['ffmpeg', '-hide_banner', '-ss', f'{ss + 1.5:.2f}', '-t', '15', '-i', 'build/review_raw.mov',
                         '-vf', "select='gt(scene,0.2)',showinfo", '-an', '-f', 'null', '-'],
                        capture_output=True, text=True).stderr
    hit = re.search(r'pts_time:([0-9.]+)', sc)
    until = (1.5 + float(hit.group(1)) + 0.7) if hit else 10
    print(f'home-screen widgets blurred for the first {until:.1f}s')
    vf = ('split[a][b];[b]crop=iw:ih*0.24:0:ih*0.05,boxblur=30:3[w];'
          f"[a][w]overlay=0:H*0.05:enable='lt(t,{until:.2f})',setpts=PTS-STARTPTS,scale=-2:1280")
if demo == 'preview':
    to = min(to, ss + 29.5)  # Apple: 15–30 s
    cmd = ['ffmpeg', '-y', '-loglevel', 'error', '-ss', f'{ss:.1f}', '-to', f'{to:.1f}', '-i', 'build/review_raw.mov',
           '-f', 'lavfi', '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000',
           '-vf', 'setpts=PTS-STARTPTS,scale=886:1920,setsar=1,fps=30', '-map', '0:v', '-map', '1:a', '-shortest',
           '-c:v', 'libx264', '-profile:v', 'high', '-level', '4.0', '-b:v', '10M', '-maxrate', '12M', '-bufsize', '12M',
           '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', out]
else:
    cmd = ['ffmpeg', '-y', '-loglevel', 'error', '-ss', f'{ss:.1f}', '-to', f'{to:.1f}', '-i', 'build/review_raw.mov',
           '-vf', vf, '-c:v', 'libx264', '-crf', '26', '-preset', 'medium', '-an', out]
subprocess.run(cmd, check=True)
print(f'trimmed {ss:.1f}s → {to:.1f}s ({to - ss:.1f}s) -> {out}')

# The lead-in can still catch Patrol's black "Test starting..." screen: drop any black frames at the very start.
det = subprocess.run(['ffmpeg', '-hide_banner', '-i', out, '-t', '4', '-vf', 'blackdetect=d=0.03:pix_th=0.15:pic_th=0.80',
                      '-an', '-f', 'null', '-'], capture_output=True, text=True).stderr
m = re.search(r'black_start:0(?:\.0+)? black_end:([0-9.]+)', det)
if m:
    cut = float(m.group(1)) + 0.05
    tmp = out + '.tmp.mp4'
    i = cmd.index('-ss')
    cmd2 = cmd[:i] + ['-ss', f'{ss + cut:.2f}'] + cmd[i + 2:]
    cmd2[-1] = tmp
    subprocess.run(cmd2, check=True)
    import os
    os.replace(tmp, out)
    print(f'dropped {cut:.2f}s of black lead-in')
PY
exit $code
