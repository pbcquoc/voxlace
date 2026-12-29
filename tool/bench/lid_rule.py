import sys,itertools
def base(c): return c if c.startswith('ku') else c.split('-')[0].split('_')[0]
INST={'vi','en','ru','uk'}
def load(f):
    out=[]
    for l in open(f):
        a=l.rstrip('\n').split('\t')
        if len(a)<3: out.append((base(a[0]),0,{}));continue
        pr={}
        for kv in a[2:]:
            k,v=kv.rsplit('=',1); pr[base(k)]=pr.get(base(k),0)+float(v)
        out.append((base(a[0]),float(a[1]),pr))
    return out
sets={n:load(f) for n,f in [('30s',sys.argv[1]),('10s',sys.argv[2]),('vi/en 8s',sys.argv[3]),('vi/en long',sys.argv[4])]}
def decide(pr,A,R,F,T1=0.6):
    if not pr: return None,0
    best=max(pr,key=pr.get)
    if pr[best]>=T1: return best,1
    ins=sorted(((pr.get(x,0),x) for x in INST),reverse=True)
    (p1,a),(p2,_)=ins[0],ins[1]
    if p1>=A and p1>=R*p2 and p1>=F*pr[best]: return a,2
    return None,0
def ev(A,R,F,show=False):
    res={}
    for n,rows in sets.items():
        c=w=none=bad2=0; tot=len(rows)
        for t,sec,pr in rows:
            d,tier=decide(pr,A,R,F)
            if d is None: none+=1
            elif d==t: c+=1
            else:
                w+=1
                if tier==2: bad2+=1
        res[n]=(c,w,bad2,none,tot)
        if show: print(f'  {n:11} right {100*c/tot:5.1f}%  wrong {100*w/tot:4.1f}% (tier2 {bad2})  none {100*none/tot:5.1f}%  n={tot}')
    return res
print('current (tier1 only):'); ev(9,1,1,True)
best=[]
for A,R,F in itertools.product([0.08,0.1,0.15,0.2],[2,3,5,8],[0.5,0.7,0.8,1.0]):
    r=ev(A,R,F)
    wrong=sum(r[n][1] for n in r); wrong2=sum(r[n][2] for n in r)
    gain=r['vi/en 8s'][0]
    best.append((wrong2,-gain,A,R,F))
best.sort()
for w2,g,A,R,F in best[:6]: print(f'A={A} R={R} F={F}: tier2 wrong {w2}, vi/en 8s right {-g}/120')
A,R,F=float(sys.argv[5]),float(sys.argv[6]),float(sys.argv[7])
print(f'chosen A={A} R={R} F={F}:'); ev(A,R,F,True)
u={'ko':0.20,'vi':0.19,'kk':0.09,'pt':0.07,'other':0.05}
print('user clip ->',decide(u,A,R,F))
