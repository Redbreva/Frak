"""Trogg's climbing poses and body surfaces (seen from behind), for render_climb.py.

Units are game world units, z up, his feet level at z = 0. The ladder is the plane y = 0 and he hangs in front of it,
towards the camera at -y. Rungs are 14 units apart. As he climbs H units, a gripping hand or foot stays on its rung,
so it moves down past his body by exactly H. One full cycle is 56 units: each hand moves up four rungs per cycle and
each foot two rungs, twice.

  python3 pose.py <ladder|rope|laddertop|ropetop> <frames> <out dir>     writes one .npz (skin, tunic and hair frame) per frame
"""
import sys, math, numpy as np
from skimage.measure import marching_cubes
CYCLE, RUNG = 56.0, 14.0

def ease(t): return t * t * (3 - 2 * t)
def limb(H, period, plant_h, top, duty):
    """Relative height and swing (0..1..0) of a hand or foot planted at climb height plant_h, at height top above his feet."""
    u = ((H - plant_h) % period) / period
    if u < duty: return top - u * period, 0.0
    s = (u - duty) / (1 - duty)
    low = top - duty * period
    return low + (top - low) * ease(s), math.sin(math.pi * s)

def topout(H, period, plant_h, first, duty, ledge):
    """As limb(), but near the top: rungs level with the ledge or above it become the ledge itself."""
    k = math.floor((H - plant_h) / period); u = (H - plant_h) / period - k
    r = lambda j: min(first + j * period, ledge)
    if u < duty: return r(k) - H, 0.0
    s = (u - duty) / (1 - duty); return r(k) + (r(k + 1) - r(k)) * ease(s) - H, math.sin(math.pi * s) * min(1, (r(k + 1) - r(k)) / 20)

def ik(a, b, l1, l2, pole):
    a, b, pole = map(np.asarray, (a, b, pole)); d = b - a; L = np.linalg.norm(d); n = d / L
    L2 = min(L, (l1 + l2) * .995); x = (l1 * l1 - l2 * l2 + L2 * L2) / (2 * L2); h = math.sqrt(max(0, l1 * l1 - x * x))
    p = pole - n * np.dot(pole, n); p = p / np.linalg.norm(p)
    return a + n * x * (L / L2) + p * h

def pose(H, kind, d=None):
    """H: height climbed past a rung. d: how far his feet still are below the ledge at the top, or None lower down."""
    w = 2 * math.pi * H / CYCLE
    hx, fx = (11.6, 6.2) if kind == "ladder" else (1.3, 2.6)
    P = {}
    # Left hand on rung 70 from H = -2, right hand half a cycle later; the feet step twice as often.
    lh, ls = limb(H, CYCLE, -2, 72, .56); rh, rs = limb(H, CYCLE, 26, 72, .56)
    lf, lfs = limb(H, CYCLE / 2, -1, 15, .56); rf, rfs = limb(H, CYCLE / 2, 13, 15, .56)
    if d is not None:
        lh, ls = topout(H, CYCLE, -2, 70, .56, H + d); rh, rs = topout(H, CYCLE, 26, 98, .56, H + d)
        lh, rh = max(lh, 21), max(rh, 21)       # his arms are straight: he lets go of the ledge
        near = ease(min(1, max(0, (58 - d) / 16))); hx = hx + (11.8 - hx) * near
    sway = math.sin(w + .6) * (1 if d is None else min(1, d / 40))
    P["sway"], P["roll"] = 1.1 * sway, math.radians(3.6) * sway
    P["hand"] = [np.array([-hx - (1.6 * ls if kind == "ladder" else 3.4 * ls), -2.6 * ls - .8, lh]),
                 np.array([hx + (1.6 * rs if kind == "ladder" else 3.4 * rs), -2.6 * rs - .8, rh])]
    P["open"] = [ls, rs]
    P["foot"] = [np.array([-fx - 1.6 * lfs, -1.5 - 3 * lfs, lf + 1.6]), np.array([fx + 1.6 * rfs, -1.5 - 3 * rfs, rf + 1.6])]
    P["fswing"] = [lfs, rfs]; P["kind"] = kind; P["H"] = H
    return P

