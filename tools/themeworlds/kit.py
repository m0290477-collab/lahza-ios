"""Lahza theme worlds kit: materials, parts and post for per-theme concept renders.
Full phone screen 1290x2796, heightfield + PBR engine (drawer_styles/engine.py) at S=1."""
import sys, math, time, os
sys.path.insert(0, '/workspace/work/lahza/design/drawer_styles')
sys.path.insert(0, '/workspace/work/lahza/design/album_styles')
from lib import *            # engine, W, H, make_print, place_print, tape, pin, magnet, icons, round_button, pill, recess, lightmask, finish
import engine as _eng
from PIL import ImageFont

TW = '/workspace/work/lahza/design/theme_worlds/'
FD = TW + 'fonts/'
RES = '/workspace/work/lahza/fix63/repo/app/Lahza/Resources/'
SAMP = '/workspace/work/lahza/design/samples/'

# ---------------------------------------------------------------- fonts (name -> (path, weight or None))
XF = {
    'fredoka': (FD + 'Fredoka.ttf', 650), 'fredoka_l': (FD + 'Fredoka.ttf', 500),
    'baloo': (FD + 'Baloo2.ttf', 800), 'cinzel': (FD + 'Cinzel.ttf', 600), 'cinzel_b': (FD + 'Cinzel.ttf', 800),
    'orbitron': (FD + 'Orbitron.ttf', 700), 'quicksand': (FD + 'Quicksand.ttf', 650), 'quicksand_l': (FD + 'Quicksand.ttf', 500),
    'playfair': (FD + 'PlayfairDisplay.ttf', 600), 'playfair_b': (FD + 'PlayfairDisplay.ttf', 800),
    'cormorant': (FD + 'CormorantGaramond.ttf', 600), 'cormorant_b': (FD + 'CormorantGaramond.ttf', 700),
    'oswald': (FD + 'Oswald.ttf', 600), 'oswald_l': (FD + 'Oswald.ttf', 400), 'grotesk': (FD + 'SpaceGrotesk.ttf', 600),
    'grotesk_l': (FD + 'SpaceGrotesk.ttf', 450), 'messiri': (FD + 'ElMessiri.ttf', 600),
    'bungee': (FD + 'Bungee-Regular.ttf', None), 'creepster': (FD + 'Creepster-Regular.ttf', None),
    'monoton': (FD + 'Monoton-Regular.ttf', None), 'righteous': (FD + 'Righteous-Regular.ttf', None),
    'vibes': (FD + 'GreatVibes-Regular.ttf', None), 'marcellus': (FD + 'Marcellus-Regular.ttf', None),
    'pacifico': (FD + 'Pacifico-Regular.ttf', None), 'bowlby': (FD + 'BowlbyOneSC-Regular.ttf', None),
    'shrikhand': (FD + 'Shrikhand-Regular.ttf', None), 'amatic': (FD + 'AmaticSC-Bold.ttf', None),
    'fraktur': (FD + 'UnifrakturMaguntia-Book.ttf', None), 'plexmono': (FD + 'IBMPlexMono-Medium.ttf', None),
    'elite': (FD + 'SpecialElite-Regular.ttf', None), 'xmas': (FD + 'MountainsofChristmas-Bold.ttf', None),
    'lucky': (FD + 'LuckiestGuy-Regular.ttf', None), 'italiana': (FD + 'Italiana-Regular.ttf', None),
    'rye': (FD + 'Rye-Regular.ttf', None), 'audiowide': (FD + 'Audiowide-Regular.ttf', None),
    'kalam': ('/workspace/work/lahza/design/fonts/Kalam-Bold.ttf', None), 'marker': ('/workspace/work/lahza/design/fonts/PermanentMarker-Regular.ttf', None),
    'barlow': ('/workspace/work/lahza/fonts/BarlowCondensed-SemiBold.ttf', None),
    'barlow_m': ('/workspace/work/lahza/fonts/Barlow-Medium.ttf', None),
    'bookman': ('/usr/share/fonts/opentype/urw-base35/URWBookman-Demi.otf', None),
    'chancery': ('/usr/share/fonts/opentype/urw-base35/Z003-MediumItalic.otf', None),
}
_cache = {}
def F(name, px):
    key = (name, int(px))
    if key in _cache: return _cache[key]
    if name in XF:
        p, wgt = XF[name]; f = ImageFont.truetype(p, int(px))
        if wgt is not None:
            try:
                axes = f.get_variation_axes(); vals = []
                for a in axes:
                    nm = a.get('name', b'')
                    nm = nm.decode() if isinstance(nm, bytes) else str(nm)
                    vals.append(wgt if 'eight' in nm else a.get('default', a['minimum']))
                f.set_variation_by_axes(vals)
            except Exception:
                pass
    else:
        f = ImageFont.truetype(FONTS[name], int(px))
    _cache[key] = f
    return f

