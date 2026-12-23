"""Liest tools/levels.txt (gemeinsam fuer make_levels.py und das Rechenmodell)."""
import os
HERE=os.path.dirname(os.path.abspath(__file__))
SWAP=str.maketrans('bdpq','dbqp')
COL='WYGCBR'; WEIGHT={'W':8,'Y':10,'G':12,'C':14,'B':17,'R':20}
# Feldarten: 1 Stein, 2-5 Dreieck b d p q, 6 Bombe, 7 Flaemmchen, 8 Blitz -, 9 Blitz |
KIND={'b':2,'d':3,'p':4,'q':5,'*':6,'+':7,'-':8,'|':9}
def read():
    out=[]
    for l in open(os.path.join(HERE,'levels.txt'),encoding='utf-8'):
        l=l.rstrip('\n')
        if not l or l[0]=='#': continue
        if l[0]=='=':
            de,en=[x.strip() for x in l[1:].split('|')]; out.append((de,en,[])); continue
        if len(l)==6: l+=l[::-1].translate(SWAP)
        assert len(l)==12,(out[-1][0],l); out[-1][2].append(l)
    return out
def cells(rows):
    """-> Liste von Zeilen mit (Art, Farbe 0-5); Dreiecke erben die Farbe des Nachbarn"""
    H=len(rows); res=[]
    for y,r in enumerate(rows):
        o=[]
        for x,ch in enumerate(r):
            if ch=='.': o.append((0,0))
            elif ch in COL: o.append((1,COL.index(ch)))
            elif ch in 'bdpq':
                dx=1 if ch in 'dq' else -1; dy=1 if ch in 'bd' else -1; c=3
                for a,b in ((dx,0),(0,dy),(dx,dy),(2*dx,0),(-dx,0),(0,-dy)):
                    if 0<=x+a<12 and 0<=y+b<H and rows[y+b][x+a] in COL: c=COL.index(rows[y+b][x+a]); break
                o.append((KIND[ch],c))
            else: o.append((KIND[ch],0))
        res.append(o)
    return res
