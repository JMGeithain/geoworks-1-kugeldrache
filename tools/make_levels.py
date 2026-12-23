#!/usr/bin/env python3
"""tools/levels.txt -> app/levels.inc. Der Bot in tools/model.c sucht fuer jedes
Level die Steinhaerte, bei der er die gewuenschte Zahl von Schuessen braucht."""
import ctypes, math, os, subprocess, sys
import lv
from concurrent.futures import ThreadPoolExecutor
ROOT=os.path.dirname(lv.HERE); OUT=os.path.join(ROOT,'out'); os.makedirs(OUT,exist_ok=True)
NA=313
A=[(round(-128*math.cos(math.radians(12+i/2))),round(-128*math.sin(math.radians(12+i/2)))) for i in range(NA)]
def lib():
    c=os.path.join(OUT,'atab.c'); open(c,'w').write('const short atab[%d][2]={%s};\n'%(NA,','.join('{%d,%d}'%a for a in A)))
    so=os.path.join(OUT,'model.so'); subprocess.check_call(['gcc','-O3','-shared','-fPIC','-Wl,-Bsymbolic','-o',so,os.path.join(lv.HERE,'model.c'),c]); return ctypes.CDLL(so)
def hps(cells,scale):
    W=[lv.WEIGHT[c] for c in lv.COL]
    return [0 if t==0 or t>6 else max(1,min(250,(10 if t==6 else W[c])*scale//16)) for r in cells for t,c in r]
def nballs(i): return 20+min(i,30)//2
def new(L,i,scale):
    cells=lv.cells(L[i][2]); t=bytes(t for r in cells for t,c in r); h=bytes(hps(cells,scale))
    g=ctypes.create_string_buffer(M.gsize()); M.setup(g,len(cells),t,h,nballs(i)); return g
M=lib()
def tune(L,i):
    want=2+(i>1)+(i>5)+(i>14)+(i>27); best=None
    lo,hi=2,44
    while lo<=hi:                                       # groesste Haerte mit <= want Schuessen
        m=(lo+hi)//2; n=M.bot(new(L,i,m),4,12,None)
        if 0<n<=want: best=(m,n); lo=m+1
        else: hi=m-1
    m=best[0]*(7 if i<5 else 9)//10+1
    while 1:                                            # ... und die auch ein grober Spieler schafft
        m=max(2,m-1-m//20); an=(ctypes.c_int*12)(); n=M.bot(new(L,i,m),4,12,an); coarse=M.bot(new(L,i,m),23,14,None)
        if n>0 and coarse>0 or m==2: break
    return m,n,coarse,list(an)[:n]
def main():
    L=lv.read()
    with ThreadPoolExecutor(2) as ex: T=list(ex.map(lambda i:tune(L,i),range(len(L))))
    o=['; erzeugt von tools/make_levels.py aus tools/levels.txt','levtab:']
    o+=[' dw lev%d'%i for i in range(len(L))]
    geos=lambda s:','.join("%d"%b for b in s.encode('mac_roman'))
    sol=[]
    for i,(de,en,rows) in enumerate(L):
        m,n,c,an=T[i]; cells=lv.cells(rows); leg=[]
        for r in cells:
            for x in r:
                if x not in leg and x!=(0,0): leg.append(x)
        assert len(leg)<=30; H=[]
        for t,col in leg: H.append(hps([[(t,col)]],m)[0])
        idx=[0 if x==(0,0) else leg.index(x)+1 for r in cells for x in r]
        o.append('lev%d: ; %s'%(i,de)); o.append(' db %d,%d,%d,%d,%d ; Zeilen, Kugeln, 3 Sterne, 2 Sterne, Legende'%(len(rows),nballs(i),n+1,n+3,len(leg)))
        o.append(' db '+', '.join('%d,%d,%d'%(t,col,h) for (t,col),h in zip(leg,H)))
        for y in range(len(rows)): o.append(' db '+','.join(map(str,idx[y*12:y*12+12])))
        o+=['%ifdef LANG_EN',' db '+geos(en)+',0','%else',' db '+geos(de)+',0','%endif']
        sol.append((m,n,an)); print('%2d %-20s Haerte %3d  max %3d  Bot %d  grob %d'%(i+1,de,m,max(H),n,c))
    o.append('atab:'); o+=[' dw '+','.join('%d,%d'%a for a in A[k:k+8]) for k in range(0,NA,8)]
    open(os.path.join(ROOT,'app','levdef.inc'),'w').write('; erzeugt von tools/make_levels.py\n%%define NLEV %d\n'%len(L))
    open(os.path.join(ROOT,'app','levels.inc'),'w').write('\n'.join(o)+'\n')
    open(os.path.join(lv.HERE,'solutions.txt'),'w').write('\n'.join('%d %d %s'%(m,n,' '.join(map(str,a))) for m,n,a in sol)+'\n')
if __name__=='__main__': main()