def _scene_font(self, name, size):
    return F(name, round(size * self.S))
Scene.font = _scene_font


# ---------------------------------------------------------------- colour helpers
def C(h): return hexc(h)
def mix(a, b, t): return np.asarray(a) * (1 - t) + np.asarray(b) * t


# ---------------------------------------------------------------- materials
def Mat(kind, col, col2=None, **kw):
    d = dict(kind=kind, col=C(col) if isinstance(col, str) else np.asarray(col, np.float32))
    d['col2'] = (C(col2) if isinstance(col2, str) else col2) if col2 is not None else None
    d.update(kw)
    return d

def surface(sc, sl, X, Y, m, seed=0):
    """returns dict of per-pixel albedo/height-add/rough/metal/aniso/coat/emit for material m over region"""
    k = m['kind']; col = m['col']; c2 = m['col2'] if m['col2'] is not None else col * 0.7
    rng = np.random.default_rng(seed + 11); shp = X.shape
    one = np.ones(shp, np.float32)
    out = dict(alb=col[None, None] * one[..., None], h=0 * one, rough=0.4 * one, metal=0 * one, aniso=0 * one, coat=0 * one, tang=0 * one, emit=None)
    if k in ('brushed', 'anodized', 'chrome', 'gold', 'satin', 'rosegold', 'brass', 'silver', 'pewter', 'copper'):
        br = brushed(shp, rng, not m.get('vertical', False))
        rough = dict(brushed=0.32, anodized=0.28, chrome=0.07, gold=0.12, satin=0.24, rosegold=0.14, brass=0.2, silver=0.1, pewter=0.36, copper=0.18)[k]
        out.update(alb=col[None, None] * (1 + 0.07 * br[..., None]), h=br * (0.7 if k in ('brushed', 'anodized', 'satin', 'pewter') else 0.15),
                   rough=rough * one, metal=one, aniso=(0.9 if k in ('brushed', 'anodized', 'satin', 'pewter') else 0.3) * one)
        if k == 'brass':
            pat = noise(shp, 40, rng, 3)
            out['alb'] = out['alb'] * (0.85 + 0.25 * pat[..., None])
    elif k == 'lacquer':
        out.update(rough=0.09 * one, coat=one, h=noise(shp, 30, rng, 2) * 0.2)
    elif k == 'gloss':        # glossy toy plastic
        out.update(rough=0.16 * one, coat=0.75 * one, h=noise(shp, 8, rng, 2) * 0.12)
    elif k == 'soft':         # soft-touch polycarbonate
        n = noise(shp, 3, rng, 2)
        out.update(rough=0.5 * one, h=n * 0.25, alb=col[None, None] * (0.97 + 0.06 * n[..., None]), coat=0.12 * one)
    elif k == 'ceramic':
        n = noise(shp, 5, rng, 2)
        out.update(rough=0.26 * one, h=n * 0.15, coat=0.55 * one, alb=col[None, None] * (0.97 + 0.05 * n[..., None]))
    elif k == 'enamel':
        out.update(rough=0.12 * one, coat=0.9 * one, h=noise(shp, 60, rng, 2) * 0.35)
    elif k == 'velvet':
        n = noise(shp, 2, rng, 2); big = noise(shp, 90, rng, 3)
        out.update(rough=0.96 * one, h=n * 0.35 + big * 0.8, alb=col[None, None] * (0.72 + 0.22 * n[..., None] + 0.28 * big[..., None]))
    elif k == 'leather':
        n = noise(shp, 4, rng, 3); n2 = noise(shp, 1.6, rng, 1)
        out.update(rough=0.55 * one, h=n * 1.3 + n2 * 0.3, alb=col[None, None] * (0.86 + 0.24 * n[..., None]), coat=0.1 * one)
    elif k == 'wood':
        sc_ = m.get('scale', 1.0)
        warp = noise(shp, 120, rng, 3) * 60 + noise(shp, 18, rng, 2) * 6
        g = np.sin((Y * (0.06 if m.get('vertical') else 0.0) + X * (0.0 if m.get('vertical') else 0.0) + (X if m.get('vertical') else Y) * 0.0 + warp + ((X if m.get('vertical') else Y) * 0.22)) / sc_)
        if m.get('vertical'):
            g = np.sin((X * 0.22 + warp) / sc_)
        else:
            g = np.sin((Y * 0.22 + warp) / sc_)
        rings = 0.5 + 0.5 * g; fib = noise((shp[0], shp[1]), 1.5, rng, 1)
        t = (rings ** 3)[..., None]
        out.update(alb=col[None, None] * (1 - t) + c2[None, None] * t, rough=(0.32 - 0.1 * rings) * one, coat=m.get('coat', 0.55) * one,
                   h=rings * 0.4 + fib * 0.25)
        out['alb'] = out['alb'] * (0.92 + 0.12 * fib[..., None])
    elif k == 'rust':
        n = noise(shp, 70, rng, 5); fine = noise(shp, 3, rng, 2); pit = noise(shp, 1.4, rng, 1)
        rust = smooth(0.5, 0.68, n)
        rc = mix(C('#7A3A1C'), C('#B5602A'), 0.5)
        a = col[None, None] * (1 - rust[..., None]) + rc[None, None] * rust[..., None] * (0.7 + 0.6 * fine[..., None])
        out.update(alb=a, rough=(0.55 + 0.4 * rust) * one, metal=(1 - rust) * 0.8, h=rust * 1.4 + fine * 0.8 - (pit > 0.86) * 1.2)
    elif k == 'bone':
        n = noise(shp, 25, rng, 4); f = noise(shp, 2, rng, 1)
        out.update(alb=col[None, None] * (0.86 + 0.2 * n[..., None]) * (0.96 + 0.06 * f[..., None]), rough=0.48 * one, coat=0.25 * one, h=n * 0.6 + f * 0.2)
    elif k == 'concrete':
        n = noise(shp, 180, rng, 5); f = noise(shp, 8, rng, 2)
        out.update(alb=col[None, None] * (0.78 + 0.35 * n[..., None] + 0.1 * (f[..., None] - 0.5)), rough=0.85 * one, h=1.0 * f + 0.6 * n)
    elif k == 'stone':     # sandstone / limestone
        n = noise(shp, 50, rng, 5); f = noise(shp, 2, rng, 1)
        strata = 0.5 + 0.5 * np.sin(Y * 0.05 + noise(shp, 200, rng, 3) * 8)
        out.update(alb=col[None, None] * (0.82 + 0.18 * n[..., None] + 0.1 * strata[..., None]) * (0.95 + 0.08 * f[..., None]), rough=0.8 * one, h=0.9 * f + 0.6 * n)
    elif k == 'marble':
        n = noise(shp, 140, rng, 5)
        v = np.abs(np.sin(X * 0.004 + Y * 0.006 + n * 9.0)); vein = smooth(0.06, 0.0, v)
        n2 = noise(shp, 60, rng, 4); v2 = smooth(0.03, 0.0, np.abs(np.sin(X * 0.009 - Y * 0.003 + n2 * 14)))
        vc = c2
        a = col[None, None] * (0.94 + 0.08 * n[..., None]) * (1 - (0.6 * vein + 0.35 * v2)[..., None]) + vc[None, None] * (0.6 * vein + 0.35 * v2)[..., None]
        out.update(alb=a, rough=0.12 * one, coat=0.85 * one)
    elif k == 'felt':
        n = noise(shp, 1.5, rng, 2); b = noise(shp, 40, rng, 3)
        out.update(alb=col[None, None] * (0.8 + 0.25 * n[..., None] + 0.1 * b[..., None]), rough=0.98 * one, h=n * 0.6)
    elif k == 'cork':
        n = noise(shp, 2.5, rng, 3); b = noise(shp, 9, rng, 2); dots = (noise(shp, 1.2, rng, 1) > 0.78)
        out.update(alb=col[None, None] * (0.72 + 0.4 * n[..., None]) * (1 - 0.35 * dots[..., None]), rough=0.9 * one, h=n * 1.5 + b * 0.8 - dots * 0.8)
    elif k == 'terrazzo':
        n = noise(shp, 1.6, rng, 1); chips = noise(shp, 7, rng, 1)
        cA = smooth(0.70, 0.74, chips); cB = smooth(0.26, 0.22, chips)
        a = col[None, None] * (0.96 + 0.06 * n[..., None])
        a = a * (1 - cA[..., None]) + c2[None, None] * cA[..., None]
        a = a * (1 - cB[..., None]) + m.get('col3', col * 0.5)[None, None] * cB[..., None]
        out.update(alb=a, rough=0.22 * one, coat=0.6 * one)
    elif k == 'carbon':
        u = (X + Y) % 16; v = (X - Y) % 16
        weave = ((u < 8) ^ (v < 8)).astype(np.float32)
        out.update(alb=col[None, None] * (0.7 + 0.6 * weave[..., None]), rough=0.25 * one, coat=0.9 * one, aniso=0.6 * one,
                   tang=np.where(weave > 0.5, np.pi / 4, -np.pi / 4).astype(np.float32), h=weave * 0.3)
    elif k == 'diamond':   # tread plate
        br = brushed(shp, rng, True)
        u = (X + Y * 0.5) % 32 - 16; v = (X - Y * 0.5 + 9) % 32 - 16
        bump = smooth(4.5, 2.0, np.hypot((u * 0.8 - v * 0.6), (u * 0.6 + v * 0.8) * 3.5))
        out.update(alb=col[None, None] * (1 + 0.05 * br[..., None]), metal=one, rough=0.38 * one, aniso=0.6 * one, h=bump * 2.6 + br * 0.4)
    elif k == 'frost':      # frosted glass / ice
        n = noise(shp, 3, rng, 2); b = noise(shp, 80, rng, 4)
        out.update(alb=col[None, None] * (0.9 + 0.15 * b[..., None]), rough=0.35 * one, coat=0.8 * one, h=n * 0.6 + b * 1.0)
    elif k == 'pearl':
        n = noise(shp, 60, rng, 4)
        iri = np.stack([0.98 + 0.05 * np.sin(n * 9), 0.96 + 0.05 * np.sin(n * 9 + 2), 0.97 + 0.06 * np.sin(n * 9 + 4)], -1)
        out.update(alb=col[None, None] * iri, rough=0.2 * one, coat=0.9 * one, metal=0.15 * one)
    elif k == 'quilt':     # tufted / quilted cushion (diamond)
        p = m.get('pitch', 64)
        u = (X + Y) % p - p / 2; v = (X - Y) % p - p / 2
        d = np.maximum(np.abs(u), np.abs(v)) / (p / 2)
        puff = np.clip(np.cos(np.clip(d, 0, 1) * math.pi / 2), 0, 1) ** 0.7
        n = noise(shp, 2, rng, 2)
        out.update(h=puff * 5.0 + n * 0.25, alb=col[None, None] * (0.7 + 0.35 * puff[..., None] + 0.08 * n[..., None]), rough=0.9 * one)
    elif k == 'knit':
        p = 16.0
        cx_ = (X % p) - p / 2
        vv = (Y % p) / p
        lean = np.where(cx_ < 0, 1, -1)
        st = np.abs(cx_ + lean * (vv - 0.5) * p * 0.45) / (p / 2)
        loop = np.clip(1 - st, 0, 1) ** 0.6 * np.clip(np.sin(vv * math.pi), 0, 1)
        n = noise(shp, 1.2, rng, 1)
        out.update(h=loop * 2.4 + n * 0.3, alb=col[None, None] * (0.62 + 0.45 * loop[..., None] + 0.06 * n[..., None]), rough=0.95 * one)
    elif k == 'paper':
        n = noise(shp, 1.5, rng, 1); b = noise(shp, 70, rng, 3)
        out.update(alb=col[None, None] * (0.93 + 0.06 * n[..., None] + 0.04 * b[..., None]), rough=0.85 * one, h=n * 0.3)
    elif k == 'sand':
        n = noise(shp, 1.3, rng, 1); rip = 0.5 + 0.5 * np.sin(Y * 0.09 + noise(shp, 120, rng, 3) * 10)
        out.update(alb=col[None, None] * (0.86 + 0.2 * n[..., None] + 0.06 * rip[..., None]), rough=0.95 * one, h=n * 0.8 + rip * 1.6)
    elif k == 'frosting':
        n = noise(shp, 30, rng, 3); f = noise(shp, 3, rng, 2)
        out.update(alb=col[None, None] * (0.95 + 0.06 * n[..., None]), rough=0.3 * one, coat=0.5 * one, h=n * 3.0 + f * 0.3)
    elif k == 'ice':
        n = noise(shp, 40, rng, 4); f = noise(shp, 2, rng, 1); cr = smooth(0.025, 0.0, np.abs(noise(shp, 70, rng, 3) - 0.5))
        out.update(alb=col[None, None] * (0.85 + 0.25 * n[..., None]) + cr[..., None] * 0.25, rough=0.12 * one, coat=one, h=n * 1.2 + f * 0.2 - cr * 0.6)
    elif k == 'neon':       # dark glossy acrylic
        out.update(rough=0.12 * one, coat=0.9 * one)
    elif k == 'matte':
        n = noise(shp, 3, rng, 2)
        out.update(rough=0.72 * one, h=n * 0.3, alb=col[None, None] * (0.95 + 0.08 * n[..., None]))
    elif k == 'glitter':
        n = noise(shp, 1.0, rng, 1); sp = (n > 0.8).astype(np.float32)
        out.update(alb=col[None, None] * (0.8 + 0.4 * n[..., None]), metal=0.6 * one, rough=(0.35 - 0.25 * sp) * one, coat=0.6 * one, h=n * 0.4)
    elif k == 'lace':
        n = noise(shp, 2, rng, 1)
        out.update(alb=col[None, None] * (0.95 + 0.05 * n[..., None]), rough=0.8 * one)
    if 'rough' in m: out['rough'] = m['rough'] * one
    if 'coat' in m and k not in ('wood',): out['coat'] = m['coat'] * one
    return out


