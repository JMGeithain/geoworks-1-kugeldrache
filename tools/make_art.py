#!/usr/bin/env python3
"""Zeichnet alle Bilder von Kugeldrache und schreibt app/art.inc, app/artdef.inc.

Sprites: w, h, dann je Zeile: Zahl der Laeufe, Laeufe (oberes Nibble Farbe,
unteres Laenge-1). Farbe 13 = durchsichtig.
Hintergrund: 624 x 364, je Zeile: Laenge von Drittel 1 und 2 in Bytes, dann
Laeufe. Ein Lauf ist ein Byte (Farbe << 4 | Laenge-1) oder, mit Farbe 13, drei
Bytes: 0xd0, Laenge, Farbpaar (oberes Nibble gerade, unteres ungerade x). So
bleiben auch gerasterte Flaechen klein. Gleiche Zeilen werden geteilt.
Copyright 2026 Johannes Möller, Syhra - Apache License 2.0"""
from pathlib import Path
import math, random, sys
import numpy as np
from PIL import Image, ImageDraw
PAL = [(0,0,0),(0,0,170),(0,170,0),(0,170,170),(170,0,0),(170,0,170),(170,85,0),(170,170,170),
       (85,85,85),(85,85,255),(85,255,85),(85,255,255),(255,85,85),(255,85,255),(255,255,85),(255,255,255)]
(BLACK,BLUE,GREEN,CYAN,RED,VIOLET,BROWN,LGREY,DGREY,LBLUE,LGREEN,LCYAN,LRED,T,YELLOW,WHITE) = range(16)
OS = 8
FACE, LITE, DARK = LBLUE, LCYAN, BLUE   # diese Farben der Steine tauscht das Spiel aus


class C:
    def __init__(s, w, h, bg=T):
        s.w, s.h = w, h
        s.im = Image.new('L', (w*OS, h*OS), bg); s.d = ImageDraw.Draw(s.im)
    def b(s, b): x0,y0,x1,y1 = [v*OS for v in b]; return [x0,y0,x1-1,y1-1]
    def p(s, pts): return [v*OS for v in pts]
    def rect(s, x0,y0,x1,y1,c): s.d.rectangle(s.b((x0,y0,x1,y1)), fill=c)
    def ell(s, x,y,rx,ry,c,o=None,w=1.1):
        if o is not None: s.d.ellipse(s.b((x-rx-w,y-ry-w,x+rx+w,y+ry+w)), fill=o)
        s.d.ellipse(s.b((x-rx,y-ry,x+rx,y+ry)), fill=c)
    def rnd(s, x0,y0,x1,y1,r,c,o=None,w=1.1):
        if o is not None: s.d.rounded_rectangle(s.b((x0-w,y0-w,x1+w,y1+w)), (r+w)*OS, fill=o)
        s.d.rounded_rectangle(s.b((x0,y0,x1,y1)), r*OS, fill=c)
    def poly(s, pts, c, o=None, w=1.1):
        if o is not None:
            q = pts + pts[:2]
            for i in range(0, len(pts), 2): s.line(q[i:i+4], 2*w, o)
        s.d.polygon(s.p(pts), fill=c)
    def line(s, pts, w, c):
        s.d.line(s.p(pts), fill=c, width=max(1, round(w*OS)))
        for i in range(0, len(pts), 2): s.ell(pts[i], pts[i+1], w/2, w/2, c)
    def limb(s, pts, w, c, ow=1.1): s.line(pts, w+2*ow, BLACK); s.line(pts, w, c)
    def done(s, bias=1.35):
        a = np.asarray(s.im).reshape(s.h,OS,s.w,OS).transpose(0,2,1,3).reshape(s.h,s.w,OS*OS)
        n = np.stack([(a==c).sum(2) for c in range(16)],2).astype(float); n[:,:,BLACK] *= bias
        return n.argmax(2)