# --- signed distance shapes
def smin(a, b, k):
    h = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b * (1 - h) + a * h - k * h * (1 - h)
class Grid:
    def __init__(s, lo, hi, step):
        s.lo, s.step = np.array(lo, float), step
        ax = [np.arange(lo[i], hi[i] + step, step, dtype=np.float32) for i in range(3)]
        s.X, s.Y, s.Z = np.meshgrid(*ax, indexing="ij"); s.shape = s.X.shape
        s.f = np.full(s.shape, 50, np.float32)
    def box(s, pts, r):
        p = np.array(pts); a = np.floor((p.min(0) - r - s.lo) / s.step).astype(int); b = np.ceil((p.max(0) + r - s.lo) / s.step).astype(int) + 1
        return tuple(slice(max(0, a[i]), max(1, min(s.shape[i], b[i]))) for i in range(3))
    def cap(s, a, b, r1, r2, k=.8):
        a, b = np.asarray(a, float), np.asarray(b, float); q = s.box([a, b], max(r1, r2) + 2.5 + k)
        X, Y, Z = s.X[q] - a[0], s.Y[q] - a[1], s.Z[q] - a[2]; d = b - a; L = max(1e-6, float(d @ d))
        t = np.clip((X * d[0] + Y * d[1] + Z * d[2]) / L, 0, 1)
        v = np.sqrt((X - t * d[0]) ** 2 + (Y - t * d[1]) ** 2 + (Z - t * d[2]) ** 2) - (r1 + (r2 - r1) * t)
        s.f[q] = smin(s.f[q], v.astype(np.float32), k)
    def mesh(s):
        v, f, n, _ = marching_cubes(s.f, 0, spacing=(s.step,) * 3); return (v + s.lo).astype(np.float32), f[:, ::-1].astype(np.int32)
def ell(X, Y, Z, c, r):
    q = np.sqrt(((X - c[0]) / r[0]) ** 2 + ((Y - c[1]) / r[1]) ** 2 + ((Z - c[2]) / r[2]) ** 2); return (q - 1) * min(r)