def put(sc, sl, X, Y, cov, hgt, m, seed=0, mode='max', tex_h=1.0, tang=None):
    s = surface(sc, sl, X, Y, m, seed)
    sc.apply(sl, cov, height=hgt + s['h'] * tex_h, mode=mode, alb=s['alb'], rough=s['rough'], metal=s['metal'], aniso=s['aniso'],
             coat=s['coat'], tang=tang if tang is not None else s['tang'], alpha=None)
    if s['emit'] is not None:
        sc.apply(sl, cov, emit=s['emit'], alpha=None)


# ---------------------------------------------------------------- shapes
def sd_arch(X, Y, x0, y0, x1, y1, r=None):
    """pointed-free round arch: rectangle whose top is a half circle"""
    cx = (x0 + x1) / 2; hw = (x1 - x0) / 2; rr = hw if r is None else r
    cyb = (y0 + y1) / 2 + rr / 2
    rect = Scene.sd_rrect(X, Y, cx, (y0 + rr + y1) / 2, hw, (y1 - y0 - rr) / 2, min(18, hw * 0.2))
    circ = np.hypot(X - cx, Y - (y0 + rr)) - rr
    top = np.where(Y < y0 + rr, np.maximum(circ, -1e3), rect)
    return np.minimum(rect, np.where(Y < y0 + rr + 1, circ, 1e3))

