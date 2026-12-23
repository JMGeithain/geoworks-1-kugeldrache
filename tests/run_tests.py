"""python3 tests/run_tests.py spiel.bin spiel.map ausgabeordner
Spielt Kugeldrache in einem 8086-Emulator:
 * jedes Level mit der Loesung des Level-Bots; nach jedem Schritt stehen alle
   Kugeln und Steine genau dort, wo das Rechenmodell tools/model.c sie sieht
 * zufaellige Schuesse, bis die Mauer unten ist
 * das schrittweise gezeichnete Bild = alles neu gezeichnet
 * Karte, Sterne, Spielstand, Pause, Zurueckrufen, Zielen, Fenstergroessen, Ton"""
import ctypes, math, os, random, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [HERE, HERE + '/../tools']
from emu import *
import lv, make_levels as ML
BIN, MAP, OUT = sys.argv[1:4]; os.makedirs(OUT, exist_ok=True)
TITLE, AIM, FLY, MOVE, WIN, LOST, PAUSE = range(7)
L = lv.read(); SOL = [list(map(int, l.split())) for l in open(HERE + '/../tools/solutions.txt')]
W = ctypes.c_short
class Ball(ctypes.Structure): _fields_ = [('x', W), ('y', W), ('vx', W), ('vy', W), ('st', ctypes.c_byte), ('last', W)]
class G(ctypes.Structure):
    _fields_ = [(n, ctypes.c_ubyte * 144) for n in ('type', 'hp', 'used')] + [(n, W) for n in 'rows shift left balls tofire ft firet flying lx newx combo extra turn'.split()] + [('score', ctypes.c_ushort), ('vx0', W), ('vy0', W), ('b', Ball * 60)]
assert ctypes.sizeof(G) == ML.M.gsize()

def new(vw=630, vh=417, files=None, seed=0, watch=False):
    e = Emu(BIN, MAP, vw, vh, watch); e.files = {} if files is None else files
    e.slept = seed; e.bios(); e.draw()
    assert e.b('running') == 1 and e.posted == 1 and e.b('mode') == TITLE; return e
def step(e, n=1):
    c = e.w('clk')
    while (e.w('clk') - c) & 0xffff < n: e.tick()
def same(e, what):
    # ein Bild ohne neuen Schritt: Vollbild muss dem Teilbild gleichen
    a = e.img.copy(); e.draw()
    if a.tobytes() != e.img.tobytes():
        from PIL import ImageChops
        a.save(OUT + '/teil.png'); e.img.save(OUT + '/voll.png'); raise AssertionError((what, ImageChops.difference(a, e.img).getbbox()))
def poke(e, n, b, o=0): e.mu.mem_write(CS * 16 + e.sym[n] + o, bytes(b))
def start(e, i): e.ww('level', i); e.call('start_level', far=False); e.tick(2); assert e.b('mode') == AIM
def model(i):
    g = G.from_buffer(ML.new(L, i, SOL[i][0])); return g
def compare(e, g, what):
    n = g.rows * 12
    assert e.arr('ctype', n) == bytes(g.type[:n]), (what, 'type'); 
    hp = [h for h, t in zip(g.hp, g.type) if 1 <= t <= 6]; assert [h for h, t in zip(e.arr('chp', n), g.type) if 1 <= t <= 6] == hp, (what, 'hp')
    for k, (a, b) in enumerate(zip(e.balls(), g.b)):
        if b.st in (1, 3): assert a == (b.x, b.y, b.vx, b.vy, b.st), (what, k, a, (b.x, b.y, b.vx, b.vy, b.st))
        else: assert a[4] in (0, 2, 5), (what, k, a, b.st)
    for a in ('left', 'score', 'tofire', 'flying', 'extra'): assert e.w(a) == getattr(g, a), (what, a, e.w(a), getattr(g, a))
def turn(e, g, a, what, pics=True):
    """ein Schuss mit Winkel a, Schritt fuer Schritt gegen das Modell"""
    e.ww('aim', a); poke(e, 'aimdirty', [1]); e.tick(3); assert e.b('mode') == AIM; assert e.sw('lx') == g.lx
    c = e.w('clk'); e.key(32); assert e.b('mode') == FLY; ML.M.shoot(ctypes.byref(g), a); done = 0; n = 0
    while not done:
        c = e.w('clk'); e.tick()
        for _ in range((e.w('clk') - c) & 0xffff):
            assert not done, (what, 'laeuft weiter'); done = ML.M.step(ctypes.byref(g)); n += 1
        if not done: compare(e, g, (what, n))
        if pics and n and n % 37 == 0: same(e, (what, n))
    r = ML.M.endturn(ctypes.byref(g))
    if r == 1: assert e.b('mode') == WIN, what; return 1
    assert e.b('mode') == MOVE, (what, e.b('mode')); assert e.sw('newx') == g.lx and e.w('nballs') == g.balls
    e.tick(3); 
    if pics: same(e, (what, 'sinkt'))
    while e.b('mode') == MOVE: e.tick()
    assert e.b('mode') == (LOST if r < 0 else AIM), what
    return r