def build(P, step=.32):
    rl, sx = P["roll"], P["sway"]; c, s_ = math.cos(rl), math.sin(rl); PIV = np.array([0, 0, 30.])
    def body(p):       # body space (upright) -> world
        x, y, z = np.asarray(p, float) - PIV; return np.array([c * x + s_ * z + sx, y, -s_ * x + c * z]) + PIV
    BY = -11.5
    g = Grid((-27, -23, -6), (27, 8, 84), step)
    X0, Z0 = g.X - PIV[0] - sx, g.Z - PIV[2]; BX, BZ = c * X0 - s_ * Z0 + PIV[0], s_ * X0 + c * Z0 + PIV[2]
    torso = ell(BX, g.Y, BZ, (0, BY + .3, 26.5), (11.0, 9.4, 9.6))
    torso = smin(torso, ell(BX, g.Y, BZ, (0, BY + .8, 36), (9.4, 7.4, 11.5)), 5)
    but = np.minimum(ell(BX, g.Y, BZ, (-4.3, BY - 3.6, 23.2), (5.8, 6, 5.6)), ell(BX, g.Y, BZ, (4.3, BY - 3.6, 23.2), (5.8, 6, 5.6)))
    torso = smin(torso, but, 1.5).astype(np.float32)
    g.f = torso + .28; t = Grid.__new__(Grid); t.__dict__ = dict(g.__dict__); t.f = torso - .12
    g.cap(body((0, BY + 1, 44)), body((0, BY + 1, 50)), 4.2, 4.2, 2)
    joints = {}
    for i, sd in enumerate((-1, 1)):
        up = max(0, (P["hand"][i][2] - 44) / 28)
        sh = body((sd * (9.0 - .9 * up), BY + .6, 42.2 + 3.2 * up)); h = P["hand"][i]; op = P["open"][i]
        wr = h + np.array([sd * (.3 if P["kind"] == "ladder" else 1.4), -1.4, -3.6])
        el = ik(sh, wr, 13.6, 13.2, (sd * .62, -.45, -.8)); joints["el%d" % i] = el
        g.cap(body((sd * 5, BY + .6, 40)), sh, 4.2, 3.7, 2.4); g.cap(sh, el, 3.5, 2.75, 1.6); g.cap(el, wr, 2.85, 2.0, 1.0)
        g.cap(wr, h + np.array([0, -1.0, -.6]), 2.0, 2.5, 1.0)                                  # back of the hand
        g.cap(h + np.array([-1.5, -1.1, .1]), h + np.array([1.5, -1.1, .1]), 1.9, 1.9, .8)
        for j in range(4):                                                                        # fingers over the rung
            x = (j - 1.5) * 1.55; sp = 1 + .35 * op; k0 = h + np.array([x, -1.2, 1.3]); k1 = h + np.array([x * sp, -.2 - .4 * op, 3.0 + .9 * op]); k2 = h + np.array([x * sp, 1.7 - 1.2 * op, 2.2 + 2.5 * op])
            g.cap(k0, k1, .95, .9, .25); g.cap(k1, k2, .9, .8, .25)
        g.cap(h + np.array([-sd * 1.6, -1.2, -.9]), h + np.array([-sd * (3.4 + .5 * op), -.3, .3 + op]), 1.05, .85, .5)   # thumb
        # legs
        ft = P["foot"][i]; hp = body((sd * 5.3, BY - .2, 22.3)); an = ft + np.array([0, -3.0, 2.2])
        kn = ik(hp, an, 10.6, 10.4, (sd * 1.0, .15, .12)); mid = hp + (kn - hp) * .5
        g.cap(hp, kn, 4.3, 3.1, 1.4); g.cap(kn, an, 3.15, 2.15, .8)
        t.cap(hp, mid, 5.3, 4.55, 2.2)
        pit = P["fswing"][i]; heel = ft + np.array([0, -4.0, 1.5]); ball = ft + np.array([sd * 3.6, .8, 1.0 + 1.2 * pit])
        g.cap(an, heel, 2.3, 2.2, 1); g.cap(heel, ball, 2.2, 2.6, 1.2)
        for j in range(4): g.cap(ball + np.array([sd * 1.2, (j - 1.5) * 1.3, -.2]), ball + np.array([sd * (3.2 - .35 * abs(j - 1)), (j - 1.5) * 1.55, -.35]), 1.25, 1.1 + (.25 if j == 3 else 0), .25)
        # the leg opening of the shorts
        n = (kn - hp) / np.linalg.norm(kn - hp); o = hp + (kn - hp) * .56
        side = (g.X - o[0]) * n[0] + (g.Y - o[1]) * n[1] + (g.Z - o[2]) * n[2]
        rad = np.sqrt(np.maximum(0, (g.X - o[0]) ** 2 + (g.Y - o[1]) ** 2 + (g.Z - o[2]) ** 2 - side ** 2))
        t.f = np.where((rad < 7.5) & (side > -1.5) & (side < 9), np.maximum(t.f, side), t.f)
    # arm holes and neck line
    for sd in (-1, 1): t.f = np.maximum(t.f, -(ell(BX, g.Y, BZ, (sd * 13.0, BY - 1, 38.5), (6.6, 30, 10.2))))
    t.f = np.maximum(t.f, -(ell(BX, g.Y, BZ, (0, BY - 1, 49), (4.6, 30, 7.5)))); t.f = np.maximum(t.f, BZ - 46)
    head = body((0, BY + 1.2, 53.5)); return g.mesh(), t.mesh(), head

if __name__ == "__main__":
    kind, n, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    TOP = 74.0                                    # the last 74 units, ladders ending 28 below the ledge
    top = kind.endswith("top"); base = kind[:-3] if top else kind
    only = [int(x) for x in sys.argv[4].split(",")] if len(sys.argv) > 4 else range(n)
    for i in only:
        d = (i + .5) * TOP / n; P = pose(35 - d, base, d) if top else pose((i + .5) * CYCLE / n, base); (sv, sf), (tv, tf), head = build(P)
        np.savez(f"{out}/{kind}_{i:02d}.npz", sv=sv, sf=sf, tv=tv, tf=tf, head=head, roll=P["roll"], H=P["H"])
        print(kind, i, len(sv), len(tv), flush=True)