def sd_mihrab(X, Y, x0, y0, x1, y1):
    """pointed (ogee-ish) arch: two circles intersect at top"""
    cx = (x0 + x1) / 2; hw = (x1 - x0) / 2; R = hw * 1.45; spring = y0 + hw * 1.05
    c1 = np.hypot(X - (cx + (R - hw)), Y - spring) - R
    c2 = np.hypot(X - (cx - (R - hw)), Y - spring) - R
    arch = np.maximum(c1, c2)
    rect = Scene.sd_rrect(X, Y, cx, (spring + y1) / 2, hw, (y1 - spring) / 2, min(14, hw * 0.15))
    return np.where(Y < spring, np.maximum(arch, y0 - Y), rect)

def sd_ellipse(X, Y, cx, cy, rx, ry):
    k0 = np.hypot((X - cx) / rx, (Y - cy) / ry); k1 = np.hypot((X - cx) / rx ** 2, (Y - cy) / ry ** 2)
    return k0 * (k0 - 1) / (k1 + 1e-6)

def sd_heart(X, Y, cx, cy, r):
    x = np.abs(X - cx) / r; y = -(Y - cy) / r * 1.0 + 0.55
    # iq heart sdf
    def dot2(a, b): return a * a + b * b
    c1 = np.sqrt(dot2(x - 0.25, y - 0.75)) - math.sqrt(2) / 4
    t = np.maximum(x + y, 0) * 0.5
    c2 = np.sqrt(np.minimum(dot2(x, y - 1.0), dot2(x - t, y - t))) * np.sign(x - y)
    d = np.where(y + x > 1.0, c1, c2)
    return d * r * 0.9

