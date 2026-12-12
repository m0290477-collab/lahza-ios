"""Generate original, seamless texture tiles per theme + shared attachment sprites.
Out: assets/<theme>/{body,deck,controls,board,panel}.jpg (512 px seamless, baked soft relief, sRGB)
     assets/<theme>/normal_deck.png (256 px tangent-space normal for optional SceneKit/Metal lighting)
     assets/shared/*.png (transparent sprites, neutral, tint in-app)"""
import sys, os, json, math
sys.path.insert(0, '/workspace/work/lahza/design/theme_worlds')
from kit import *
import themes as TH

OUT = TW + 'assets/'
N = 512


def periodic(a):
    """make any HxW(xC) array seamless by cross-fading with its half-offset copy"""
    h, w = a.shape[:2]
    y = np.abs(np.linspace(-1, 1, h))[:, None]; x = np.abs(np.linspace(-1, 1, w))[None, :]
    wgt = (np.clip(1 - np.maximum(x, y), 0, 1)) ** 0.7
    if a.ndim == 3: wgt = wgt[..., None]
    b = np.roll(np.roll(a, h // 2, 0), w // 2, 1)
    return a * wgt + b * (1 - wgt)


def tile(kind, col, col2=None, seed=0, n=N, **kw):
    sc = Scene(n, n, S=1, seed=seed)
    sl, X, Y = sc.region(0, 0, n, n)
    m = Mat(kind, col, col2, **kw)
    s = surface(sc, sl, X, Y, m, seed)
    alb = periodic(s['alb']); h = periodic(s['h']); metal = periodic(s['metal']); rough = periodic(s['rough'])
    # periodic normals
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5; gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    nx, ny, nz = -gx * 1.6, -gy * 1.6, np.ones_like(h); inv = 1 / np.sqrt(nx ** 2 + ny ** 2 + 1); nx *= inv; ny *= inv; nz *= inv
    L = np.array([-0.45, -0.6, 0.66]); L /= np.linalg.norm(L)
    ndl = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)
    diffuse = 0.62 + 0.5 * (ndl - L[2])            # flat surface ~0.62..: keeps tone near albedo
    spec = (np.clip(ndl, 0, 1) ** (8 + 40 * (1 - rough))) * (1 - rough) * 0.35
    lit = alb * (diffuse[..., None] * (1 - 0.35 * metal[..., None]) + 0.35 * metal[..., None]) + spec[..., None] * (0.3 + 0.7 * metal[..., None])
    lit = lit * 1.5  # albedo is linear; bring mid tones back to the swatch value
    rgb = (lin2srgb(np.clip(lit, 0, 1)) * 255).astype(np.uint8)
    nm = np.dstack([(nx * 0.5 + 0.5), (ny * 0.5 + 0.5), (nz * 0.5 + 0.5)])
    return Image.fromarray(rgb), Image.fromarray((nm * 255).astype(np.uint8))


def gen_theme(key):
    t = TH.THEMES[key]; d = OUT + key + '/'; os.makedirs(d, exist_ok=True)
    for i, (slot, spec) in enumerate(t['mats'].items()):
        kind, col = spec[0], spec[1]; col2 = spec[2] if len(spec) > 2 else None
        n = 512 if slot in ('body', 'deck', 'board', 'panel') else 256
        img, nm = tile(kind, col, col2, seed=hash((key, slot)) % 9999, n=n)
        img.save(d + slot + '.jpg', quality=84, optimize=True, progressive=True)
        if slot == 'deck':
            nm.resize((256, 256), Image.LANCZOS).save(d + 'normal_deck.png', optimize=True)


# ------------------------------------------------------------------ shared sprites (neutral, tint in-app)
def sprite(name, w, h, build, light=(-0.45, -0.62, 0.64)):
    sc = Scene(w, h, S=2, seed=3)
    build(sc, w, h)
    if sc.alpha.max() == 0:
        sc.alpha[:] = np.clip(sc.h / 1.5, 0, 1)
    env = make_env(hexc('#FFFFFF'), sb=2.2, strip=2.0, accent_bounce=0.1)
    img, _, _ = sc.render(light=light, env=env, key=3.0, amb=0.55, steps=30)
    os.makedirs(OUT + 'shared', exist_ok=True)
    img.save(OUT + 'shared/' + name + '.png', optimize=True)


def sp_pushpin(sc, w, h):
    dome(sc, w / 2, h / 2, w * 0.38, Mat('gloss', '#E8E8E8'), 18, base=0, bevel=8, crown=10)
    dome(sc, w / 2 - 6, h / 2 - 6, w * 0.12, Mat('gloss', '#FFFFFF'), 34, base=20, bevel=4, crown=4)

def sp_magnet(sc, w, h):
    magnet(sc, w / 2, h / 2, w * 0.4, hexc('#D8D8D8'), hexc('#F0F0F0'), 0)

def sp_nail(sc, w, h):
    screwhead(sc, w / 2, h / 2, w * 0.3, 2, hexc('#9A9A9A'), kind='nail', rough=0.5)

def sp_bolt(sc, w, h):
    sl, X, Y = sc.region(0, 0, w, h)
    a = np.arctan2(Y - h / 2, X - w / 2); r = np.hypot(X - w / 2, Y - h / 2)
    hexd = r * np.cos(((a + np.pi / 6) % (np.pi / 3)) - np.pi / 6) - w * 0.36
    put(sc, sl, X, Y, sc.cov(hexd), sc.bevel_profile(hexd, 14, 4, 0, 'chamfer'), Mat('satin', '#BBBBBB'))
    screwhead(sc, w / 2, h / 2, w * 0.18, 14, hexc('#CCCCCC'), kind='rivet')

def sp_peg(sc, w, h):   # wooden clothes-peg, vertical
    slab(sc, 'rrect', w * 0.3, 4, w * 0.7, h - 4, Mat('wood', '#D8C3A0', '#B89A70', vertical=True), 12, bevel=5, r=8)
    sc.apply(*sc.region(w * 0.3, h * 0.42, w * 0.7, h * 0.47)[:1], np.ones((1, 1), np.float32) * 0, alpha=None) if False else None
    slab(sc, 'rrect', w * 0.28, h * 0.4, w * 0.72, h * 0.5, Mat('satin', '#B8B8B8'), 15, bevel=3, r=4)

def sp_corner(sc, w, h):  # photo corner (top-left), triangle
    sl, X, Y = sc.region(0, 0, w, h)
    s = np.maximum(np.maximum(-X + 2, -Y + 2), (X + Y) - w * 0.95)
    put(sc, sl, X, Y, sc.cov(s), sc.bevel_profile(s, 4, 2, 0, 'round'), Mat('matte', '#E0E0E0'))

def sp_clip(sc, w, h):   # binder/paper clip
    sl, X, Y = sc.region(0, 0, w, h)
    s1 = np.abs(sc.sd_rrect(X, Y, w / 2, h / 2, w * 0.22, h * 0.42, w * 0.22)) - 3
    s2 = np.abs(sc.sd_rrect(X, Y, w / 2, h * 0.56, w * 0.12, h * 0.3, w * 0.12)) - 3
    s = np.minimum(s1, np.where(Y > h * 0.3, s2, 1e3))
    put(sc, sl, X, Y, sc.cov(s), 4 + 2 * smooth(0, -3, s), Mat('chrome', '#D0D0D0'))

def sp_tape(sc, w, h):
    sc.alb[:] = 0
    tape(sc, w / 2, h / 2, w - 16, h - 12, 0, hexc('#F0F0F0'), 0, alpha=1.0, seed=2)
    sc.alpha[:] = (sc.h > 0.5).astype(np.float32) * 0.78

def sp_ribbon(sc, w, h):
    slab(sc, 'rrect', 6, h * 0.3, w - 6, h * 0.7, Mat('satin', '#E8E8E8', rough=0.3), 6, bevel=6, r=4)

def sp_pearl_pin(sc, w, h):
    dome(sc, w / 2, h / 2, w * 0.36, Mat('pearl', '#F4F4F4'), 20, base=0, bevel=14, crown=8)

def sp_heart_pin(sc, w, h):
    slab(sc, 'heart', w * 0.12, h * 0.12, w * 0.88, h * 0.88, Mat('gloss', '#EEEEEE'), 16, bevel=10)

def sp_star_clip(sc, w, h):
    slab(sc, 'star', w * 0.1, h * 0.1, w * 0.9, h * 0.9, Mat('gold', '#E0E0E0'), 12, bevel=5)


SPRITES = dict(pushpin=(sp_pushpin, 96, 96), magnet=(sp_magnet, 96, 96), nail=(sp_nail, 64, 64), bolt=(sp_bolt, 72, 72),
               peg=(sp_peg, 72, 180), photo_corner=(sp_corner, 96, 96), paper_clip=(sp_clip, 72, 160), washi=(sp_tape, 300, 80),
               ribbon=(sp_ribbon, 300, 60), pearl_pin=(sp_pearl_pin, 80, 80), heart_pin=(sp_heart_pin, 96, 96), star_clip=(sp_star_clip, 96, 96))


if __name__ == '__main__':
    what = sys.argv[1:] or ['all']
    if 'sprites' in what or 'all' in what:
        for k, (fn, w, h) in SPRITES.items():
            try:
                sprite(k, w, h, fn); print('sprite', k)
            except Exception as e:
                print('sprite FAIL', k, e)
    keys = [k for k in what if k in TH.THEMES] or (TH.ORDER if ('all' in what or 'themes' in what) else [])
    for k in keys:
        gen_theme(k); print('theme', k, flush=True)
