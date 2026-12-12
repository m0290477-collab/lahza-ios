"""Build 66 (owner picked layout 3b 'Instant Deck' + photo-well album): pre-rendered deck layers.
Every layer is rendered twice from one scene: once with a neutral grey accent (base) and once with a white
accent (accent layer, alpha = exact accent coverage tracked while the scene is built). In the app the accent
layer is multiplied by each camera's accent colour, so one render serves all 29 cameras.
Usage: python3 render_deck.py [deck|puck|dial|shutterdn|badge|all]"""
import sys, time
sys.path.insert(0, '/workspace/work/lahza/design/bottom_layouts')
sys.path.insert(0, '/workspace/work/lahza/design/drawer_styles')
import numpy as np
from PIL import Image, ImageFilter
import engine
import parts, albumparts
from parts import *

OUT = '/workspace/work/lahza/b66/out/'
import os; os.makedirs(OUT, exist_ok=True)
ACC_W = np.array([0.80, 0.80, 0.80], np.float32)   # linear white-ish anodised
ACC_B = np.array([0.045, 0.045, 0.047], np.float32)  # base pass: dark neutral (edges stay neutral)
_orig_apply = engine.Scene.apply
TRACK = {'acc': None}


def tracked_apply(self, sl, cov, height=None, mode='set', alb=None, **kw):
    _orig_apply(self, sl, cov, height=height, mode=mode, alb=alb, **kw)
    if not hasattr(self, 'accm'):
        self.accm = np.zeros(self.h.shape, np.float32)
    if alb is not None:
        a = np.asarray(alb, np.float32)
        is_acc = a.ndim == 1 and TRACK['acc'] is not None and any(np.allclose(a, t, atol=1e-4) for t in TRACK['acc'])
        c = cov
        self.accm[sl] = self.accm[sl] * (1 - c) + (1.0 if is_acc else 0.0) * c


engine.Scene.apply = tracked_apply


def set_acc(v):
    for m in (parts, albumparts):
        m.acc = v; m.acc2 = v
    TRACK['acc'] = [v]


def env():
    return make_env(np.array([0.5, 0.5, 0.5], np.float32), sb=2.4, strip=2.6, accent_bounce=0.0)


def render2(build, W, H, S=2, name='x', bloom=0.45, steps=70):
    """build(sc) twice; returns base RGBA, accent RGBA (alpha = coverage)."""
    t0 = time.time()
    out = {}
    for tag, a in (('base', ACC_B), ('acc', ACC_W)):
        set_acc(a)
        sc = Scene(W, H, S=S, seed=5)
        sc.accm = np.zeros(sc.h.shape, np.float32)
        build(sc)
        img, _, _ = sc.render(env=env(), key=3.0, amb=0.5, bloom=bloom if tag == 'base' else 0.0, exposure=1.0, steps=steps)
        if tag == 'acc':
            m = Image.fromarray((np.clip(sc.accm, 0, 1) * 255).astype(np.uint8)).resize((W, H), Image.LANCZOS)
            al = np.asarray(img.split()[3], np.float32) / 255 * np.asarray(m, np.float32) / 255
            img.putalpha(Image.fromarray((al * 255).astype(np.uint8)))
        out[tag] = img
    out['base'].save(OUT + name + '_base.png'); out['acc'].save(OUT + name + '_acc.png')
    print(name, 'done', round(time.time() - t0, 1), 's', flush=True)
    return out


# ---------------- plate coordinates (1066 x 828, 1x in the 1290-wide frame) ----------------
SLOT = (48, 40, 1018, 116)
CAP = (48, 176, 250, 248); CAMS = (272, 176, 474, 248)
CNT = (610, 180, 790, 244); TMR = (826, 182, 1018, 244)
WELL = (52, 318, 300, 566)
DIAL = (470, 446, 100)
SHUT = (805, 450, 146)
PLATE = (48, 704, 340, 790)
PRO = (396, 718, 1018, 778)


def blank_plaque(sc, x0, y0, x1, y1):
    cy = (y0 + y1) / 2
    sl, X, Y = sc.region(x0 - 2, y0 - 2, x1 + 2, y1 + 2)
    s = sc.sd_rrect(X, Y, (x0 + x1) / 2, cy, (x1 - x0) / 2, (y1 - y0) / 2, 12)
    sc.apply(sl, sc.cov(s), height=sc.bevel_profile(s, P + 5, 3, P, 'chamfer'), alb=hexc('#D3D5D9'), rough=0.22, metal=1.0, aniso=1.0, tang=np.zeros_like(X), alpha=None)
    for sx in (x0 + 16, x1 - 16):
        screw(sc, sx, cy, 6, P + 4, alu2)


def track(sc, x0, y0, x1, y1, icon_l, icon_r, ir=17):
    r = min(x1 - x0, y1 - y0) / 2
    pocket(sc, x0, y0, x1, y1, r, depth=7, floor=deep)
    cy = (y0 + y1) / 2
    for fx, fn in ((x0 + r, icon_l), (x1 - r, icon_r)):
        draw_icon(sc, fn(fx, cy, ir), fx, cy, ir, mode='engrave', depth=0.6, color=grey * 0.9)