def sd_star(X, Y, cx, cy, r, n=5, inner=0.5):
    a = np.arctan2(X - cx, -(Y - cy)); rr = np.hypot(X - cx, Y - cy)
    seg = 2 * math.pi / n
    a2 = np.abs(((a % seg) + seg) % seg - seg / 2) / (seg / 2)
    rad = r * (inner + (1 - inner) * (a2 ** 1.6))
    return (rr - rad) * 0.8

def sd_shape(sc, X, Y, kind, x0, y0, x1, y1, r=20):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    if kind == 'rrect': return sc.sd_rrect(X, Y, cx, cy, (x1 - x0) / 2, (y1 - y0) / 2, r)
    if kind == 'arch': return sd_arch(X, Y, x0, y0, x1, y1)
    if kind == 'mihrab': return sd_mihrab(X, Y, x0, y0, x1, y1)
    if kind == 'oval': return sd_ellipse(X, Y, cx, cy, (x1 - x0) / 2, (y1 - y0) / 2)
    if kind == 'circle': return np.hypot(X - cx, Y - cy) - min(x1 - x0, y1 - y0) / 2
    if kind == 'heart': return sd_heart(X, Y, cx, cy + (y1 - y0) * 0.05, (x1 - x0) / 2)
    if kind == 'star': return sd_star(X, Y, cx, cy, (x1 - x0) / 2)
    if kind == 'tv':   # bulged screen
        hw, hh = (x1 - x0) / 2, (y1 - y0) / 2
        u = (X - cx) / hw; v = (Y - cy) / hh
        k = (np.abs(u) ** 4 + np.abs(v) ** 4) ** 0.25
        return (k - 1) * min(hw, hh)
    if kind == 'scallop':
        base = sc.sd_rrect(X, Y, cx, cy, (x1 - x0) / 2 - 10, (y1 - y0) / 2 - 10, r)
        a = np.arctan2(Y - cy, X - cx)
        return base - 10 * (0.5 + 0.5 * np.cos(a * 24))
    raise ValueError(kind)