# ------------------------------------------------------------------ Drache Funki
def dragon(look=0, up=True, mouth=0, eyes='open', wing=0, step=0, hop=0, sad=False):
    """look -1..1 = Blickrichtung, up = Schnauze nach oben, mouth 0..2"""
    c = C(64,56); x = 32; y = 0-hop
    # Schwanz mit Pfeilspitze
    t = 3 if step else 0
    c.line([x-8,50+y,x-19,51+y,x-25,45+y-t],7,BLACK); c.line([x-8,50+y,x-19,51+y,x-25,45+y-t],4.8,LGREEN)
    c.poly([x-25,36+y-t,x-31,46+y-t,x-20,45+y-t],LRED,BLACK)
    # Fluegel
    for k in (-1,1):
        w = wing*k
        tipx, tipy = x+k*27, (24,12,30)[wing]+y
        c.poly([x+k*9,34+y, x+k*17,(24,16,32)[wing]+y, tipx,tipy, x+k*26,(35,25,41)[wing]+y, x+k*21,(35,28,41)[wing]+y, x+k*18,(42,35,46)[wing]+y, x+k*10,44+y],CYAN,BLACK)
        c.line([x+k*11,35+y,tipx-k*2,tipy+2],1.4,LCYAN)
    # Fuesse
    for k in (-1,1):
        d = step*k*2.4
        c.ell(x+k*8+d*.4,52+y-max(0,d)+hop,6,3.2,LGREEN,BLACK)
        for q in (-3,0,3): c.ell(x+k*8+d*.4+q,53.6+y-max(0,d)+hop,1,1,WHITE)
    # Rumpf und Bauch
    c.ell(x,43+y,12.5,10.5,LGREEN,BLACK); c.ell(x+3,46+y,9.5,7,GREEN); c.ell(x,44+y,9,8.6,LGREEN)
    c.ell(x,45+y,7.4,7.4,YELLOW)
    for q in (41,45,49): c.line([x-5,q+y,x+5,q+y],1,BROWN)
    # Aermchen
    for k in (-1,1):
        ay = (43,32,46)[wing]+y
        c.limb([x+k*10,39+y,x+k*15,ay],3.4,LGREEN,1)
    # Kopf
    hx = x+look*4; hy = 22+y+(2 if sad else 0)
    for k in (-1,1):                                    # Hoerner, Ohren
        c.poly([hx+k*6,hy-8,hx+k*13,hy-18,hx+k*12,hy-6],YELLOW,BLACK)
        c.poly([hx+k*11,hy-3,hx+k*(20 if not sad else 19),hy-(8 if not sad else -6),hx+k*12,hy+4],LGREEN,BLACK)
        c.poly([hx+k*12.5,hy-1.5,hx+k*17,hy-(5 if not sad else -4),hx+k*12.5,hy+2],LRED)
    c.ell(hx,hy,13.5,12,LGREEN,BLACK); c.ell(hx+2,hy+3,10.5,8.5,GREEN); c.ell(hx-1,hy,12,10.4,LGREEN)
    if up:
        # Augen unten, Schnauze zeigt nach oben (zum Ziel)
        sx, sy = hx+look*9, hy-8+abs(look)*3
        c.ell(sx,sy,8,6.4,LGREEN,BLACK); c.ell(sx-1,sy+1,6.6,4.8,LGREEN)
        if mouth:
            r = (0,3.6,5.4)[mouth]; c.ell(sx+look*3,sy-3,r+1,r*.8,RED,BLACK); c.ell(sx+look*3,sy-2.4,r*.55,r*.45,YELLOW)
        else:
            for k in (-1,1): c.ell(sx+look*3+k*2.6,sy-2.4,1.1,1.1,BLACK)
        ex, ey, dy = hx-look*1.5, hy+3.4, -1.4
    else:
        c.ell(hx+look*4,hy+6,9,5.6,LGREEN,BLACK); c.ell(hx+look*4,hy+5.2,8.6,5,LGREEN)
        for k in (-1,1): c.ell(hx+look*4+k*3,hy+3.4,1,1,BLACK)
        if mouth: c.poly([hx+look*4-5,hy+6.4,hx+look*4+5,hy+6.4,hx+look*4+2.6,hy+10.4,hx+look*4-2.6,hy+10.4],RED,BLACK,.8); c.rect(hx+look*4-3.4,hy+6.4,hx+look*4-1.6,hy+8.2,WHITE)
        elif sad: c.d.arc(c.b((hx-4,hy+6.5,hx+4,hy+12)),200,340,fill=BLACK,width=OS)
        else: c.d.arc(c.b((hx+look*4-5,hy+2,hx+look*4+5,hy+9)),25,155,fill=BLACK,width=OS)
        ex, ey, dy = hx+look*2, hy-3.6, 0
    for k in (-1,1):
        a = ex+k*5.6
        if eyes == 'open':
            c.ell(a,ey,3.8,4.2,WHITE,BLACK,.9); c.ell(a+look*1.5,ey+dy,2.1,2.5,BLACK); c.ell(a+look*1.5-.8,ey+dy-1,.8,.8,WHITE)
        elif eyes == 'shut': c.line([a-2.6,ey+.4,a,ey+1.6,a+2.6,ey+.4],1.4,BLACK)
        elif eyes == 'joy': c.line([a-2.8,ey+1.4,a,ey-1.8,a+2.8,ey+1.4],1.5,BLACK)
    if sad: c.ell(ex-9.4,ey+5,1.6,2.4,LCYAN,BLUE,.6)
    c.ell(hx-10,hy+5,1.8,1.2,LRED); c.ell(hx+9.4,hy+5,1.8,1.2,LRED)      # Baeckchen
    if not up or not mouth:
        c.poly([hx-2.6,hy-11.4 if not up else hy-13.5,hx,hy-17.5,hx+2.6,hy-11.4 if not up else hy-13.5],LRED,BLACK,.9) if not up else None
    return c.done()