def counter_blank(sc, x0, y0, x1, y1, n=3):
    pocket(sc, x0, y0, x1, y1, 10, depth=7, floor=hexc('#0E0E10'))
    pad = 10; gap = 6
    dw = ((x1 - x0) - 2 * pad - gap * (n - 1)) / n
    for i in range(n):
        dx0 = x0 + pad + i * (dw + gap); dcx = dx0 + dw / 2; cy = (y0 + y1) / 2
        sl, X, Y = sc.region(dx0, y0 + 7, dx0 + dw, y1 - 7)
        hh = (y1 - y0) / 2 - 7
        s = sc.sd_rrect(X, Y, dcx, cy, dw / 2, hh, 3)
        cyl = np.sqrt(np.clip(1 - ((Y - cy) / (hh + 1)) ** 2, 0, 1)) * 5
        sc.apply(sl, sc.cov(s), height=P - 7 + cyl, alb=hexc('#1B1B1D'), rough=0.45, metal=0.0, coat=0.7, alpha=None)


def well_empty(sc, x0, y0, x1, y1):
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    hw, hh = (x1 - x0) / 2, (y1 - y0) / 2
    pocket(sc, x0 - 8, y0 - 8, x1 + 8, y1 + 8, 40, depth=5)
    sl, X, Y = sc.region(x0 - 2, y0 - 2, x1 + 2, y1 + 2)
    s = sc.sd_rrect(X, Y, cx, cy, hw, hh, 34)
    th = np.arctan2(Y - cy, X - cx)
    sc.apply(sl, sc.cov(s), height=sc.bevel_profile(s, P + 14, 7, P - 3, 'round'), alb=alu, rough=0.16, metal=1.0, aniso=0.9, tang=th + np.pi / 2, alpha=None)
    s2 = sc.sd_rrect(X, Y, cx, cy, hw - 15, hh - 15, 22)
    sc.apply(sl, sc.cov(s2), height=P + 9 + sc.bevel_profile(s2, 3, 2, 0, 'chamfer'), mode='set', alb=parts.acc, rough=0.28, metal=1.0, aniso=0.9, tang=th + np.pi / 2, alpha=None)
    s3 = sc.sd_rrect(X, Y, cx, cy, hw - 22, hh - 22, 16)
    c3 = sc.cov(s3)
    sc.apply(sl, c3, height=P - 4 + 2 * smooth(-2, 0, s3), mode='set', alb=deep, rough=0.4, metal=0.0, alpha=None)
    albumparts.jewel(sc, x1 - 16, y0 + 16, 22, ' ', 23)


def deck(sc):
    W, H = 1066, 828
    plate(sc, W, H)
    print_slot(sc, *SLOT)
    label(sc, 149, 156, 'CAPTURE', 16); track(sc, *CAP, icon_camera, icon_video)
    label(sc, 373, 156, 'CAMERA', 16); track(sc, *CAMS, icon_camera, icon_flip)
    label(sc, 700, 156, 'SHOTS', 16); counter_blank(sc, *CNT)
    label(sc, 922, 156, 'TIMER', 16); parts.key(sc, *TMR, alu2)
    well_empty(sc, *WELL)
    label(sc, 176, 606, 'ALBUM', 22, cream)
    # look selector: 25-tick arc (-150..150) + the knob (baked for its shadows; the app turns a copy of it on top)
    tick_ring(sc, DIAL[0], DIAL[1], DIAL[2] + 10, DIAL[2] + 22, n=25, a0=-150, a1=150, major=4, col=cream * 0.55, depth=0.7, width=2.0)
    cpocket(sc, DIAL[0], DIAL[1], DIAL[2] + 6, depth=3)
    dial_knob(sc, DIAL[0], DIAL[1], DIAL[2])
    grille(sc, DIAL[0], 636)
    shutter(sc, *SHUT)
    blank_plaque(sc, *PLATE)
    pro_handle(sc, *PRO)
    corner_screws(sc, W, H)


def puck(sc):
    # one switch puck (r 31) centred in a 90 x 90 tile
    knob(sc, 45, 45, 31, P - 7, P + 12, parts.acc, parts.acc, 0.0, ridges=56, rough=0.3, cap_col=alu, index_col=alu, dome=1.2)


def dial_knob(sc, c, cy, r):
    knob(sc, c, cy, r, P - 3, P + 30, alu, parts.acc, 0.0, ridges=110, rough=0.22, dome=2.4)
    sl, X, Y = sc.region(c - 20, cy - 20, c + 20, cy + 20)
    rr = np.hypot(X - c, Y - cy); s = rr - 14
    sc.apply(sl, sc.cov(s), height=P + 34 + 3 * np.sqrt(np.clip(1 - (rr / 14) ** 2, 0, 1)), mode='max', alb=parts.acc, rough=0.2, metal=0.7, coat=0.8, alpha=None)