def slab(sc, kind, x0, y0, x1, y1, m, top, bevel=8, base=0.0, r=20, seed=0, profile='round', mode='max', pad=6, tex_h=1.0, tang=None):
    """raised solid of any outline in material m"""
    sl, X, Y = sc.region(x0 - pad, y0 - pad, x1 + pad, y1 + pad)
    s = sd_shape(sc, X, Y, kind, x0, y0, x1, y1, r)
    put(sc, sl, X, Y, sc.cov(s), sc.bevel_profile(s, top, bevel, base, profile), m, seed, mode, tex_h, tang)
    return sl, X, Y, s

def well(sc, kind, x0, y0, x1, y1, m, top, depth, r=20, seed=0, lip=None, lipw=2.0):
    """recessed pocket of any outline"""
    sl, X, Y = sc.region(x0 - 6, y0 - 6, x1 + 6, y1 + 6)
    s = sd_shape(sc, X, Y, kind, x0, y0, x1, y1, r)
    c = sc.cov(s)
    S_ = surface(sc, sl, X, Y, m, seed)
    sc.apply(sl, c, height=top - depth + depth * smooth(-3.0, 0, s) + S_['h'] * 0.5, mode='min', alb=S_['alb'], rough=S_['rough'],
             metal=S_['metal'], aniso=S_['aniso'], coat=S_['coat'], alpha=None)
    if lip is not None:
        L = np.clip(sc.cov(s - lipw) - c, 0, 1)
        sc.apply(sl, L, alb=lip, rough=0.12, metal=1.0, alpha=None)
    return sl, X, Y, s

