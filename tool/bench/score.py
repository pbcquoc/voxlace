#!/usr/bin/env python3
"""Scores on-device benchmark runs against the FLEURS-based references.

Usage: score.py <bench_dir with <run>.json/.jsonl> <ref_dir with <audio>.json> [--md out.md]

Per run:
  RTF        processing time / audio time (asr only, and wall incl. model load)
  WER / CER  word / character error rate after lower-casing and dropping punctuation
  WER-nd     WER with Vietnamese diacritics removed from both sides (WER - WER-nd ≈ cost of wrong diacritics)
  diacritic  share of reference words recognised with the right letters but wrong diacritics/tone
  names      share of capitalised mid-sentence reference words (proper names) found in the sentence's hypothesis
  numbers    share of reference numbers (digit strings) found in the sentence's hypothesis
  drift      |segment start - sentence speech start| for segments that begin a reference sentence (median/p90/max)
  lang       share of chunks whose language matches the reference (auto mode)
"""
import json, os, re, statistics, sys, unicodedata

PUNCT = re.compile(r"[^\w\s]", re.UNICODE)


def norm(s):
    s = unicodedata.normalize('NFC', s.lower())
    s = s.replace('’', "'").replace("'", '')
    s = PUNCT.sub(' ', s).replace('_', ' ')
    return s.split()


def fold(w):
    w = unicodedata.normalize('NFD', w).replace('đ', 'd').replace('Đ', 'D')
    return ''.join(c for c in w if unicodedata.category(c) != 'Mn')


def align(ref, hyp):
    """Levenshtein with backtrace. Returns (errors, [(op, r, h)])."""
    n, m = len(ref), len(hyp)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1):
        d[i][0] = i
    for j in range(m + 1):
        d[0][j] = j
    for i in range(1, n + 1):
        ri = ref[i - 1]
        row, prev = d[i], d[i - 1]
        for j in range(1, m + 1):
            row[j] = min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (ri != hyp[j - 1]))
    ops, i, j = [], n, m
    while i > 0 or j > 0:
        if i > 0 and j > 0 and d[i][j] == d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]):
            ops.append(('=' if ref[i - 1] == hyp[j - 1] else 's', ref[i - 1], hyp[j - 1]))
            i, j = i - 1, j - 1
        elif i > 0 and d[i][j] == d[i - 1][j] + 1:
            ops.append(('d', ref[i - 1], None))
            i -= 1
        else:
            ops.append(('i', None, hyp[j - 1]))
            j -= 1
    return d[n][m], ops[::-1]


def lev(a, b):
    return align(a, b)[0]


def load_hyp(path):
    chunks, segs = [], []
    for line in open(path, encoding='utf-8'):
        line = line.strip()
        if not line:
            continue
        c = json.loads(line)
        chunks.append(c)
        for s in c['segs']:
            segs.append({'t0': s[0] / 1000, 't1': s[1] / 1000, 'text': s[2], 'lang': c['lang']})
    return chunks, segs


def score(run, ref):
    items = ref['items']
    chunks, segs = load_hyp(run['_jsonl'])
    # Spread each segment's words over its time span and give each word to the nearest reference sentence.
    bucket = [[] for _ in items]
    ghost = 0  # words placed more than 1.5 s away from any reference sentence (hallucinated in silence)
    starts = [[] for _ in items]
    k = 0
    for s in segs:
        words = norm(s['text'])
        mid_seg = (s['t0'] + s['t1']) / 2
        for wi, w in enumerate(words):
            t = s['t0'] + (wi + 0.5) / max(1, len(words)) * (s['t1'] - s['t0'])
            n = nearest(items, t)
            if not (items[n]['t0'] - 1.5 <= t <= items[n]['t1'] + 1.5):
                ghost += 1
                continue
            bucket[n].append(w)
        if words:
            starts[nearest(items, max(s['t0'], min(mid_seg, s['t0'] + 1.0)))].append((s['t0'], words[0]))
    err = tot = cerr = ctot = err_nd = 0
    diac = 0
    names = names_hit = nums = nums_hit = 0
    drifts = []
    per = []
    for it, hyp in zip(items, bucket):
        r = norm(it['raw'])
        e, ops = align(r, hyp)
        err += e
        tot += len(r)
        err_nd += lev([fold(w) for w in r], [fold(w) for w in hyp])
        rc, hc = ' '.join(r), ' '.join(hyp)
        cerr += lev(list(rc), list(hc))
        ctot += len(rc)
        diac += sum(1 for op, a, b in ops if op == 's' and fold(a) == fold(b))
        hset = set(hyp)
        hjoined = ' ' + ' '.join(hyp) + ' '
        raw_words = it['raw'].split()
        for wi, w in enumerate(raw_words):
            prev = raw_words[wi - 1] if wi else ''
            if wi and w[:1].isupper() and not prev.endswith(('.', '!', '?', ':')):
                for p in norm(w):
                    if not p.isdigit():
                        names += 1
                        names_hit += p in hset
        for num in re.findall(r'\d+(?:[.,]\d+)*', it['raw']):
            nums += 1
            flat = num.replace(',', '').replace('.', '')
            nums_hit += f' {num} ' in hjoined or flat in hjoined.replace(',', '').replace('.', '')
        if r:
            cand = [t0 for t0, w0 in starts[items.index(it)] if fold(w0) == fold(r[0])]
            if cand:
                drifts.append(abs(min(cand, key=lambda t: abs(t - it['speech_t0'])) - it['speech_t0']))
        per.append((e / max(1, len(r)), it['raw'], ' '.join(hyp)))
    lang_ok = None
    if ref['lang'] == 'mix':
        good = n = 0
        for c in chunks:
            inside = [it['lang'] for it in items if it['t0'] < c['end'] / 1000 and it['t1'] > c['start'] / 1000]
            if inside:
                n += 1
                maj = max(set(inside), key=inside.count)
                good += maj == c['lang']
        lang_ok = (good, n)
    else:
        lang_ok = (sum(c['lang'] == ref['lang'] for c in chunks), len(chunks))
    drifts.sort()
    dur = run['durationMs'] / 1000
    return {
        'id': run['id'], 'model': run.get('model', 'tinyasr'), 'audio': run['audio'], 'lang': run['lang'], 'vad': run.get('vad', True),
        'beam': run.get('beam', 0), 'result': run['result'], 'audio_min': dur / 60,
        'rtf': (run.get('asrMs') or 0) / 1000 / dur, 'wall_rtf': run['wallMs'] / 1000 / dur,
        'load_s': (run.get('loadMs') or 0) / 1000, 'peak_mb': run['peakFootprint'] / 2**20,
        'avail_mb': run['availableBefore'] / 2**20,
        'wer': err / tot, 'wer_nd': err_nd / tot, 'cer': cerr / ctot, 'diac': diac / tot,
        'names': (names_hit, names), 'nums': (nums_hit, nums),
        'drift_med': statistics.median(drifts) if drifts else None,
        'drift_p90': drifts[int(len(drifts) * 0.9)] if drifts else None, 'drift_max': drifts[-1] if drifts else None,
        'drift_n': (len(drifts), len(items)), 'lang_ok': lang_ok, 'ghost': ghost, 'worst': sorted(per, reverse=True)[:3],
    }