def dial(sc):
    # the look knob alone (rotating layer), same geometry as in the deck, centred in a 240 x 240 tile
    c = 120; r = DIAL[2]
    dial_knob(sc, c, c, r)
    return
    sl, X, Y = sc.region(c - 20, c - 20, c + 20, c + 20)
    rr = np.hypot(X - c, Y - c); s = rr - 14
    sc.apply(sl, sc.cov(s), height=P + 34 + 3 * np.sqrt(np.clip(1 - (rr / 14) ** 2, 0, 1)), mode='max', alb=parts.acc, rough=0.2, metal=0.7, coat=0.8, alpha=None)
    draw_icon(sc, icon_sun(c, c - r * 0.5, r * 0.14), c, c - r * 0.5, r * 0.14, mode='engrave', depth=0.9, color=dark)


def shutter_dn(sc):
    # the shutter pressed in: whole button lower and the dome flatter, centred in a 320 x 320 tile
    c = 160; R = SHUT[2]
    sl, X, Y = sc.region(c - R - 3, c - R - 3, c + R + 3, c + R + 3)
    dx, dy = X - c, Y - c; rr = np.hypot(dx, dy); th = np.arctan2(dy, dx)
    s = rr - R
    hs = sc.bevel_profile(s, P + 9, 5, P - 8, 'round')
    rid = 0.5 + 0.5 * np.cos(th * 140)
    hs = hs - 1.6 * (1 - rid) * (rr > R * 0.88)
    sc.apply(sl, sc.cov(s), height=hs, alb=parts.acc, rough=0.3, metal=1.0, aniso=0.9, tang=th + np.pi / 2)
    r2 = R * 0.7; s2 = rr - r2
    sc.apply(sl, sc.cov(s2), height=P + 10 + sc.bevel_profile(s2, 6, 5, 0, 'chamfer'), alb=alu, rough=0.1, metal=1.0, aniso=0.95, tang=th + np.pi / 2, alpha=None)
    r3 = R * 0.58; s3 = rr - r3
    sc.apply(sl, sc.cov(s3), height=P + 9, alb=deep, rough=0.4, metal=1.0, alpha=None)
    r4 = R * 0.54; s4 = rr - r4
    h4 = sc.bevel_profile(s4, P + 15, 6, P + 9, 'round') + 3 * (1 - (rr / r4) ** 2) * (rr < r4)
    sc.apply(sl, sc.cov(s4), height=h4, alb=parts.acc, rough=0.2, metal=0.6, aniso=0.0, coat=0.9, alpha=None)


def badge3(sc):
    W, H = BW, BH; cx, cy = W / 2, H / 2
    sl, X, Y = sc.region(0, 0, W, H)
    s = sc.sd_rrect(X, Y, cx, cy, W / 2 - 2, H / 2 - 2, 26)
    sc.apply(sl, sc.cov(s), height=sc.bevel_profile(s, 14, 6, 0, 'round'), alb=parts.acc, rough=0.28, metal=1.0, aniso=1.0, tang=np.zeros_like(X))
    grip = ((X > W - 62) & (s < -7))
    sc.h[sl] -= 1.2 * (0.5 + 0.5 * np.cos(X * 3 * 1.4)) * grip
    s2 = sc.sd_rrect(X, Y, cx + 4, cy, 130, 30, 14)
    c2 = sc.cov(s2)
    sc.apply(sl, c2, height=8 + 3 * smooth(-1.5, 0, s2), mode='set', alb=hexc('#1E1E21'), rough=0.38, metal=1.0, aniso=0.0, alpha=None)
    sc.text(cx + 4, cy - 3, 'lahza', 'gothicb', 46, spacing=3, mode='emboss', height=15, color=cream, rough=0.4, metal=0.0)
    led_x = 52; led_col = hexc('#55E07A')
    sl, X, Y = sc.region(led_x - 20, cy - 20, led_x + 20, cy + 20)
    rr = np.hypot(X - led_x, Y - cy)
    s = rr - 15
    sc.apply(sl, sc.cov(s), height=sc.bevel_profile(s, 18, 3, 6, 'chamfer'), mode='set', alb=alu, rough=0.12, metal=1.0, aniso=0.9, tang=np.arctan2(Y - cy, X - led_x) + np.pi / 2, alpha=None)
    s = rr - 9.5
    sc.apply(sl, sc.cov(s), height=14 + 6 * np.sqrt(np.clip(1 - (rr / 9.5) ** 2, 0, 1)), mode='set', alb=led_col * 0.5, rough=0.05, metal=0.0, aniso=0.0,
             emit=led_col * (1.8 * np.clip(1 - rr / 11, 0, 1))[..., None], coat=1.0, alpha=None)


if __name__ == '__main__':
    what = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if what in ('deck', 'all'): render2(deck, 1066, 828, 2, 'deck')
    if what in ('puck', 'all'): render2(puck, 90, 90, 4, 'puck', bloom=0, steps=30)
    if what in ('dial', 'all'): render2(dial, 240, 240, 3, 'dial', bloom=0, steps=40)
    if what in ('shutterdn', 'all'): render2(shutter_dn, 320, 320, 3, 'shutterdn', bloom=0, steps=40)
    if what in ('badge', 'all'): render2(badge3, BW, BH, 3, 'badge', bloom=0.6, steps=40)