def ring(sc, cx, cy, r0, r1, m, top, base=0, bevel=4, seed=0, knurl=0, radial=True):
    sl, X, Y = sc.region(cx - r1 - 4, cy - r1 - 4, cx + r1 + 4, cy + r1 + 4)
    rr = np.hypot(X - cx, Y - cy); s = np.maximum(rr - r1, r0 - rr)
    h = sc.bevel_profile(s, top, bevel, base, 'round')
    if knurl:
        a = np.arctan2(Y - cy, X - cx)
        h = h - 1.4 * (0.5 + 0.5 * np.sin(a * knurl)) * (s < -bevel * 0.5)
    put(sc, sl, X, Y, sc.cov(s), h, m, seed, tang=(np.arctan2(Y - cy, X - cx) + np.pi / 2) if radial else None)
    return sl

def dome(sc, cx, cy, r, m, top, base=0, bevel=10, crown=6, seed=0, kind='circle'):
    sl, X, Y = sc.region(cx - r - 6, cy - r - 6, cx + r + 6, cy + r + 6)
    s = sd_shape(sc, X, Y, kind, cx - r, cy - r, cx + r, cy + r)
    rr = np.hypot(X - cx, Y - cy)
    h = sc.bevel_profile(s, top, bevel, base, 'round') + crown * np.clip(1 - (rr / r) ** 2, 0, 1)
    put(sc, sl, X, Y, sc.cov(s), h, m, seed, tang=np.arctan2(Y - cy, X - cx) + np.pi / 2)
    return sl

def screwhead(sc, cx, cy, r, base, col, kind='slot', rough=0.3):
    sl, X, Y = sc.region(cx - r - 2, cy - r - 2, cx + r + 2, cy + r + 2)
    dx, dy = X - cx, Y - cy; rr = np.hypot(dx, dy); sdf = rr - r
    hh = base + np.sqrt(np.clip(1 - (rr / r) ** 2, 0, 1)) * r * 0.4
    sc.apply(sl, sc.cov(sdf), height=hh, mode='max', alb=col, rough=rough, metal=1.0, aniso=0.6, tang=np.arctan2(dy, dx) + np.pi / 2, alpha=None)
    if kind == 'slot':
        a = 0.6
        slot = sc.cov(sc.sd_seg(X, Y, cx - math.cos(a) * r * 0.75, cy - math.sin(a) * r * 0.75, cx + math.cos(a) * r * 0.75, cy + math.sin(a) * r * 0.75, r * 0.13))
    elif kind == 'cross':
        slot = np.maximum(sc.cov(sc.sd_seg(X, Y, cx - r * 0.6, cy, cx + r * 0.6, cy, r * 0.12)), sc.cov(sc.sd_seg(X, Y, cx, cy - r * 0.6, cx, cy + r * 0.6, r * 0.12)))
    elif kind == 'rivet':
        slot = 0 * X
    elif kind == 'nail':
        slot = 0 * X
    else:
        slot = 0 * X
    sc.h[sl] -= 1.5 * slot * (rr < r)