if __name__ == '__main__':
    files = {}; e = new(files=files); e.img.save(OUT + '/karte0.png'); rng = random.Random(1)
    # 1. alle Level mit der Loesung des Bots
    for i in range(len(L)):
        start(e, i); g = model(i); e.img.save(OUT + '/level%02d.png' % (i + 1)); an = SOL[i][2:]
        for k, a in enumerate(an): r = turn(e, g, a, (i + 1, k), pics=i % 4 == 0)
        assert r == 1 and e.b('nstars') == 3, i + 1
        if i == 3: step(e, 20); e.img.save(OUT + '/sieg.png')
        step(e, 60); assert e.b('panelon') == 1; 
        if i % 4 == 0: same(e, 'sieg'); e.img.save(OUT + '/tafel.png')
        print('Level %2d %-18s in %d Schuessen, %5d Punkte' % (i + 1, L[i][0], len(an), e.w('score')), flush=True)
    assert files[[k for k in files][0]][4:] == b'\3' * 40
    # 2. danebenschiessen, bis die Mauer unten ist
    for i in (1, 11, 34):
        start(e, i); g = model(i); r = 0; k = 0
        while r == 0: r = turn(e, g, rng.choice((0, 312, rng.randrange(313))), ('zufall', i + 1, k)); k += 1
        print('Level %d zufaellig: %s nach %d Schuessen' % (i + 1, 'geschafft' if r > 0 else 'verloren', k), flush=True)
        if r < 0: e.tick(2); same(e, 'verloren'); e.img.save(OUT + '/verloren.png'); step(e, 60); e.key(32); assert e.b('mode') == AIM
    # 3. Zielen mit der Maus: Winkel stimmt auf ein halbes Grad
    e = new(); start(e, 0)
    for _ in range(200):
        x, y = rng.randrange(624), rng.randrange(300); ox, oy = e.w('ox0'), e.w('oy0'); e.call('vis_ptr', cx=ox + x, dx=oy + y, bp=0x1234)
        assert e.g('bp') == 0x1234
        want = 180 - math.degrees(math.atan2(312 - y, x - 312)); got = 12 + e.w('aim') / 2
        assert abs(max(12, min(168, want)) - got) <= .8, (x, y, want, got)
        e.tick()
    same(e, 'ziel'); e.img.save(OUT + '/ziel.png')
    # 4. Pause, Zurueckrufen, Zeitraffer, Tasten
    e.key(0x93, 0xff); a = e.w('aim'); e.key(0x92, 0xff); assert e.w('aim') == a + 2
    e.key(0x0d, 0xff); assert e.b('mode') == FLY; step(e, 30); e.key(ord('p')); assert e.b('mode') == PAUSE; e.tick(2); same(e, 'pause'); e.img.save(OUT + '/pause.png'); t = e.w('ft'); e.tick(30); assert e.w('ft') == t
    e.key(ord('p')); e.tick(2); same(e, 'weiter'); e.key(ord('r')); step(e, 50); assert e.b('mode') == AIM
    e.key(32); step(e, 20); e.click(300, 200); assert e.b('fast') == 1
    e.key(ord('l')); e.tick(3); assert e.b('mode') == TITLE; same(e, 'karte')
    # 5. Karte: nur offene Level; Spielstand
    e = new(files={}); ox, oy = e.w('ox0'), e.w('oy0')
    def cell(i): return ox + 152 + 20 + 28 * (i % 10) + 12, oy + 96 + 52 + 31 * (i // 10) + 12
    e.click(*cell(1)); assert e.b('mode') == TITLE; e.click(*cell(0)); assert e.b('mode') == AIM
    f = {'x': 0}; f = dict(files); e = new(files=f, watch=True); assert e.arr('stars', 40) == b'\3' * 40; e.img.save(OUT + '/karte1.png')
    e.click(*cell(27)); assert e.b('mode') == AIM and e.w('level') == 27; e.tick(3); e.key(32); step(e, 40)
    e.call('m_clear'); assert e.arr('stars', 40) == b'\3' * 40; e.call('m_clear'); assert e.arr('stars', 40) == bytes(40); e.tick(3); same(e, 'leer')
    # 6. Ton schweigt beim Schliessen und wenn er aus ist
    spk = lambda: [v & 3 for p, v in e.ports if p == 0x61][-1]
    e.click(*cell(0)); e.tick(2); assert spk() == 3; e.call('vis_closed'); assert spk() == 0; p = e.posted; e.tick(); assert e.posted == p
    e.draw(); e.key(ord('t')); n = len(e.ports); e.key(32); step(e, 60); assert len(e.ports) == n
    # 7. Fenstergroessen und lange Animation der Nebenfiguren
    for vw, vh in ((630, 417), (790, 537), (1270, 960), (1910, 1000), (200, 120)):
        e = new(vw, vh); step(e, 20); same(e, vw); e.img.save(OUT + '/karte_%d.png' % vw); start(e, 0)
        for k in range(12): step(e, 40 if vw != 630 else 200); same(e, (vw, k))
        e.key(32); step(e, 45); same(e, vw); e.img.save(OUT + '/spiel_%d.png' % vw)
    # 8. Texte bleiben in Tafel und Leiste
    e = new(); poke(e, 'stars', b'\3' * 40); lim = e.w('ox0')
    for i in range(40): start(e, i); e.ww('score', 24000); e.texts.clear(); e.draw(); assert all(x1 <= 626 for x0, y, x1, t in e.texts), e.texts
    for m in (TITLE, WIN, LOST, PAUSE):
        for k in (1, 2, 3):
            e.texts.clear(); poke(e, 'mode', [m]); poke(e, 'nstars', [k]); poke(e, 'panelon', [1]); e.draw()
            for x0, y, x1, t in e.texts:
                if y < 368: assert x0 >= lim + 160 and x1 <= lim + 466, (t, x0, x1)
    for n in ('t_locked', 't_danger', 't_sure', 't_cleared', 't_son'):
        poke(e, 'mode', [AIM]); poke(e, 'panelon', [0]); e.ww('msgptr', e.sym[n]); e.ww('msgt', 9); e.texts.clear(); e.draw(); assert e.texts[-1][2] <= 626, e.texts[-1]
    print('alles in Ordnung')