def nearest(items, t):
    lo, hi = 0, len(items) - 1
    while lo < hi:
        mid = (lo + hi) // 2
        if items[mid]['t1'] + 0.4 < t:
            lo = mid + 1
        else:
            hi = mid
    best = lo
    for c in (lo - 1, lo, lo + 1):
        if 0 <= c < len(items):
            dist = 0 if items[c]['t0'] <= t <= items[c]['t1'] else min(abs(t - items[c]['t0']), abs(t - items[c]['t1']))
            bd = 0 if items[best]['t0'] <= t <= items[best]['t1'] else min(abs(t - items[best]['t0']),
                                                                           abs(t - items[best]['t1']))
            if dist < bd:
                best = c
    return best


def pct(a):
    return f'{a[0] / a[1] * 100:.0f}% ({a[0]}/{a[1]})' if a[1] else '–'


def main():
    bench, refdir = sys.argv[1], sys.argv[2]
    md = sys.argv[sys.argv.index('--md') + 1] if '--md' in sys.argv else None
    rows = []
    for f in sorted(os.listdir(bench)):
        if not f.endswith('.json'):
            continue
        run = json.load(open(os.path.join(bench, f)))
        run['_jsonl'] = os.path.join(bench, f[:-5] + '.jsonl')
        if run['result'] != 'done' or not os.path.exists(run['_jsonl']):
            print(run['id'], run['result'], run.get('message'))
            continue
        ref = json.load(open(os.path.join(refdir, run['audio'].rsplit('.', 1)[0] + '.json')))
        rows.append(score(run, ref))
    head = ('| run | model | audio | mode | RTF (wall) | load s | peak MB | WER | WER no-diacritics | CER | wrong diacritics '
            '| names | numbers | drift med/p90/max s | lang chunks | words in silence |')
    lines = [head, '|' + '---|' * head.count('|')[:-1] if False else '|' + '---|' * (head.count('|') - 1)]
    for r in rows:
        d = (f"{r['drift_med']:.2f}/{r['drift_p90']:.2f}/{r['drift_max']:.2f} (n={r['drift_n'][0]})"
             if r['drift_med'] is not None else '–')
        lines.append(
            f"| {r['id']} | {r['model'].replace('ggml-', '').replace('.bin', '')} | {r['audio']} ({r['audio_min']:.0f} min) "
            f"| {r['lang']}{'' if r['vad'] else ' no-VAD'}{' beam' + str(r['beam']) if r['beam'] else ''} "
            f"| {r['rtf']:.2f} ({r['wall_rtf']:.2f}) | {r['load_s']:.1f} | {r['peak_mb']:.0f} | {r['wer'] * 100:.1f}% "
            f"| {r['wer_nd'] * 100:.1f}% | {r['cer'] * 100:.1f}% | {r['diac'] * 100:.1f}% | {pct(r['names'])} "
            f"| {pct(r['nums'])} | {d} | {pct(r['lang_ok'])} | {r['ghost']} |")
    out = '\n'.join(lines)
    print(out)
    for r in rows:
        print(f"\n{r['id']} worst sentences:")
        for w, ref_s, hyp_s in r['worst']:
            print(f'  {w * 100:.0f}%  REF {ref_s[:110]}\n        HYP {hyp_s[:110]}')
    if md:
        open(md, 'w').write(out + '\n')


main()
