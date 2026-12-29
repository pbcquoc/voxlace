#!/usr/bin/env python3
"""Builds long benchmark recordings with a known transcript and known timestamps.

Source: Google FLEURS test split (CC BY 4.0), real human read speech with names and numbers.
Each unique sentence is used once; clips are joined with 0.8 s of silence.

Usage: make_bench_audio.py <fleurs_dir> <out_dir> <minutes> <lang: vi|en|mix> <name> [gap_s]
  gap_s > 0.8 adds that much quiet room noise (-50 dBFS) between sentences: a hallucination test.
Writes <name>.wav (16 kHz mono), <name>.m4a (AAC, what the app really gets) and <name>.json:
  {"lang", "duration", "items": [{"t0", "t1", "speech_t0", "lang", "raw", "norm"}]}
"""
import json, os, subprocess, sys, wave
import numpy as np

SR = 16000
GAP = 0.8


def load_tsv(path):
    rows, seen = [], set()
    for line in open(path, encoding='utf-8'):
        c = line.rstrip('\n').split('\t')
        if c[0] in seen:
            continue
        seen.add(c[0])
        rows.append({'file': c[1], 'raw': c[2], 'norm': c[3]})
    return rows


def read_wav(path):
    # FLEURS clips are 16 kHz mono IEEE-float WAV (format 3), which the wave module can't read.
    b = open(path, 'rb').read()
    i, fmt, data = 12, None, None
    while i + 8 <= len(b):
        cid, size = b[i:i + 4], int.from_bytes(b[i + 4:i + 8], 'little')
        if cid == b'fmt ':
            fmt = (int.from_bytes(b[i + 8:i + 10], 'little'), int.from_bytes(b[i + 10:i + 12], 'little'),
                   int.from_bytes(b[i + 12:i + 16], 'little'), int.from_bytes(b[i + 22:i + 24], 'little'))
        elif cid == b'data':
            data = b[i + 8:i + 8 + size]
        i += 8 + size + (size & 1)
    tag, ch, sr, bits = fmt
    assert ch == 1 and sr == SR, (path, fmt)
    if tag == 3:
        return np.frombuffer(data, dtype=np.float32).copy()
    return np.frombuffer(data, dtype=np.int16).astype(np.float32) / 32768


def speech_start(x):
    # first 20 ms frame whose RMS is above 10 % of the clip's loud frames
    f = x[: len(x) // 320 * 320].reshape(-1, 320)
    rms = np.sqrt((f**2).mean(1))
    th = np.percentile(rms, 90) * 0.1
    idx = np.argmax(rms > th)
    return idx * 0.02


def main():
    fleurs, out, minutes, lang, name = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4], sys.argv[5]
    os.makedirs(out, exist_ok=True)
    src = {'vi': load_tsv(f'{fleurs}/vi_vn.tsv'), 'en': load_tsv(f'{fleurs}/en_us.tsv')}
    order = []
    if lang == 'mix':  # alternate 2 VI sentences, 2 EN sentences
        i = 0
        while i + 1 < min(len(src['vi']), len(src['en'])):
            order += [('vi', src['vi'][i]), ('vi', src['vi'][i + 1]), ('en', src['en'][i]), ('en', src['en'][i + 1])]
            i += 2
    else:
        order = [(lang, r) for r in src[lang]]
    parts, items, t = [], [], 0.0
    gap_s = float(sys.argv[6]) if len(sys.argv) > 6 else GAP
    rng = np.random.default_rng(7)
    gap = (rng.standard_normal(int(gap_s * SR)) * 0.003).astype(np.float32) if gap_s > GAP else np.zeros(
        int(GAP * SR), np.float32)
    for lg, r in order:
        if t >= minutes * 60:
            break
        x = read_wav(f"{fleurs}/{'vi_vn' if lg == 'vi' else 'en_us'}/test/{r['file']}")
        d = len(x) / SR
        items.append({'t0': round(t, 3), 't1': round(t + d, 3), 'speech_t0': round(t + speech_start(x), 3), 'lang': lg,
                      'raw': r['raw'], 'norm': r['norm']})
        parts += [x, gap]
        t += d + len(gap) / SR
    y = np.concatenate(parts)
    with wave.open(f'{out}/{name}.wav', 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.clip(y, -1, 1) * 32767).astype(np.int16).tobytes())
    subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', f'{out}/{name}.wav', '-ar', '44100', '-c:a', 'aac',
                    '-b:a', '64k', f'{out}/{name}.m4a'], check=True)
    json.dump({'lang': lang, 'duration': round(len(y) / SR, 3), 'items': items}, open(f'{out}/{name}.json', 'w'),
              ensure_ascii=False, indent=0)
    print(name, f'{len(y) / SR / 60:.1f} min', len(items), 'sentences')


main()
