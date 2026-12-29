import sys,collections
def base(c): return c if c.startswith('ku') else c.split('-')[0].split('_')[0]
rows=[l.rstrip('\n').split('\t') for l in open(sys.argv[1])]
by=collections.defaultdict(list)
for r in rows: by[r[0]].append(r)
print('lang n open% restr% meanP_ok wrong->')
tot_o=tot_r=n=0
for k,v in sorted(by.items()):
    ok=[r for r in v if base(r[1])==base(k)]; rk=[r for r in v if base(r[3])==base(k)]
    wrong=collections.Counter(r[1] for r in v if base(r[1])!=base(k))
    mp=sum(float(r[2]) for r in ok)/max(1,len(ok))
    print(f'{k:12} {len(v):3} {100*len(ok)/len(v):5.0f} {100*len(rk)/len(v):5.0f} {mp:.2f} {dict(wrong.most_common(3))}')
    if k not in('vi','en'): tot_o+=len(ok); tot_r+=len(rk); n+=len(v)
print(f'non-vi/en: open {100*tot_o/n:.1f}% restricted(vi,en,X) {100*tot_r/n:.1f}% of {n}')
for T in (0.5,0.6,0.7,0.8,0.9):
    fp=sum(1 for k in('vi','en') for r in by[k] if base(r[1]) not in('vi','en') and float(r[2])>=T)
    nv=len(by['vi'])+len(by['en'])
    sug=[r for k,v in by.items() if k not in('vi','en') for r in v if base(r[1]) not in('vi','en') and float(r[2])>=T]
    good=sum(1 for r in sug if base(r[1])==base(r[0]))
    rec=good/n
    print(f'T={T}: vi/en wrongly suggested {fp}/{nv}; other-lang suggest correct {100*rec:.1f}% ; precision {100*good/max(1,len(sug)):.1f}%')