# ------------------------------------------------------------------ Bewohner
def cat(f):
    """sitzt im Turmfenster: 0 schaut, 1 blinzelt, 2 winkt"""
    c = C(36,40); x = 17
    c.line([x+11,38,x+16,30,x+13,24],4.6,BLACK); c.line([x+11,38,x+16,30,x+13,24],2.6,DGREY)
    c.ell(x,36,11,11,DGREY,BLACK); c.ell(x,38,6,8,WHITE)
    for k in (-1,1): c.poly([x+k*3,9,x+k*10,2,x+k*10.5,13],DGREY,BLACK); c.poly([x+k*6,8,x+k*9,5,x+k*9,11],LRED)
    c.ell(x,16,11,9.4,DGREY,BLACK); c.ell(x,20,5.4,4,WHITE)
    for k in (-1,1):
        if f == 1: c.line([x+k*5-2,15,x+k*5+2,15],1.3,BLACK)
        else: c.ell(x+k*5,14.6,2.6,3,LGREEN,BLACK,.8); c.ell(x+k*5,14.8,.9,2.4,BLACK)
    c.poly([x-1.5,18,x+1.5,18,x,20],LRED,BLACK,.5)
    for k in (-1,1): c.line([x+k*7,20,x+k*14,18.6],.7,WHITE); c.line([x+k*7,21.4,x+k*14,22.4],.7,WHITE)
    if f == 2: c.limb([x-8,33,x-13,22],4,DGREY,1); c.ell(x-13,21,2.2,2.2,WHITE)
    else: c.ell(x-5,39,3.6,2.4,WHITE,BLACK,.8)
    return c.done()
def ghost(f):
    c = C(34,38); x = 17; y = (2,0,1)[f]
    w = (-1.4,1.4,0)[f]
    pts = [x-12,16+y]; 
    c.ell(x,15+y,12,12.6,WHITE,DGREY); c.poly([x-12,15+y,x+12,15+y,x+12.5+w,34+y,x+8,30+y,x+4+w,35+y,x,30+y,x-4+w,35+y,x-8,30+y,x-12.5+w,34+y],WHITE,DGREY)
    c.ell(x,15+y,11.6,12.2,WHITE); c.rect(x+7,14+y,x+11,28+y,LCYAN)
    for k in (-1,1): c.ell(x+k*4.4,13+y,2,3,BLACK); c.ell(x+k*4.4-.6,12+y,.7,.9,WHITE); c.ell(x+k*8,18+y,1.8,1.1,LRED)
    c.ell(x,20+y,2.4 if f==1 else 1.6,2.8 if f==1 else 1.2,BLACK)
    for k in (-1,1): c.ell(x+k*12,(21,17,20)[f]+y,2.6,2.2,WHITE,DGREY)
    return c.done()
def torch(f):
    c = C(26,46); x = 13
    c.poly([x-3.5,25,x+3.5,25,x+1.6,44,x-1.6,44],BROWN,BLACK); c.rnd(x-6,22,x+6,27,1.4,DGREY,BLACK); c.line([x-5,23.4,x+5,23.4],1,LGREY)
    a = (-2,1.5,0)[f]; h = (3,1,4)[f]
    c.poly([x-6.5,22,x-8,14,x-3,9,x+a,h,x+4,9,x+8,14,x+6.5,22],LRED); c.ell(x,17,7,6,LRED)
    c.poly([x-4,22,x-5,16,x-1,12,x+a*.7,h+6,x+3,12,x+5,16,x+4,22],YELLOW); c.ell(x,18.4,4.8,4.4,YELLOW); c.ell(x,19.6,2.4,2.8,WHITE)
    c.ell(x+(7,-7,6)[f],(6,4,8)[f],1.1,1.1,YELLOW)
    return c.done()
def bat(f):
    c = C(30,18); x,y = 15,9; t = (3,14)[f]
    for k in (-1,1): c.poly([x+k*2,y-2,x+k*8,t,x+k*14,t+2,x+k*11,(t+y)/2+3,x+k*7,(t+y)/2+3,x+k*3,y+4],VIOLET,BLACK,.8)
    c.ell(x,y,3.8,4.4,VIOLET,BLACK,.8)
    for k in (-1,1): c.poly([x+k*.8,y-3,x+k*3,y-7,x+k*3.4,y-2],VIOLET,BLACK,.7); c.ell(x+k*1.6,y-1,1,1,YELLOW)
    return c.done()

# ------------------------------------------------------------------ Steine
def brick():
    c = C(32,24); c.rnd(1,1,31,23,3,DARK,BLACK,1); c.rnd(1,1,29.4,21.2,2.6,LITE); c.rnd(2.6,2.6,29.4,21.2,2,FACE)
    a = c.done(); a[5,5:8] = LITE; a[4,5:7] = LITE; a[18,24:28] = DARK; a[17,26:28] = DARK; return a
def tri(up):
    """massiv unten links (up=False) oder oben links; Spiegelbild macht das Spiel"""
    a = brick(); H = np.arange(24)[:,None]; X = np.arange(32)[None,:]
    y = H if not up else 23-H
    e = X - y*32/24                                     # Hypotenuse von oben links nach unten rechts
    a = np.where(e > 1.4, T, a); a = np.where((e <= 1.4) & (e > -1.4), BLACK, a)
    a = np.where((e <= -1.4) & (e > -4) & (a == FACE), LITE, a); return a
