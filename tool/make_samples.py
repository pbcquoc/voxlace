#!/usr/bin/env python3
"""Builds the two in-app samples from benchmark runs made on the iPhone (real engine output, not hand-written):
the first ~N seconds of a FLEURS recording (CC BY 4.0) and the transcript lines inside it.

Usage: make_samples.py <bench_dir> <ref_audio_dir> [seconds] [run prefix, default t]
  vi: <ref_audio_dir>/vi5.m4a + <bench_dir>/<prefix>_vi5.jsonl -> assets/samples/sample_vi.{m4a,json}
  en: <ref_audio_dir>/en5.m4a + <bench_dir>/<prefix>_en5.jsonl -> assets/samples/sample_en.{m4a,json}
"""
import json, os, subprocess, sys

bench, refs = sys.argv[1], sys.argv[2]
limit = float(sys.argv[3]) if len(sys.argv) > 3 else 80
pre = sys.argv[4] if len(sys.argv) > 4 else 't'
os.makedirs('assets/samples', exist_ok=True)
for lang, audio, run, created in (('vi', 'vi5', f'{pre}_vi5', '2026-12-01T09:00:00'),
                                  ('en', 'en5', f'{pre}_en5', '2026-12-01T09:05:00')):
    segs = []
    for line in open(f'{bench}/{run}.jsonl', encoding='utf-8'):
        if line.strip():
            c = json.loads(line)
            segs += [{'t0': s[0], 't1': s[1], 'text': s[2], 'p': s[3], 'lang': c['lang']} for s in c['segs']]
    keep = [s for s in segs if s['t1'] <= limit * 1000]
    end = keep[-1]['t1'] + 700
    # Peak-normalise to -1 dBFS: the FLEURS clips are quiet (vi peaked at -12 dB) and sounded faint in the app.
    probe = subprocess.run(['ffmpeg', '-hide_banner', '-i', f'{refs}/{audio}.m4a', '-t', f'{end / 1000:.3f}',
                            '-af', 'volumedetect', '-f', 'null', '-'], capture_output=True, text=True).stderr
    gain = -1 - float(probe.split('max_volume:')[1].split('dB')[0])
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', f'{refs}/{audio}.m4a', '-t', f'{end / 1000:.3f}',
                    '-af', f'volume={gain:.1f}dB', '-ac', '1', '-c:a', 'aac', '-b:a', '64k',
                    f'assets/samples/sample_{lang}.m4a'], check=True)
    markers = [{'ms': keep[len(keep) // 2]['t0'] - 300, 'label': ''}]
    json.dump({'created': created, 'durationMs': end, 'markers': markers, 'segments': keep},
              open(f'assets/samples/sample_{lang}.json', 'w'), ensure_ascii=False, indent=0)
    print(lang, len(keep), 'lines', end / 1000, 's')
