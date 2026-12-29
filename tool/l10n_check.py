"""Validate assets/l10n/<code>.json against en.json: keys, placeholders, plural forms, language names.
Usage: python3 tool/l10n_check.py [code ...]   (no args: every file)"""
import json, os, re, sys
D = 'assets/l10n'
en = json.load(open(f'{D}/en.json', encoding='utf-8'))['strings']
langs = json.load(open('tool/l10n_langs.json', encoding='utf-8'))
ph = lambda s: sorted(set(re.findall(r'\{\w+\}', s)))
codes = sys.argv[1:] or sorted(f[:-5] for f in os.listdir(D) if f.endswith('.json'))
bad = 0
for c in codes:
    errs = []
    try:
        d = json.load(open(f'{D}/{c}.json', encoding='utf-8'))
    except Exception as e:
        print(c, 'UNREADABLE', e); bad += 1; continue
    s = d.get('strings', {})
    for k, v in en.items():
        if k not in s: errs.append(f'missing {k}'); continue
        t = s[k]
        if isinstance(v, dict):
            if not isinstance(t, dict) or 'other' not in t: errs.append(f'{k}: plural object with "other" required'); continue
            for f, x in t.items():
                if f not in ('zero', 'one', 'two', 'few', 'many', 'other'): errs.append(f'{k}: bad plural form {f}')
                elif not isinstance(x, str) or not x.strip(): errs.append(f'{k}.{f}: empty')
                elif ph(x) not in (['{n}'], []): errs.append(f'{k}.{f}: placeholders {ph(x)}')
            if '{n}' not in t['other']: errs.append(f'{k}.other must contain {{n}}')
        else:
            if not isinstance(t, str) or not t.strip(): errs.append(f'{k}: empty'); continue
            if ph(t) != ph(v): errs.append(f'{k}: placeholders {ph(t)} != {ph(v)}')
    for k in s:
        if k not in en: errs.append(f'extra key {k}')
    if c not in ('en', 'vi'):
        L = d.get('langs', {})
        for k in langs:
            if not str(L.get(k, '')).strip(): errs.append(f'langs missing {k}')
        for k in L:
            if k not in langs: errs.append(f'langs extra {k}')
    if errs:
        bad += 1; print(c, f'{len(errs)} problems:'); [print('  ', e) for e in errs[:30]]
    else:
        print(c, 'OK')
sys.exit(1 if bad else 0)