def crack(n):
    a = np.full((24,32),T)
    def p(pts):
        for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
            m = max(abs(x1-x0),abs(y1-y0))
            for i in range(m+1): a[y0+(y1-y0)*i//m, x0+(x1-x0)*i//m] = DARK
    p([(4,2),(6,6),(4,10),(6,13)]); p([(6,6),(9,7)]); p([(28,21),(26,17),(28,14)])
    if n: p([(24,2),(26,6),(24,9),(27,12)]); p([(3,21),(6,18),(5,15),(8,13)]); p([(12,22),(13,20),(17,21)]); p([(14,1),(15,4),(19,3)])
    return a
def bomb(f):
    c = C(32,24); c.ell(15,14,11.5,9,BLACK,DGREY,1); c.line([22,7,25,4,27,5],1.8,BROWN)
    c.ell(9.6,9.4,2.2,1.5,LGREY); c.ell((28,27)[f],(5,4)[f],(2.2,3)[f],(2.2,2.8)[f],(YELLOW,LRED)[f]); c.ell(27.6,4.8,1.2,1.2,WHITE)
    return c.done()
def flam(f):
    """Flaemmchen: gibt eine Kugel mehr"""
    c = C(32,24); x = 16; a = (-1.6,1.6)[f]
    c.poly([x-8,16,x-7,10,x-3,8,x+a,1,x+3,7,x+7,10,x+8,16],LRED,BLACK,.9); c.ell(x,16,8,6.6,LRED,BLACK,.9); c.ell(x,15.4,7.4,6,LRED)
    c.poly([x-4.6,15,x-2,10,x+a*.6,6,x+2,10,x+4.6,15],YELLOW); c.ell(x,17,5.6,4.6,YELLOW)
    for k in (-1,1): c.ell(x+k*2.6,15.4,1.2,1.8,BLACK)
    c.line([x-1.4,19,x+1.4,19],1,BLACK); return c.done()
def zig(v,f):
    c = C(32,24); x,y = 16,12
    c.poly([x-10,y,x-5,y-8,x+5,y-8,x+10,y,x+5,y+8,x-5,y+8],(VIOLET,BLUE)[f],BLACK); c.line([x-8,y,x-4,y-6.4,x+4,y-6.4],1.2,LCYAN)
    if v: c.poly([x+1,y-6,x-4,y+1,x-.6,y+1,x-2,y+6.4,x+4,y-1,x+.6,y-1],(YELLOW,WHITE)[f])
    else: c.poly([x-8,y+1,x-1,y-4,x-.4,y-.8,x+8,y-1,x+1,y+4.4,x+.4,y+1],(YELLOW,WHITE)[f])
    for k in (-1,1):
        if v: c.poly([x-2.6,y+k*9,x+2.6,y+k*9,x,y+k*11.6],YELLOW)
        else: c.poly([x+k*11.4,y-3,x+k*11.4,y+3,x+k*15,y],YELLOW)
    return c.done()
def zap(v):
    a = np.full((24,32),T); pts = [(0,12),(5,8),(10,15),(16,9),(21,16),(27,8),(31,12)]
    if v: pts = [(16,0),(20,4),(12,8),(20,12),(12,16),(20,20),(16,23)]
    for w,col in ((3,LCYAN),(1,WHITE)):
        for (x0,y0),(x1,y1) in zip(pts,pts[1:]):
            m = max(abs(x1-x0),abs(y1-y0))
            for i in range(m+1):
                x = x0+(x1-x0)*i//m; y = y0+(y1-y0)*i//m
                for q in range(-w//2+1,w//2+1):
                    b,d = (y,x+q) if v else (y+q,x)
                    if 0<=b<24 and 0<=d<32: a[b,d] = col
    return a
def shatter(n):
    c = C(56,48); rnd = random.Random(7); d = (5,10,15,19)[n]; s = (4.4,3.6,2.6,1.6)[n]
    for i in range(12):
        a = i*math.tau/12+rnd.random()*.4; q = d*(.7+.5*rnd.random()); x = 28+math.cos(a)*q*1.25; y = 22+math.sin(a)*q+n*n*.9
        r = s*(.8+.5*rnd.random()); b = rnd.random()*3
        p = []
        for j in range(4): p += [x+math.cos(b+j*1.57)*r,y+math.sin(b+j*1.57)*r]
        c.poly(p,(FACE,LITE,DARK)[i%3],BLACK,.7 if n<3 else .4)
    if n < 2: c.ell(28,22,(7,4)[n],(6,3)[n],WHITE)
    return c.done()
def boom(n):
    c = C(96,80); x,y = 48,40; k = (18,30,37,38)[n]; pts = []
    if n < 3:
        for i in range(20):
            a = i*math.tau/20; d = k if i%2==0 else k*.68; pts += [x+math.cos(a)*d*1.2,y+math.sin(a)*d]
        c.poly(pts,(YELLOW,LRED,BROWN)[n],BLACK); c.ell(x,y,k*.74,k*.6,(WHITE,YELLOW,LRED)[n]); 
        if n: c.ell(x,y,k*.42,k*.34,(WHITE,WHITE,YELLOW)[n])
    if n > 1:
        for i in range(9):
            a = i*math.tau/9+.3; d = (30,35)[n-2]; c.ell(x+math.cos(a)*d*1.15,y+math.sin(a)*d*.9,(7,4.4)[n-2],(6,3.8)[n-2],(LGREY,DGREY)[i%2])
    return c.done()
def ball(f):
    c = C(10,10); c.ell(5,5,4.3,4.3,LRED,BLACK if False else None); c.ell(5+(-.4,.4)[f],5+(.4,-.3)[f],3.3,3.3,YELLOW); c.ell(4+f*.6,4,1.6,1.6,WHITE); return c.done()
def dot(n):
    if n: return np.full((2,2),LCYAN)
    return np.array([[T,WHITE,WHITE,T],[WHITE]*4,[WHITE]*4,[T,WHITE,WHITE,T]])
def star(on):
    c = C(18,18); p = []
    for i in range(10):
        a = -math.pi/2+i*math.pi/5; r = 7.6 if i%2==0 else 3.5; p += [9+math.cos(a)*r,9.6+math.sin(a)*r]
    c.poly(p,YELLOW if on else DGREY,BLACK if on else LGREY,.9)
    if on: c.line([7,7.6,9,4.6],1.2,WHITE)
    return c.done()
def ministar(on):
    f = ['...##...','...##...','########','.######.','..####..','.##..##.']
    return np.array([[(YELLOW if on else DGREY) if ch=='#' else T for ch in r] for r in f])
def lock():
    c = C(16,18); c.d.arc(c.b((4,2,12,13)),180,360,fill=BLACK,width=int(2.4*OS)); c.rect(4,7,6.2,10,BLACK); c.rect(9.8,7,12,10,BLACK)
    c.rnd(2.4,8.6,13.6,16.6,1.4,DGREY,BLACK,.9); c.ell(8,12,1.4,1.4,BLACK); return c.done()
def twinkle(n):
    a = np.full((10,10),T); r = (1,3,5)[n]
    a[4:6,5-r:5+r] = WHITE; a[5-r:5+r,4:6] = WHITE
    if n == 2: a[4:6,1:3]=a[4:6,7:9]=LCYAN; a[1:3,4:6]=a[7:9,4:6]=LCYAN
    return a
DIG = ['.###.|##.##|##.##|##.##|##.##|##.##|##.##|##.##|.###.','..##.|.###.|####.|..##.|..##.|..##.|..##.|..##.|..##.',
 '.###.|##.##|...##|...##|..##.|.##..|##...|##...|#####','.###.|##.##|...##|...##|..##.|...##|...##|##.##|.###.',
 '...##|..###|.####|##.##|##.##|#####|...##|...##|...##','#####|##...|##...|####.|...##|...##|...##|##.##|.###.',
 '.###.|##.##|##...|####.|##.##|##.##|##.##|##.##|.###.','#####|...##|...##|..##.|..##.|..##.|.##..|.##..|.##..',
 '.###.|##.##|##.##|##.##|.###.|##.##|##.##|##.##|.###.','.###.|##.##|##.##|##.##|##.##|.####|...##|##.##|.###.']
def digit(n):
    a = np.array([[WHITE if ch=='#' else T for ch in r+'.'] for r in DIG[n].split('|')]); return a
def plus1():
    a = np.full((13,22),T); m = np.zeros((13,22),bool); m[5:7,2:8] = 1; m[3:9,4:6] = 1
    for j,r in enumerate(DIG[1].split('|')):
        for i,ch in enumerate(r): m[2+j,11+i] |= ch=='#'
    for y,x in zip(*np.nonzero(m)): a[max(0,y-1):y+2,max(0,x-1):x+2] = BLACK
    a[m] = LGREEN; return a

def logo():
    """eigene Schrift aus dicken Strichen, wie glimmende Kohle"""
    W = {'K':([(0,1,0,30),(15,1,1,17),(4,14,16,30)],22),'u':([(0,12,0,25,4,30,10,29,13,24),(13,12,13,30)],20.5),
      'g':([(13,13,8,11,2,14,0,20,2,27,8,29,13,26),(13,12,13,33,9,39,3,38)],20.5),'e':([(0,21,14,20,12,13,7,11,2,14,0,21,2,27,8,30,13,27)],20.5),
      'l':([(0,1,0,30)],8),'d':([(13,1,13,30),(13,14,8,11,2,14,0,21,2,27,8,30,13,26)],20.5),'r':([(0,12,0,30),(0,18,4,13,10,12)],16.5),
      'a':([(13,14,8,11,2,14,0,21,2,27,8,30,13,26),(13,12,13,30)],20.5),'c':([(13,14,8,11,2,14,0,21,2,27,8,30,13,27)],20),'h':([(0,1,0,30),(0,17,5,12,11,13,13,18,13,30)],20)}
    word = 'Kugeldrache'; k = 1.36; total = sum(W[ch][1] for ch in word)*k; c = C(320,72); x = (320-total)/2+4; paths = []
    for i,ch in enumerate(word):
        dy = 11+3*math.sin(i*.8)
        for st in W[ch][0]: paths.append([v*k+(x if j%2==0 else dy) for j,v in enumerate(st)])
        x += W[ch][1]*k
    for p in paths: c.line([v+(2 if j%2==0 else 3) for j,v in enumerate(p)],11,BLACK)
    for p in paths: c.line(p,10.8,BLACK)
    for p in paths: c.line(p,7.8,LRED)
    a = c.done(); m = np.asarray(a)
    H = np.arange(72)[:,None]; X = np.arange(320)[None,:]; b = np.array([[0,2],[3,1]])[H%2,X%2]/4      # Verlauf gelb -> rot
    f = np.clip((H-20)/30,0,1)
    a = np.where((m==LRED)&(f<=b*.98+.01),YELLOW,m)
    for p in paths:
        x0,y0 = int(p[0]),int(p[1])
        a[max(0,y0-2):y0+1,x0-1:x0+2] = np.where(a[max(0,y0-2):y0+1,x0-1:x0+2]==T,T,WHITE)
    return a[:,:160], a[:,160:]

# --------------------------------------------------------------- Burghof bei Nacht
SW, SH = 624, 364
X0, X1, Y0 = 120, 504, 12                         # Spielfeld
def scene():
    X = np.arange(SW); B = np.array([[0,2],[3,1]]); rnd = random.Random(3)
    sky = np.zeros((SH,SW),int)
    for y in range(SH):
        f = min(1,max(0,(y-10)/110)); lv = round(f*4); row = np.where(B[y%2][X%2] < lv, BLUE, BLACK)
        if y > 216: row = np.where(B[y%2][X%2] < min(2,(y-216)//22), LBLUE, BLUE)
        sky[y] = row
    KEY = T; c = C(SW,SH,KEY)
    for i in range(64):
        x,y = rnd.randrange(X0+4,X1-6), rnd.randrange(18,190); c.rect(x,y,x+1+(i%6==0),y+1+(i%6==0),(LGREY,LBLUE,WHITE)[i%3])
    # Mondsichel
    c.ell(464,52,17,17,LGREY); c.ell(463,52,15.5,15.5,WHITE); c.ell(456,48,14.5,14.5,KEY)
    # ferne Huegel mit einem Schloesschen
    c.poly([120,262,170,240,230,258,300,232,370,256,440,236,504,254,504,320,120,320],BLUE)
    c.line([120,262,170,240,230,258,300,232,370,256,440,236,504,254],1.2,LBLUE)
    for x,w,h in ((276,8,30),(288,24,18),(312,9,38),(324,7,24)):
        c.rect(x,240-h,x+w,242,BLACK); c.poly([x-1.5,240-h,x+w+1.5,240-h,x+w/2,240-h-(12 if w<12 else 5)],BLACK)
    for x,y in ((279,218),(292,228),(300,228),(316,210),(326,222)): c.rect(x,y,x+2,y+3,YELLOW)
    c.poly([120,292,180,268,260,286,340,270,420,288,504,266,504,330,120,330],BLACK)
    for x,h in ((136,26),(150,34),(166,24),(470,30),(486,38),(454,22),(228,18),(396,20)):
        by = 288; 
        for i in range(3): c.poly([x,by-h+i*h*.25,x+h*(.16+.08*i),by-h+(i+1.5)*h*.27,x-h*(.16+.08*i),by-h+(i+1.5)*h*.27],BLACK)
        c.rect(x-1,by-6,x+1,by+2,BLACK)
    # Hof: Pflaster in Perspektive
    c.rect(0,312,SW,SH,DGREY)
    for j,(y,h) in enumerate(((312,8),(320,10),(330,12),(342,14),(356,16))):
        w = 26+j*7; o = (j%2)*w/2
        for i in range(-1,26):
            x = 312+(i-11)*w-o
            col = LGREY if (i*7+j*5)%9 else (LCYAN if j%2 else WHITE)
            c.rnd(x+1,y+1,x+w-1,y+h-.6,2.4,col if col==LGREY else LGREY); c.line([x+4,y+2.4,x+w-6,y+2.4],1,WHITE)
    c.rect(X0,309,X1,312,GREEN)
    for i in range(110):
        x = X0+2+i*3.5+rnd.random()*2; h = 3+rnd.random()*5; c.line([x,313,x+rnd.random()*4-2,313-h],1.4,(GREEN,LGREEN)[i%3==0])
    # Tuerme
    def tower(x0,x1,inner):
        c.rect(x0,0,x1,340,LGREY)
        for j in range(21):
            y = j*16+2; o = (j%2)*17
            for i in range(-1,5):
                a = max(x0,x0+i*34+o-9); b = min(x1,x0+i*34+o+25)
                if b-a < 3: continue
                k = rnd.random()
                c.rect(a,y,b,y+16,DGREY); c.rect(a,y,b-1.4,y+14.6,LGREY); c.line([a+1.4,y+1,b-3,y+1],1,WHITE)
                if k < .16: c.rect(a+4,y+8,a+9,y+9,DGREY); c.rect(a+7,y+10,a+11,y+11,DGREY)
        e = x1 if inner > 0 else x0
        c.rect(e-(8 if inner>0 else 0),0,e+(0 if inner>0 else 8),340,DGREY); c.rect(e-(7 if inner>0 else -1.4),0,e-(1.4 if inner>0 else -7),340,LGREY)
        for j in range(15): c.rect(e-(8 if inner>0 else 0),j*24+8,e+(0 if inner>0 else 8),j*24+9.6,DGREY)
        c.rect(e-(1.4 if inner>0 else 0),0,e+(0 if inner>0 else 1.4),340,BLACK)
        c.rnd(x0-6,330,x1+(5 if inner>0 else 6),346,2,LGREY,BLACK); c.line([x0,332.6,x1+2,332.6],1.6,WHITE); c.line([x0,344,x1+2,344],1.4,DGREY)
    tower(0,X0,1); tower(X1,SW,-1)
    # Fenster (Katze links, Gespenst rechts)
    def window(x,y):
        c.rnd(x-25,y-35,x+25,y+30,22,DGREY,BLACK); c.rect(x-26,y+6,x+26,y+30,BLACK); c.rect(x-25,y+6,x+25,y+29,DGREY)
        c.rnd(x-20,y-30,x+20,y+26,19,BROWN,BLACK); c.rect(x-21,y+6,x+21,y+27,BLACK); c.rect(x-20,y+5,x+20,y+27,BROWN)
        c.rnd(x-17,y-27,x+17,y+10,16,YELLOW); c.rect(x-17,y,x+17,y+26,YELLOW)
        c.rnd(x-29,y+26,x+29,y+34,2,LGREY,BLACK); c.line([x-26,y+28,x+26,y+28],1.3,WHITE)
        for a in range(5):
            t = math.pi*(1+(a+.5)/5); c.line([x+math.cos(t)*20,y-8+math.sin(t)*21,x+math.cos(t)*25,y-8+math.sin(t)*26],1,BLACK)
    window(56,72); window(568,72)
    # Banner
    def banner(x,y,col,dk):
        c.rnd(x-19,y-3,x+19,y,1,BROWN,BLACK); c.ell(x-20,y-1.4,2.4,2.4,YELLOW,BLACK); c.ell(x+20,y-1.4,2.4,2.4,YELLOW,BLACK)
        c.poly([x-15,y+1,x+15,y+1,x+15,y+52,x,y+42,x-15,y+52],col,BLACK); c.poly([x-12,y+4,x-9,y+4,x-9,y+46,x-12,y+48],dk); c.poly([x+9,y+4,x+12,y+4,x+12,y+48,x+9,y+46],dk)
        c.ell(x,y+20,8,8,YELLOW,BLACK); c.poly([x-4,y+24,x-5,y+18,x-1,y+17,x,y+12.6,x+3,y+17,x+5,y+20,x+3,y+25],LRED); c.ell(x,y+23,3,2.4,LRED)
    banner(38,126,LRED,RED); banner(586,126,LBLUE,BLUE)
    # Efeu
    def ivy(pts,n):
        c.line(pts,1.6,BROWN)
        for i in range(n):
            t = i/(n-1)*(len(pts)//2-1); j = min(int(t),len(pts)//2-2); f = t-j
            x = pts[2*j]+(pts[2*j+2]-pts[2*j])*f+rnd.uniform(-7,7); y = pts[2*j+1]+(pts[2*j+3]-pts[2*j+1])*f+rnd.uniform(-5,5)
            c.ell(x,y,3.6,2.9,(GREEN,LGREEN)[i%4==0],BLACK,.8)
    ivy([2,330,10,280,4,240,16,206],26); ivy([98,0,104,30,98,58],14); ivy([620,330,612,290,618,250,606,214],26); ivy([520,0,526,26,518,48],12)
    # Fass links, Schatztruhe rechts
    x,y = 40,300
    c.ell(x,y+52,24,4,BLACK); c.rnd(x-19,y,x+19,y+52,7,BROWN,BLACK)
    for q in (-12,-4,4,12): c.line([x+q,y+3,x+q,y+49],1,BLACK)
    for q in (8,38): c.rect(x-20,y+q,x+20,y+q+5,LGREY); c.rect(x-20,y+q+3.6,x+20,y+q+5,DGREY); c.rect(x-20,y+q,x+20,y+q+.9,BLACK)
    x,y = 574,318
    c.ell(x,y+34,34,4,BLACK); c.rnd(x-28,y-14,x+28,y+12,11,BROWN,BLACK); c.rect(x-29,y+4,x+29,y+34,BLACK); c.rect(x-28,y+8,x+28,y+33,BROWN)
    for i in range(13): c.ell(x-24+i*4,y+4-(i%3)*2-(3 if 3<i<9 else 0),3.4,2.6,YELLOW,BLACK,.7)
    c.ell(x-8,y-1,3,3,LRED,BLACK,.8); c.ell(x+13,y+1,3,3,LCYAN,BLACK,.8)
    for q in (-22,18): c.rect(x+q,y+8,x+q+4,y+33,YELLOW)
    c.rect(x-28,y+8,x+28,y+10,BLACK); c.rnd(x-5,y+8,x+5,y+20,1.6,YELLOW,BLACK); c.ell(x,y+13,1.6,1.6,BLACK); c.rect(x-.7,y+13,x+.7,y+17,BLACK)
    # Balken oben
    c.rect(X0-14,0,X1+14,Y0,BLACK); c.rect(X0-14,0,X1+14,Y0-1.4,BROWN); c.line([X0-14,1.6,X1+14,1.6],1.2,YELLOW)
    for i in range(9): c.line([X0+10+i*44,6,X0+34+i*44,6.6],.9,BLACK)
    for x in (X0-8,X1+8): c.ell(x,6,2.4,2.4,DGREY,BLACK,.8)
    a = c.done(1.0); return np.where(a==KEY, sky, a)

# ------------------------------------------------------------------ Ausgabe
def enc(a):
    h,w = a.shape; assert w%2==0 and w<=160, w; out = [w,h]
    for r in a:
        runs = []; x = 0
        while x < w:
            n = 1
            while x+n < w and r[x+n]==r[x] and n < 16: n += 1
            runs.append(int(r[x])<<4 | n-1); x += n
        while runs and runs[-1]>>4 == T: runs.pop()
        out += [len(runs)]+runs
    return out
def enc_bg(a):
    rows = []; 
    for r in a:
        segs = []
        for s in range(3):
            x = s*208; e = x+208; o = []
            while x < e:
                best = None; ev = x if x%2==0 else x+1; od = x+1 if x%2==0 else x
                c0 = int(r[ev]) if ev < e else int(r[x]); c1 = int(r[od]) if od < e else int(r[x])
                def ln(c0,c1):
                    n = 0
                    while x+n < e and r[x+n] == (c1 if (x+n)%2 else c0): n += 1
                    return n
                solid = ln(int(r[x]),int(r[x])); alt = ln(c0,c1)
                if alt > solid+2: n, p = alt, c0<<4|c1
                else: n, p = solid, int(r[x])*17
                if p>>4 == p&15 and n <= 32:
                    o += [(p&15)<<4|min(n,16)-1]+([(p&15)<<4|n-17] if n > 16 else [])
                else: o += [0xd0,n,p]
                x += n
            assert len(o) < 256; segs.append(o)
        rows.append([len(segs[0]),len(segs[1])]+segs[0]+segs[1]+segs[2])
    return rows


def sprites():
    S = {}
    S['DU0'] = dragon(); S['DU1'] = dragon(mouth=2); S['DUB'] = dragon(eyes='shut')
    S['DR0'] = dragon(look=1); S['DR1'] = dragon(look=1,mouth=2)
    S['DW0'] = dragon(look=.8,up=False,step=1); S['DW1'] = dragon(look=.8,up=False,step=-1,hop=1)
    S['DH0'] = dragon(up=False,mouth=1,eyes='joy',wing=1,hop=3); S['DH1'] = dragon(up=False,mouth=1,eyes='joy',wing=0)
    S['DS'] = dragon(up=False,eyes='open',wing=2,sad=True)
    for f in range(3): S['CAT%d'%f] = cat(f)
    for f in range(3): S['GH%d'%f] = ghost(f)
    for f in range(3): S['TOR%d'%f] = torch(f)
    for f in range(2): S['BAT%d'%f] = bat(f)
    for f in range(3): S['TWK%d'%f] = twinkle(f)
    S['BRICK'] = brick(); S['TRID'] = tri(False); S['TRIU'] = tri(True); S['CR0'] = crack(0); S['CR1'] = crack(1)
    for f in range(2): S['BOMB%d'%f] = bomb(f)
    for f in range(2): S['FLAM%d'%f] = flam(f)
    for f in range(2): S['ZIGH%d'%f] = zig(0,f)
    for f in range(2): S['ZIGV%d'%f] = zig(1,f)
    S['ZAPH'] = zap(0); S['ZAPV'] = zap(1)
    for f in range(4): S['SHAT%d'%f] = shatter(f)
    for f in range(4): S['BOOM%d'%f] = boom(f)
    for f in range(2): S['BALL%d'%f] = ball(f)
    S['DOT0'] = dot(0); S['DOT1'] = dot(1)
    S['STAR0'] = star(0); S['STAR1'] = star(1); S['MST0'] = ministar(0); S['MST1'] = ministar(1); S['LOCK'] = lock()
    S['PLUS1'] = plus1()
    for i in range(10): S['N%d'%i] = digit(i)
    S['LOGO0'],S['LOGO1'] = logo()
    return S

def rgb(a): return Image.fromarray(np.array(PAL,dtype=np.uint8)[a])
def main():
    root = Path(__file__).resolve().parent.parent
    S = sprites(); bg = scene(); out = []; size = 0
    def db(v):
        for i in range(0,len(v),24): out.append(' db '+','.join(map(str,v[i:i+24])))
    for i,n in enumerate(S): out.append('%%define SP_%s %d'%(n,i))
    out.append('%%define SPNUM %d'%len(S)); out.append('sprtab:'); out.extend(' dw s_%s'%n for n in S)
    for n,a in S.items():
        e = enc(a); size += len(e); out.append('s_%s:'%n); db(e)
    # Hintergrund: eigene Ressource (app/bg.bin): je Zeile ein Zeiger, dann die Zeilen
    rows = enc_bg(bg); ids = {}; ptr = b''; data = b''
    for r in rows:
        k = bytes(r)
        if k not in ids: ids[k] = 2*SH+len(data); data += k
        ptr += ids[k].to_bytes(2,'little')
    (root/'app'/'bg.bin').write_bytes(ptr+data)
    for name,part in (('artdef.inc',[l for l in out if l[0]=='%']),('art.inc',[l for l in out if l[0]!='%'])):
        (root/'app'/name).write_text('; erzeugt von tools/make_art.py\n'+'\n'.join(part)+'\n')
    print('Sprites %d Bytes, Landschaft %d Bytes'%(size,len(data)+2*SH))
    sheet = np.full((620,800),LGREY); x=y=m=0
    for n,a in S.items():
        h,w = a.shape
        if x+w > 800: x=0; y+=m+2; m=0
        t = sheet[y:y+h,x:x+w]; t[:] = np.where(a==T,t,a)[:t.shape[0],:t.shape[1]]; x+=w+4; m=max(m,h)
    (root/'out').mkdir(exist_ok=True)
    rgb(sheet).resize((1600,1240),0).save(root/'out/sheet.png'); rgb(bg).save(root/'out/scene.png')
if __name__ == '__main__': main()