def text(sc, x, y, s, font, size, col, mode='print', depth=1.0, anchor='mm', spacing=0.0, rough=0.5, metal=0.0, emit=None, height=None):
    return sc.text(x, y, s, font, size, anchor=anchor, spacing=spacing, mode=mode, depth=depth, color=col, rough=rough, metal=metal, emit=emit, height=height)


# ---------------------------------------------------------------- photo
def load_photo(name):
    for p in (RES + 'sample_%s.jpg' % name, SAMP + 'sample_%s.png' % name, name):
        if os.path.exists(p): return Image.open(p).convert('RGB')
    raise FileNotFoundError(name)

def emissive_photo(sc, kind, x0, y0, x1, y1, photo, top, r=20, glass=1.0, gain=0.92):
    sl, X, Y = sc.region(x0, y0, x1, y1)
    s = sd_shape(sc, X, Y, kind, x0, y0, x1, y1, r)
    hh, ww = X.shape
    img = srgb2lin(np.asarray(cover(photo, ww, hh), np.float32))
    edge = smooth(0, -26, s)[..., None]
    c = sc.cov(s)
    sc.apply(sl, c, height=top + 0 * X, mode='set', alb=np.zeros(3, np.float32), rough=0.05, metal=0.0, coat=glass, emit=img * gain * (0.55 + 0.45 * edge), alpha=None)
    return sl, X, Y, s


# ---------------------------------------------------------------- post helpers
def island(img):
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([463, 40, 827, 148], radius=54, fill=(0, 0, 0))
    return img

def zoom_pills(img, cx, y, style):
    """live overlay (UI, not baked): 0.5 1 2 4. style: dict(bg, sel, fg, selfg, font)"""
    over = Image.new('RGBA', img.size, (0, 0, 0, 0)); d = ImageDraw.Draw(over)
    w = 380; h = 92
    d.rounded_rectangle([cx - w / 2, y - h / 2, cx + w / 2, y + h / 2], radius=h / 2, fill=style.get('bg', (20, 20, 22, 150)))
    f = F(style.get('font', 'sansb'), 34)
    for i, t in enumerate(['0.5', '1', '2', '4']):
        x = cx - w / 2 + 50 + i * 93
        sel = (t == '1')
        d.ellipse([x - 37, y - 37, x + 37, y + 37], fill=style.get('sel', (250, 248, 242, 255)) if sel else style.get('chip', (30, 30, 32, 200)))
        d.text((x, y + 1), t, font=f, fill=style.get('selfg', (25, 25, 25, 255)) if sel else style.get('fg', (240, 240, 240, 255)), anchor='mm')
    return Image.alpha_composite(img.convert('RGBA'), over).convert('RGB')

def ev_pill(img, x, y, style):
    over = Image.new('RGBA', img.size, (0, 0, 0, 0)); d = ImageDraw.Draw(over)
    d.rounded_rectangle([x - 42, y - 90, x + 42, y + 90], radius=42, fill=style.get('bg', (20, 20, 22, 110)))
    fg = style.get('fg', (240, 240, 240, 220))
    d.line([(x - 12, y - 58), (x, y - 70), (x + 12, y - 58)], fill=fg, width=4)
    d.line([(x - 12, y + 58), (x, y + 70), (x + 12, y + 58)], fill=fg, width=4)
    d.ellipse([x - 11, y - 31, x + 11, y - 9], outline=fg, width=4)
    for i in range(8):
        a = i * math.pi / 4; d.line([(x + math.cos(a) * 16, y - 20 + math.sin(a) * 16), (x + math.cos(a) * 22, y - 20 + math.sin(a) * 22)], fill=fg, width=3)
    d.text((x, y + 24), '0', font=F('sans', 30), fill=fg, anchor='mm')
    return Image.alpha_composite(img.convert('RGBA'), over).convert('RGB')

def check_text_fits(font, size, s, maxw):
    return F(font, size).getlength(s) <= maxw
