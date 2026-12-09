# Lahza retro (1970s analog film camera) art generator. Original work, 2026-12-09.
# Renders every control from height fields + material masks with a studio environment:
# polished chrome, black pebbled leatherette (3 colourways), engraved numerals, amber meter face.
# Rotating parts are lit axially (rotation-invariant); the app adds the directional sheen live,
# driven by device tilt. Output: app/Lahza/Resources/Retro/*.png|jpg (@3x pixels).
# Usage: python3 tools/make_retro.py   (from repo root). Needs numpy, scipy, pillow, fonts in FONT_DIR.
import math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scipy.ndimage import gaussian_filter
from scipy.spatial import cKDTree

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app", "Lahza", "Resources", "Retro")
FONT_DIR = os.path.join(ROOT, "app", "Lahza", "Resources", "Fonts")
PREVIEW = "/workspace/work/lahza/design/b4/art"
os.makedirs(OUT, exist_ok=True)
os.makedirs(PREVIEW, exist_ok=True)

def font(name, size):
    return ImageFont.truetype(os.path.join(FONT_DIR, name + ".ttf"), size)

SS = 2  # supersampling

# ------------------------------------------------------------------ geometry helpers
def grid(n):
    y, x = np.mgrid[0:n, 0:n].astype(np.float64)
    c = (n - 1) / 2
    return x - c, y - c

def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0 + 1e-9), 0, 1)
    return t * t * (3 - 2 * t)

def normals(h, scale=1.0):
    hy, hx = np.gradient(h * scale)
    n = np.dstack([-hx, hy, np.ones_like(h)])  # x right, y up, z to viewer
    return n / np.linalg.norm(n, axis=2, keepdims=True)

def reflect(n):
    nz = n[..., 2:3]
    r = 2 * nz * n - np.array([0, 0, 1.0])
    return r / np.linalg.norm(r, axis=2, keepdims=True)

def lobe(r, d, width, power=2):
    d = np.array(d, float); d /= np.linalg.norm(d)
    cosang = np.clip((r * d).sum(-1), -1, 1)
    ang = np.arccos(cosang)
    return np.exp(-(ang / width) ** power)

def env_studio(r):
    """Directional studio: dark room, sharp softboxes and strips so chrome reads as chrome."""
    ry, rx = r[..., 1], r[..., 0]
    e = 0.018 + 0.04 * smooth(-0.2, 0.9, ry)
    e = e[..., None] * np.array([1.0, 0.98, 0.95])
    # what flat faces see (behind the camera): a soft panel, brighter at the top-left
    panel = lobe(r, (0.0, 0.12, 1.0), 0.50, 4) * (0.35 + 0.65 * smooth(-0.45, 0.45, ry - 0.35 * rx))
    e = e + 0.38 * panel[..., None] * np.array([1.0, 0.97, 0.93])
    e = e + 4.0 * lobe(r, (-0.55, 0.62, 0.56), 0.30, 10)[..., None] * np.array([1.0, 0.99, 0.97])
    e = e + 2.2 * (lobe(r, (0.86, 0.12, 0.49), 0.13, 8) * smooth(-0.7, -0.1, ry))[..., None] * np.array([0.95, 0.98, 1.0])
    e = e + 2.0 * lobe(r, (0.15, 0.96, 0.25), 0.16, 10)[..., None]
    band = np.exp(-((ry - 0.02) / 0.035) ** 2) * smooth(0.0, 0.4, r[..., 2] * 0 + (1 - np.abs(rx)))
    e = e + 0.9 * band[..., None] * np.array([1.0, 0.95, 0.88])
    e = e + 0.14 * smooth(0.3, 0.9, -ry)[..., None] * np.array([1.0, 0.80, 0.58])  # warm bounce from below
    return e

def env_axial(r):
    """Rotation-invariant studio (function of the angle from the view axis only): dark/bright rings."""
    a = np.arccos(np.clip(r[..., 2], -1, 1))
    e = (0.03 + 0.46 * np.exp(-(a / 0.30) ** 2) + 2.2 * np.exp(-((a - 0.72) / 0.10) ** 2)
         + 0.9 * np.exp(-((a - 1.35) / 0.12) ** 2) + 0.25 * np.exp(-((a - 2.0) / 0.2) ** 2))
    return e[..., None] * np.array([1.0, 0.975, 0.94])

def tonemap(c):
    c = np.clip(c, 0, None)
    c = c / (1 + 0.22 * c) * 1.15
    return np.clip(c, 0, 1) ** (1 / 2.2)

def shade(h, mats, axial=False, hscale=1.0, extra_spec=None):
    """mats: dict name->mask (0..1). Returns linear rgb."""
    n = normals(h, hscale)
    r = reflect(n)
    env = env_axial(r) if axial else env_studio(r)
    ndl = np.clip((n * np.array([-0.45, 0.55, 0.7]) / 1.0).sum(-1), 0, 1) if not axial else np.clip(n[..., 2], 0, 1)
    out = np.zeros(h.shape + (3,))
    tot = np.zeros(h.shape)
    def add(name, col):
        nonlocal out, tot
        if name in mats:
            m = mats[name]
            out += col * m[..., None]
            tot += m
    chrome = env * np.array([0.93, 0.92, 0.90])
    add("chrome", chrome)
    add("satin", gaussian_filter(chrome, (2, 2, 0)) * 0.85)
    add("black", 0.012 + 0.02 * ndl[..., None] + env * 0.04)
    add("blackgloss", 0.006 + env * 0.07)
    add("white", np.array([0.80, 0.79, 0.75]) * (0.55 + 0.45 * ndl[..., None]) + env * 0.05)
    add("red", np.array([0.62, 0.07, 0.05]) * (0.6 + 0.4 * ndl[..., None]) + env * 0.05)
    add("amber", np.array([0.95, 0.55, 0.16]) * (0.75 + 0.25 * ndl[..., None]))
    add("ink", np.array([0.03, 0.03, 0.03]) + env * 0.03)
    add("cream", np.array([0.86, 0.83, 0.74]) * (0.6 + 0.4 * ndl[..., None]) + env * 0.04)
    return out

def ao(h, sigma, k):
    b = gaussian_filter(h, sigma)
    return np.clip(1 - np.clip(b - h, 0, None) * k, 0.35, 1)

def to_img(rgb, alpha, size):
    c = tonemap(rgb)
    a = np.clip(alpha, 0, 1)
    arr = np.dstack([c, a]) * 255
    im = Image.fromarray(arr.astype(np.uint8), "RGBA")
    return im.resize((size, size) if isinstance(size, int) else size, Image.LANCZOS)

def text_mask(n, items):
    """items: list of (text, fontname, px, x, y, angle_deg, anchor). Returns float mask n x n."""
    im = Image.new("L", (n, n), 0)
    for (t, f, px, x, y, ang, anchor) in items:
        fnt = font(f, px)
        l, tp, rr, bb = fnt.getbbox(t)
        w, hh = rr - l + 8, bb - tp + 8
        tile = Image.new("L", (int(w), int(hh)), 0)
        ImageDraw.Draw(tile).text((4 - l, 4 - tp), t, font=fnt, fill=255)
        tile = tile.rotate(ang, resample=Image.BICUBIC, expand=True)
        im.paste(255, (int(x - tile.width / 2), int(y - tile.height / 2)), tile)
    return np.asarray(im).astype(np.float64) / 255

def save(im, name, preview_bg=(40, 36, 33)):
    p = os.path.join(OUT, name)
    im.save(p, optimize=True)
    bg = Image.new("RGBA", im.size, preview_bg + (255,))
    bg.alpha_composite(im)
    bg.convert("RGB").save(os.path.join(PREVIEW, name.replace(".png", ".jpg")), quality=90)
    print("  ", name, im.size)

def knurl(theta, count, sharp=0.6):
    s = np.abs(np.sin(theta * count / 2))
    return 1 - s ** sharp

def lathe_noise(rad, seed, amp):
    rng = np.random.default_rng(seed)
    k = rng.normal(0, 1, int(rad.max()) + 4)
    k = gaussian_filter(k, 0.7)
    return k[np.clip(rad.astype(int), 0, len(k) - 1)] * amp

# ------------------------------------------------------------------ leather
def leather_height(n, cells, seed):
    rng = np.random.default_rng(seed)
    pts = rng.uniform(0, n, (cells, 2))
    tree = cKDTree(pts, boxsize=n)
    y, x = np.mgrid[0:n, 0:n] + 0.5
    q = np.dstack([x, y]).reshape(-1, 2)
    d, _ = tree.query(q, k=2)
    f1 = d[:, 0].reshape(n, n); f2 = d[:, 1].reshape(n, n)
    edge = f2 - f1
    cell = np.sqrt(n * n / cells)
    size = rng.uniform(0.75, 1.25, cells)
    pebble = np.clip(edge / (0.55 * cell), 0, 1) ** 0.45
    pebble = gaussian_filter(pebble, 1.3, mode="wrap")
    fine = gaussian_filter(rng.normal(0, 1, (n, n)), 0.9, mode="wrap") * 0.05
    big = gaussian_filter(rng.normal(0, 1, (n, n)), n / 12, mode="wrap")
    big = big / (np.abs(big).max() + 1e-9) * 0.10
    return pebble + fine + big, gaussian_filter(edge / cell, 1.0, mode="wrap")

def make_leather():
    n = 768                     # 256 pt tile at 3x
    h, edge = leather_height(n, 5200, 11)
    hy, hx = np.gradient(h * 9.0)
    # periodic gradient fix
    hx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 4.5
    hy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 4.5
    nrm = np.dstack([-hx, hy, np.ones_like(h)]); nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    L = np.array([-0.35, 0.55, 0.76]); L /= np.linalg.norm(L)
    ndl = np.clip((nrm * L).sum(-1), 0, 1)
    H = (L + np.array([0, 0, 1])); H /= np.linalg.norm(H)
    spec = np.clip((nrm * H).sum(-1), 0, 1) ** 26
    crease = np.clip(edge / 0.16, 0, 1) ** 0.8
    occl = 0.62 + 0.38 * crease
    themes = {
        "black": (np.array([0.030, 0.029, 0.027]), 0.09),
        "tan": (np.array([0.36, 0.19, 0.085]), 0.07),
        "olive": (np.array([0.150, 0.155, 0.085]), 0.08),
    }
    for name, (alb, sp) in themes.items():
        rng = np.random.default_rng(3)
        mott = gaussian_filter(rng.normal(0, 1, (n, n)), 18, mode="wrap")
        mott = 1 + 0.10 * mott / (np.abs(mott).max() + 1e-9)
        c = alb * (0.30 + 0.95 * ndl[..., None]) * occl[..., None] * mott[..., None] + sp * spec[..., None] + 0.004
        img = np.clip(c / (1 + 0.1 * c), 0, 1) ** (1 / 2.2)
        im = Image.fromarray((img * 255).astype(np.uint8), "RGB")
        im.save(os.path.join(OUT, f"leather_{name}.jpg"), quality=88)
        im.resize((384, 384)).save(os.path.join(PREVIEW, f"leather_{name}.jpg"), quality=88)
        print("   leather", name)

# ------------------------------------------------------------------ shutter-speed dial (rotating face)
SPEEDS = ["1", "2", "4", "8", "15", "30", "60", "125", "250", "500", "1000"]
SPEED_STEP_DEG = 27.0   # angle between detents on the dial (must match RetroGeometry.speedStep)

def make_speed_dial():
    out = 480; n = out * SS
    x, y = grid(n); rad = np.hypot(x, y); th = np.arctan2(y, x)
    R = n / 2 - 2 * SS
    rn = rad / R
    # profile: knurled skirt 0.86..1, flat engraved deck 0.36..0.86, raised centre cap 0..0.34
    h = np.zeros_like(rad)
    skirt = (rn > 0.86) & (rn <= 1.0)
    h += np.where(rn <= 1.0, 10.0, 0)
    roll = smooth(0.94, 1.0, rn)                       # rounded outer edge
    h -= roll * 9
    h += np.where(skirt, knurl(th, 120, 1.0) * 4.0 * (1 - roll), 0)
    deck = (rn > 0.36) & (rn <= 0.86)
    h -= np.where(deck, 1.4, 0)
    h -= smooth(0.83, 0.86, rn) * 0 + np.where((rn > 0.845) & (rn < 0.865), 0.8, 0)   # groove before skirt
    cap = rn <= 0.36
    h += np.where(cap, 3.0 - 2.4 * smooth(0.30, 0.36, rn), 0)
    h += np.where(rn < 0.86, lathe_noise(rad, 5, 0.05), 0)
    # numerals around the deck; index 0 ("1") at the top, increasing clockwise
    items = []
    for i, s in enumerate(SPEEDS):
        a = math.radians(-90 + i * SPEED_STEP_DEG)
        rr = 0.655 * R
        fs = {1: 0.105, 2: 0.105, 3: 0.090, 4: 0.074}[len(s)]
        items.append((s, "BarlowCondensed-SemiBold", int(fs * n),
                      n / 2 + rr * math.cos(a), n / 2 + rr * math.sin(a), -math.degrees(a) - 90, "mm"))
    tm = text_mask(n, items)
    dots = np.zeros_like(rad)
    for i in range(len(SPEEDS)):
        a = math.radians(-90 + i * SPEED_STEP_DEG)
        px, py = 0.80 * R * math.cos(a), 0.80 * R * math.sin(a)
        dots = np.maximum(dots, smooth(0.016 * n, 0.011 * n, np.hypot(x - px, y - py)))
    red = np.zeros_like(rad)
    red_items = [i for i, s in enumerate(SPEEDS) if s == "125"]
    tm_red = text_mask(n, [items[i] for i in red_items])
    h -= (tm + dots) * 0.6
    alpha = smooth(R + 1.5 * SS, R - 1.0 * SS, rad)
    a_o = ao(h, 6 * SS, 0.10)
    mats = {"chrome": np.clip(1 - tm - dots, 0, 1) * (rn > 0) * 1.0,
            "ink": np.clip(tm - tm_red, 0, 1) + dots, "red": tm_red}
    rgb = shade(h, mats, axial=True, hscale=1.0) * a_o[..., None]
    save(to_img(rgb, alpha, out), "dial_speed.png")

# ------------------------------------------------------------------ ribbed black knob with chrome knurled rim (rotating)
def make_knob(name, out, rim_frac=0.16, ribs=True, dot=True):
    n = out * SS
    x, y = grid(n); rad = np.hypot(x, y); th = np.arctan2(y, x)
    R = n / 2 - 2 * SS; rn = rad / R
    rim = rn > 1 - rim_frac
    roll = smooth(0.95, 1.0, rn)
    h = np.where(rn <= 1, 9.0, 0) - roll * 8
    h += np.where(rim, knurl(th, 72, 1.0) * 4.0 * (1 - roll), 0)
    inner = rn <= 1 - rim_frac
    step = smooth(1 - rim_frac - 0.02, 1 - rim_frac, rn)
    h -= np.where(inner, 1.8 * (1 - step), 0)
    if ribs:
        grooves = (np.sin(rn * 2 * math.pi * 11) * 0.5 + 0.5) ** 3
        h -= np.where(inner, grooves * 0.45, 0)
        h += np.where(rn < 0.18, 1.0 * (1 - smooth(0.12, 0.18, rn)), 0)
    pointer = np.zeros_like(rad)
    if dot:
        px, py = 0, -(1 - rim_frac - 0.10) * R
        pointer = smooth(0.034 * n, 0.026 * n, np.hypot(x - px, y - py))
    alpha = smooth(R + 1.5 * SS, R - 1.0 * SS, rad)
    a_o = ao(h, 5 * SS, 0.12)
    inner_m = np.clip(inner * 1.0 - pointer, 0, 1)
    mats = {"chrome": rim * 1.0 * (rn <= 1), "blackgloss": inner_m, "white": pointer * inner}
    rgb = shade(h, mats, axial=True) * a_o[..., None]
    save(to_img(rgb, alpha, out), name)

# ------------------------------------------------------------------ static chrome ring (filter ring / shutter collar)
def make_ring(name, out, inner_frac, label=None, knurled=False, teeth=110):
    n = out * SS
    x, y = grid(n); rad = np.hypot(x, y); th = np.arctan2(y, x)
    R = n / 2 - 6 * SS; rn = rad / R
    ring = (rn <= 1) & (rn >= inner_frac)
    prof = np.sin(np.clip((rn - inner_frac) / (1 - inner_frac), 0, 1) * math.pi)  # torus-ish
    h = np.where(ring, 6 + 4 * prof, 0)
    if knurled:
        h += np.where(ring, knurl(th, teeth, 1.0) * 3.0 * prof, 0)
    tm = np.zeros_like(rad)
    if label:
        items = []
        txt = label
        fnt_px = int(0.082 * n)
        rr = (inner_frac + 1) / 2 * R
        span = 0.058 * len(txt) * 1.9  # radians spread
        for i, ch in enumerate(txt):
            a = -math.pi / 2 - span / 2 + span * (i + 0.5) / len(txt)
            items.append((ch, "BarlowCondensed-Bold", fnt_px, n / 2 + rr * math.cos(a), n / 2 + rr * math.sin(a),
                          -math.degrees(a) - 90, "mm"))
        tm = text_mask(n, items)
        h -= tm * 1.0
    alpha = smooth(R + 1.5 * SS, R - 1.0 * SS, rad) * smooth(inner_frac * R - 1.5 * SS, inner_frac * R + 1.0 * SS, rad)
    a_o = ao(h, 4 * SS, 0.12)
    mats = {"chrome": np.clip(ring * 1.0 - tm, 0, 1), "ink": tm}
    rgb = shade(h, mats, axial=False, hscale=1.4) * a_o[..., None]
    # contact shadow on the leather (outside) baked in
    sh = gaussian_filter((rn <= 1.0) * 1.0, 5 * SS)
    sh = np.roll(sh, 4 * SS, axis=0) * 0.55 * (1 - alpha)
    rgb_all = rgb * alpha[..., None]
    a_all = alpha + sh
    rgb_all = rgb_all / np.maximum(a_all, 1e-6)[..., None]
    save(to_img(rgb_all, a_all, out), name)

# ------------------------------------------------------------------ domed chrome shutter button (static)
def make_shutter_cap(out=240):
    n = out * SS
    x, y = grid(n); rad = np.hypot(x, y)
    R = n / 2 - 3 * SS; rn = rad / R
    dome = np.sqrt(np.clip(1 - rn ** 2, 0, 1))
    h = np.where(rn <= 1, 14 * dome ** 0.6, 0) + np.where(rn < 0.62, 2.5 * (1 - smooth(0.55, 0.62, rn)), 0)
    h += np.where(rn < 0.62, lathe_noise(rad, 9, 0.06), 0)
    h -= np.where((rn > 0.60) & (rn < 0.66), 0.8, 0)
    alpha = smooth(R + 1.5 * SS, R - 1.0 * SS, rad)
    mats = {"chrome": (rn <= 1) * 1.0}
    rgb = shade(h, mats, axial=False, hscale=1.2) * ao(h, 4 * SS, 0.08)[..., None]
    save(to_img(rgb, alpha, out), "shutter_cap.png")
    # red record inlay ring variant (video mode)
    ringm = ((rn > 0.66) & (rn < 0.78)) * 1.0
    ringm = gaussian_filter(ringm, 1.2)
    mats2 = {"chrome": np.clip((rn <= 1) - ringm, 0, 1), "red": ringm}
    rgb2 = shade(h, mats2, axial=False, hscale=1.2) * ao(h, 4 * SS, 0.08)[..., None]
    save(to_img(rgb2, alpha, out), "shutter_cap_rec.png")

# ------------------------------------------------------------------ film-advance lever arm (pivot at left-centre)
def make_lever():
    W, H = 330, 120
    w, hgt = W * SS, H * SS
    y, x = np.mgrid[0:hgt, 0:w].astype(np.float64)
    cy = hgt / 2; px = 60 * SS
    # arm: tapered bar from pivot to tip, rounded; tip: knurled cylinder grip
    t = np.clip((x - px) / (w - px - 60 * SS), 0, 1)
    halfw = (22 - 10 * t) * SS
    dy = np.abs(y - cy)
    arm = (x >= px) & (x <= w - 58 * SS) & (dy <= halfw)
    hub = np.hypot(x - px, y - cy) <= 40 * SS
    tipx0 = w - 76 * SS; tipx1 = w - 8 * SS
    tip = (x >= tipx0) & (x <= tipx1) & (dy <= 21 * SS)
    shape = (arm | hub | tip) * 1.0
    # heights
    h = np.zeros_like(x)
    h += np.where(arm, 4 + 3 * np.sqrt(np.clip(1 - (dy / np.maximum(halfw, 1)) ** 2, 0, 1)), 0)
    h = np.maximum(h, np.where(hub, 6 + 2 * np.sqrt(np.clip(1 - (np.hypot(x - px, y - cy) / (40 * SS)) ** 2, 0, 1)), 0))
    cyl = np.sqrt(np.clip(1 - (dy / (21 * SS)) ** 2, 0, 1))
    kn = (np.abs(np.sin((x - tipx0) / (2.2 * SS))) ** 0.7)
    h = np.maximum(h, np.where(tip, 6 + 9 * cyl + kn * 0.9 * cyl, 0))
    h = gaussian_filter(h, 1.2 * SS)
    alpha = gaussian_filter(shape, 0.8 * SS)
    mats = {"chrome": shape}
    rgb = shade(h, mats, axial=False, hscale=1.3) * ao(h, 4 * SS, 0.06)[..., None]
    c = tonemap(rgb)
    arr = np.dstack([c, np.clip(alpha, 0, 1)]) * 255
    im = Image.fromarray(arr.astype(np.uint8), "RGBA").resize((W, H), Image.LANCZOS)
    save(im, "lever_arm.png")

# ------------------------------------------------------------------ frame counter bezel (static, window hole)
def make_counter():
    out = 260; n = out * SS
    x, y = grid(n); rad = np.hypot(x, y)
    R = n / 2 - 6 * SS; rn = rad / R
    # window: rounded rect 0.50 x 0.42 of the diameter
    ww, wh, cr = 0.40 * R, 0.33 * R, 0.08 * R
    qx = np.clip(np.abs(x) - (ww - cr), 0, None); qy = np.clip(np.abs(y) - (wh - cr), 0, None)
    dwin = np.hypot(qx, qy) - cr
    win = dwin < 0
    prof = np.where(rn <= 1, np.sin(np.clip(rn, 0, 1) * math.pi * 0.5 + 0.6), 0)
    h = np.where(rn <= 1, 8 + 5 * np.cos(np.clip(rn, 0, 1) * math.pi * 0.5), 0)
    h -= np.where(rn > 0.9, smooth(0.9, 1.0, rn) * 6, 0)
    h += np.where((rn > 0.78) & (rn < 0.9), 1.2, 0)
    h -= smooth(6 * SS, 0, dwin) * 4    # bevel into the window
    h += lathe_noise(rad, 21, 0.05) * (rn < 0.78)
    alpha = smooth(R + 1.5 * SS, R - 1.0 * SS, rad) * smooth(-1.0 * SS, 1.5 * SS, dwin)
    mats = {"chrome": (rn <= 1) * 1.0}
    rgb = shade(h, mats, axial=False, hscale=1.0) * ao(h, 5 * SS, 0.08)[..., None]
    sh = np.roll(gaussian_filter((rn <= 1.0) * 1.0, 6 * SS), 5 * SS, axis=0) * 0.6 * (1 - smooth(R + 1.5 * SS, R - 1.0 * SS, rad))
    a_all = alpha + sh
    rgb = rgb * alpha[..., None] / np.maximum(a_all, 1e-6)[..., None]
    save(to_img(rgb, a_all, out), "counter_bezel.png")

# ------------------------------------------------------------------ light meter (frame + amber face)
def rounded_rect_sd(x, y, hw, hh, r):
    qx = np.clip(np.abs(x) - (hw - r), 0, None); qy = np.clip(np.abs(y) - (hh - r), 0, None)
    inside = np.minimum(np.maximum(np.abs(x) - (hw - r), np.abs(y) - (hh - r)), 0)
    return np.hypot(qx, qy) + inside - r

def make_meter():
    W, H = 420, 210
    w, h_ = W * SS, H * SS
    y, x = np.mgrid[0:h_, 0:w].astype(np.float64)
    x -= (w - 1) / 2; y -= (h_ - 1) / 2
    outer = rounded_rect_sd(x, y, w / 2 - 6 * SS, h_ / 2 - 6 * SS, 26 * SS)
    inner = rounded_rect_sd(x, y, w / 2 - 26 * SS, h_ / 2 - 24 * SS, 14 * SS)
    d_in = np.clip(-outer, 0, None)
    h = np.where(outer < 0, 7 + 4 * np.sin(np.clip(d_in / (20 * SS), 0, 1) * math.pi * 0.5), 0)
    h -= smooth(5 * SS, 0, inner) * 5
    alpha = smooth(1.5 * SS, -1.0 * SS, outer) * smooth(-1.0 * SS, 1.5 * SS, inner)
    rgb = shade(h, {"chrome": (outer < 0) * 1.0}, hscale=1.2) * ao(h, 5 * SS, 0.08)[..., None]
    sh = np.roll(gaussian_filter((outer < 0) * 1.0, 6 * SS), 5 * SS, axis=0) * 0.6 * (1 - smooth(1.5 * SS, -1.0 * SS, outer))
    a_all = alpha + sh
    rgb = rgb * alpha[..., None] / np.maximum(a_all, 1e-6)[..., None]
    im = Image.fromarray((np.dstack([tonemap(rgb), np.clip(a_all, 0, 1)]) * 255).astype(np.uint8), "RGBA").resize((W, H), Image.LANCZOS)
    save(im, "meter_frame.png")
    # face: warm backlit amber with printed scale; pivot at bottom centre (FW/2, FH*0.95)
    FW, FH = 380 * SS, 172 * SS
    fy, fx = np.mgrid[0:FH, 0:FW].astype(np.float64)
    pivx, pivy = FW / 2, FH * 0.98
    rr = np.hypot(fx - pivx, fy - pivy)
    glow = np.exp(-((fx - FW / 2) / (FW * 0.55)) ** 2 - ((fy - FH * 0.45) / (FH * 0.9)) ** 2)
    base = np.array([0.55, 0.26, 0.05]) * (0.35 + 0.85 * glow[..., None])
    face = Image.new("L", (FW, FH), 0)
    d = ImageDraw.Draw(face)
    R1 = FH * 0.80
    import math as m
    for k in range(-24, 25):
        a = m.radians(k * 2.2)
        L = 0.11 * FH if k % 6 == 0 else (0.07 * FH if k % 3 == 0 else 0.045 * FH)
        x0 = pivx + R1 * m.sin(a); y0 = pivy - R1 * m.cos(a)
        x1 = pivx + (R1 - L) * m.sin(a); y1 = pivy - (R1 - L) * m.cos(a)
        d.line([(x0, y0), (x1, y1)], fill=255, width=int(2.2 * SS if k % 6 == 0 else 1.5 * SS))
    d.arc([pivx - R1, pivy - R1, pivx + R1, pivy + R1], 270 - 53, 270 + 53, fill=255, width=int(2 * SS))
    fnt = font("BarlowCondensed-SemiBold", int(0.15 * FH))
    for k, lab in zip([-24, -12, 0, 12, 24], ["2.8", "4", "5.6", "8", "11"]):
        a = m.radians(k * 2.2); r2 = R1 + 0.13 * FH
        d.text((pivx + r2 * m.sin(a), pivy - r2 * m.cos(a)), lab, font=fnt, fill=255, anchor="mm")
    fnt2 = font("BarlowCondensed-Bold", int(0.13 * FH))
    d.text((pivx - R1 * 0.55, pivy - R1 * 0.32), "−", font=fnt2, fill=255, anchor="mm")
    d.text((pivx + R1 * 0.55, pivy - R1 * 0.32), "+", font=fnt2, fill=255, anchor="mm")
    pm = np.asarray(face).astype(np.float64) / 255
    ink = np.array([0.10, 0.045, 0.01])
    col = base * (1 - pm[..., None] * 0.85) + ink * pm[..., None] * 0.15
    vign = 1 - 0.55 * smooth(0.3, 1.0, np.hypot((fx - FW / 2) / (FW / 2), (fy - FH / 2) / (FH / 2)))
    col = col * vign[..., None]
    c = np.clip(col / (1 + 0.1 * col), 0, 1) ** (1 / 2.2)
    im = Image.fromarray((c * 255).astype(np.uint8), "RGB").resize((380, 172), Image.LANCZOS)
    im.save(os.path.join(OUT, "meter_face.png"), optimize=True)
    im.save(os.path.join(PREVIEW, "meter_face.jpg"))
    print("   meter_face.png")

# ------------------------------------------------------------------ AUTO/MAN toggle plate + bat
def make_toggle():
    W, H = 120, 240
    w, h_ = W * SS, H * SS
    y, x = np.mgrid[0:h_, 0:w].astype(np.float64)
    x -= (w - 1) / 2; y -= (h_ - 1) / 2
    outer = rounded_rect_sd(x, y, w / 2 - 6 * SS, h_ / 2 - 6 * SS, 18 * SS)
    slot = rounded_rect_sd(x, y, 13 * SS, 46 * SS, 12 * SS)
    d_in = np.clip(-outer, 0, None)
    h = np.where(outer < 0, 5 + 3 * np.sin(np.clip(d_in / (12 * SS), 0, 1) * math.pi * 0.5), 0)
    h -= smooth(4 * SS, -2 * SS, slot) * 6
    alpha = smooth(1.5 * SS, -1.0 * SS, outer)
    slot_m = smooth(1.0 * SS, -1.0 * SS, slot)
    rgb = shade(h, {"chrome": np.clip((outer < 0) * 1.0 - slot_m, 0, 1), "black": slot_m}, hscale=1.1) * ao(h, 4 * SS, 0.15)[..., None]
    sh = np.roll(gaussian_filter((outer < 0) * 1.0, 5 * SS), 4 * SS, axis=0) * 0.6 * (1 - alpha)
    a_all = alpha + sh
    rgb = rgb * alpha[..., None] / np.maximum(a_all, 1e-6)[..., None]
    im = Image.fromarray((np.dstack([tonemap(rgb), np.clip(a_all, 0, 1)]) * 255).astype(np.uint8), "RGBA").resize((W, H), Image.LANCZOS)
    save(im, "toggle_plate.png")
    # bat: knurled chrome block seen from above
    BW, BH = 84, 66
    bw, bh = BW * SS, BH * SS
    y, x = np.mgrid[0:bh, 0:bw].astype(np.float64)
    x -= (bw - 1) / 2; y -= (bh - 1) / 2
    o = rounded_rect_sd(x, y, bw / 2 - 4 * SS, bh / 2 - 4 * SS, 10 * SS)
    din = np.clip(-o, 0, None)
    hh = np.where(o < 0, 6 + 4 * np.sin(np.clip(din / (10 * SS), 0, 1) * math.pi * 0.5), 0)
    hh += np.where(o < -8 * SS, (np.abs(np.sin(y / (2.4 * SS))) ** 0.7) * 0.9, 0)
    a = smooth(1.5 * SS, -1.0 * SS, o)
    rgb = shade(hh, {"chrome": (o < 0) * 1.0}, hscale=1.2)
    im = Image.fromarray((np.dstack([tonemap(rgb), a]) * 255).astype(np.uint8), "RGBA").resize((BW, BH), Image.LANCZOS)
    save(im, "toggle_bat.png")

# ------------------------------------------------------------------ small chrome push button (flash / RAW / menu / DOF)
def make_small_button():
    out = 132; n = out * SS
    x, y = grid(n); rad = np.hypot(x, y)
    R = n / 2 - 6 * SS; rn = rad / R
    h = np.where(rn <= 1, 7 + 3 * np.cos(np.clip(rn, 0, 1) * math.pi / 2), 0)
    h -= np.where((rn > 0.70) & (rn < 0.78), 2.2, 0)
    h += np.where(rn < 0.70, 1.5 * np.sqrt(np.clip(1 - (rn / 0.7) ** 2, 0, 1)), 0)
    h += np.where(rn < 0.7, lathe_noise(rad, 31, 0.05), 0)
    alpha = smooth(R + 1.5 * SS, R - 1.0 * SS, rad)
    rgb = shade(h, {"chrome": (rn <= 1) * 1.0}, hscale=1.0) * ao(h, 3 * SS, 0.1)[..., None]
    sh = np.roll(gaussian_filter((rn <= 1.0) * 1.0, 4 * SS), 3 * SS, axis=0) * 0.6 * (1 - alpha)
    a_all = alpha + sh
    rgb = rgb * alpha[..., None] / np.maximum(a_all, 1e-6)[..., None]
    save(to_img(rgb, a_all, out), "button_small.png")

# ------------------------------------------------------------------ soft round contact shadow (for rotating parts)
def make_shadow():
    out = 200; n = out
    x, y = grid(n); rad = np.hypot(x, y)
    a = gaussian_filter(((rad / (n * 0.40)) <= 1) * 1.0, n * 0.04)
    im = Image.fromarray((np.dstack([np.zeros((n, n, 3)), a * 0.75]) * 255).astype(np.uint8), "RGBA")
    im.save(os.path.join(OUT, "shadow_round.png"))
    print("   shadow_round.png")

# ------------------------------------------------------------------ app icon (generated photo, full-bleed crop)
def make_icon():
    src = "/workspace/work/lahza/art/lahza_icon_retro.png"
    ASSETS = os.path.join(ROOT, "app", "Lahza", "Assets.xcassets")
    im = Image.open(src).convert("RGB")
    w = im.width; cut = int(w * 0.055)
    im = im.crop((cut, cut, w - cut, w - cut)).resize((1024, 1024), Image.LANCZOS)
    im.save(os.path.join(ASSETS, "AppIcon.appiconset", "icon_1024.png"))
    im.resize((512, 512), Image.LANCZOS).save(os.path.join(ASSETS, "LahzaMark.imageset", "mark.png"))
    im.resize((256, 256)).save(os.path.join(PREVIEW, "icon.jpg"))
    print("   icon")


# ------------------------------------------------------------------ sounds (vintage camera mechanics)
import wave
SR = 48000
SND = os.path.join(ROOT, "app", "Shared", "Resources", "Sounds")
srng = np.random.default_rng(19)

def senv(n, attack, decay):
    t = np.arange(n) / SR
    e = np.exp(-t / decay)
    a = int(attack * SR)
    if a > 0:
        e[:a] *= np.linspace(0, 1, a)
    return e

def modal(freqs, decays, amps, dur, attack=0.0003, jitter=0.0):
    n = int(dur * SR); t = np.arange(n) / SR; out = np.zeros(n)
    for f, d, a in zip(freqs, decays, amps):
        f = f * (1 + jitter * srng.uniform(-1, 1))
        out += a * np.sin(2 * np.pi * f * t + srng.uniform(0, 6.28)) * np.exp(-t / d)
    k = max(1, int(attack * SR)); out[:k] *= np.linspace(0, 1, k)
    return out

def burst(dur, decay, hp=2000, lp=12000, attack=0.0002):
    n = int(dur * SR)
    x = srng.normal(0, 1, n) * senv(n, attack, decay)
    X = np.fft.rfft(x); f = np.fft.rfftfreq(n, 1 / SR)
    X[(f < hp) | (f > lp)] *= 0.03
    return np.fft.irfft(X, n)

def thump(freq, dur, decay, drop=0.6):
    n = int(dur * SR); t = np.arange(n) / SR
    f = freq * (1 + drop * np.exp(-t / 0.004))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * senv(n, 0.0004, decay)

def swish(dur, f0, f1, decay=None):
    n = int(dur * SR)
    x = srng.normal(0, 1, n)
    X = np.fft.rfft(x); f = np.fft.rfftfreq(n, 1 / SR)
    fc = (f0 + f1) / 2
    X *= np.exp(-((f - fc) / (abs(f1 - f0) + 500)) ** 2)
    y = np.fft.irfft(X, n)
    e = np.sin(np.linspace(0, np.pi, n)) ** 1.5
    return y * e

def place(total, parts):
    out = np.zeros(int(total * SR))
    for at, sig, gain in parts:
        i = int(at * SR); j = min(len(out), i + len(sig))
        if j > i:
            out[i:j] += sig[: j - i] * gain
    return out

def room(x, amt=0.12):
    # tiny body resonance: a few short comb reflections, like a metal camera body
    y = x.copy()
    for d, g in [(0.0011, 0.45), (0.0023, 0.3), (0.0037, 0.2), (0.0061, 0.12)]:
        k = int(d * SR); y[k:] += x[:-k] * g * amt / 0.12
    return y

def wav(name, x, peak_db=-3.0):
    x = room(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * (10 ** (peak_db / 20))
    fd = int(0.003 * SR); x[-fd:] *= np.linspace(1, 0, fd)
    with wave.open(os.path.join(SND, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((x * 32767).astype("<i2").tobytes())

def pawl(gain=1.0, pitch=1.0):
    return place(0.03, [(0, burst(0.006, 0.0007, 3500 * pitch, 15000), 0.9 * gain),
                        (0, modal([4200 * pitch, 6900 * pitch], [0.004, 0.003], [0.5, 0.3], 0.02), 0.6 * gain),
                        (0, thump(330 * pitch, 0.015, 0.003), 0.35 * gain)])

def make_sounds():
    os.makedirs(SND, exist_ok=True)
    for f in os.listdir(SND):
        if f.endswith(".wav"): os.remove(os.path.join(SND, f))
    # shutter-speed dial: crisp spring-ball detent in a chrome dial
    wav("speed_click", place(0.05, [(0, burst(0.007, 0.0009, 3000, 15000), 0.9),
        (0, modal([3700, 6100, 8800], [0.006, 0.004, 0.003], [0.5, 0.35, 0.2], 0.04), 1.0),
        (0, thump(260, 0.02, 0.004), 0.5)]), -4)
    # focus knob: damped, greased helicoid
    wav("focus_tick", place(0.04, [(0, burst(0.006, 0.0012, 900, 6000), 0.7),
        (0, modal([1450, 2600], [0.004, 0.003], [0.4, 0.2], 0.03), 0.6),
        (0, thump(170, 0.025, 0.006), 0.8)]), -9)
    # filter/film ring: firmer click with a short ring of the filter barrel
    wav("filter_click", place(0.09, [(0, burst(0.008, 0.001, 2500, 13000), 0.9),
        (0, modal([2300, 3950, 5600], [0.02, 0.012, 0.007], [0.45, 0.3, 0.15], 0.08), 0.9),
        (0, thump(200, 0.03, 0.006), 0.7)]), -4)
    # SET knob (ASA / TEMP / EV): small notched click
    wav("set_click", place(0.04, [(0, burst(0.006, 0.0008, 2800, 14000), 0.8),
        (0, modal([3100, 5200], [0.005, 0.003], [0.45, 0.25], 0.03), 0.9)]), -6)
    # lens barrel: heavier detent, brass on brass
    wav("lens_clunk", place(0.13, [(0, burst(0.009, 0.0012, 1600, 9000), 0.6),
        (0, modal([2100, 3500], [0.007, 0.005], [0.4, 0.2], 0.03), 0.7),
        (0.03, thump(115, 0.08, 0.016), 1.0),
        (0.03, modal([880, 1650, 2470], [0.03, 0.02, 0.012], [0.5, 0.3, 0.2], 0.09), 0.8),
        (0.03, burst(0.01, 0.0018, 700, 6000), 0.5)]), -3)
    # AUTO/MAN toggle: over-centre spring flip
    wav("toggle_flip", place(0.12, [(0, burst(0.004, 0.0015, 1200, 6000), 0.25),
        (0.018, burst(0.01, 0.0011, 2600, 15000), 1.0),
        (0.018, modal([2950, 5480, 7700], [0.03, 0.012, 0.008], [0.3, 0.25, 0.12], 0.09, jitter=0.002), 0.8),
        (0.018, thump(190, 0.04, 0.008), 0.8)]), -3)
    # film-advance: one ratchet pawl (played per step while dragging)
    wav("lever_ratchet", pawl(1.0, 1.0), -7)
    # film-advance full stroke (auto advance): fast run of pawls, end stop, then spring return
    parts = []
    t = 0.0
    for k in range(11):
        parts.append((t, pawl(0.75 + 0.25 * (k / 10), 1.0 + 0.02 * k), 1.0))
        t += 0.0125 + 0.0012 * k
    parts += [(t + 0.004, thump(140, 0.05, 0.012), 0.9), (t + 0.004, burst(0.008, 0.0015, 1500, 9000), 0.6),
              (t + 0.03, swish(0.07, 1500, 5000), 0.22),
              (t + 0.10, thump(210, 0.04, 0.008), 0.6), (t + 0.10, modal([2600, 4400], [0.015, 0.008], [0.3, 0.2], 0.05), 0.5)]
    wav("lever_wind", place(t + 0.17, parts), -3)
    # lever return to rest (after a manual stroke)
    wav("lever_return", place(0.1, [(0, swish(0.05, 1500, 4500), 0.25),
        (0.045, thump(210, 0.04, 0.008), 0.9), (0.045, modal([2600, 4400], [0.015, 0.008], [0.3, 0.2], 0.05), 0.6)]), -6)
    # frame counter: tiny dry tick of the numbered disc
    wav("counter_tick", place(0.03, [(0, burst(0.004, 0.0005, 4500, 16000), 0.8),
        (0, modal([5200, 8100], [0.003, 0.002], [0.4, 0.2], 0.02), 0.6)]), -12)
    # shutter half press: soft travel to the release point
    wav("shutter_down", place(0.05, [(0, burst(0.008, 0.0012, 1000, 6000), 0.5),
        (0, thump(230, 0.03, 0.006), 0.8), (0, modal([2700], [0.005], [0.3], 0.03), 0.5)]), -10)
    # shutter: mirror slap + first curtain, travel, second curtain, mirror return, body ring
    wav("shutter_fire", place(0.26, [
        (0, burst(0.012, 0.0013, 2000, 15000), 1.0),
        (0, thump(82, 0.14, 0.035, drop=0.9), 1.0),
        (0, modal([1350, 2900, 4700], [0.025, 0.014, 0.008], [0.45, 0.3, 0.2], 0.08), 0.7),
        (0.006, swish(0.035, 1800, 7000), 0.35),
        (0.042, burst(0.01, 0.0011, 2500, 14000), 0.9),
        (0.042, modal([1900, 3700], [0.02, 0.01], [0.4, 0.25], 0.06), 0.6),
        (0.075, thump(120, 0.09, 0.02), 0.8),
        (0.075, burst(0.012, 0.0018, 1200, 9000), 0.7),
        (0.075, modal([980, 2150, 3300], [0.05, 0.03, 0.015], [0.35, 0.25, 0.12], 0.15), 0.5)]), -1.5)
    # shutter blocked (film not advanced): dull stop
    wav("shutter_locked", place(0.08, [(0, thump(95, 0.07, 0.014), 1.0), (0, burst(0.01, 0.002, 300, 2500), 0.5)]), -7)
    # cine (video) record start / stop latches
    wav("rec_start", place(0.18, [(0, burst(0.01, 0.0014, 2000, 12000), 0.8), (0, thump(150, 0.05, 0.012), 0.7),
        (0.02, modal([1240, 2480], [0.05, 0.03], [0.4, 0.15], 0.12), 0.6), (0.06, swish(0.1, 300, 1400), 0.12)]), -5)
    wav("rec_stop", place(0.16, [(0, modal([930, 1860], [0.05, 0.03], [0.4, 0.15], 0.12), 0.6),
        (0.05, burst(0.01, 0.0014, 2000, 12000), 0.7), (0.05, thump(130, 0.05, 0.012), 0.7)]), -5)
    # PHOTO/CINE slide switch
    wav("switch_slide", place(0.12, [(0, swish(0.07, 900, 5000), 0.35),
        (0.07, burst(0.01, 0.0012, 2500, 13000), 1.0), (0.07, modal([2750, 5300], [0.012, 0.006], [0.4, 0.2], 0.04), 0.7)]), -6)
    # depth-of-field lever: push, aperture blades rustle, release
    wav("dof_lever", place(0.16, [(0, burst(0.008, 0.0012, 2200, 12000), 0.8),
        (0.01, swish(0.06, 4000, 9000), 0.3), (0.07, burst(0.006, 0.001, 2500, 13000), 0.6),
        (0.07, modal([3300, 5100], [0.01, 0.006], [0.3, 0.2], 0.04), 0.5)]), -6)
    # small chrome push button (flash / RAW / macro / menu)
    wav("button_click", place(0.05, [(0, burst(0.006, 0.0008, 2500, 14000), 0.8),
        (0, modal([2900, 4800], [0.006, 0.004], [0.4, 0.2], 0.03), 0.7), (0, thump(240, 0.02, 0.004), 0.5)]), -8)
    # leather colourway swap: cover slides, seats
    wav("theme_swap", place(0.22, [(0, swish(0.12, 400, 3000), 0.4),
        (0.12, thump(105, 0.08, 0.02), 0.9), (0.12, modal([1150, 2250, 3700], [0.04, 0.02, 0.01], [0.4, 0.25, 0.15], 0.09), 0.6)]), -4)
    # end stop of a dial
    wav("end_stop", place(0.08, [(0, thump(88, 0.07, 0.015), 1.0), (0, burst(0.01, 0.002, 300, 3000), 0.5)]), -6)
    print("   sounds", sorted(os.listdir(SND)))

# ------------------------------------------------------------------ look swatches (fallback thumbnails for the looks picker)
LOOK_IDS = ["natural", "baghdad_dusk", "desert_gold", "tigris_night", "silver60", "souq_brass", "palm_grove", "basra_haze"]

def apply_lut(img, lut, dim=33):
    a = np.asarray(img).astype(np.float64) / 255
    p = np.clip(a, 0, 1) * (dim - 1)
    i0 = np.floor(p).astype(int); i1 = np.minimum(i0 + 1, dim - 1); f = p - i0
    out = np.zeros_like(a)
    for dr in (0, 1):
        for dg in (0, 1):
            for db in (0, 1):
                ir = i1[..., 0] if dr else i0[..., 0]; ig = i1[..., 1] if dg else i0[..., 1]; ib = i1[..., 2] if db else i0[..., 2]
                w = (f[..., 0] if dr else 1 - f[..., 0]) * (f[..., 1] if dg else 1 - f[..., 1]) * (f[..., 2] if db else 1 - f[..., 2])
                out += lut[ib, ig, ir][..., :3] * w[..., None]
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8))

def make_swatches():
    src = Image.open(os.path.join(ROOT, "app", "Shared", "Resources", "demo_scene.jpg")).convert("RGB")
    w, h = src.size
    cw = int(min(w, h * 0.75)); ch = int(cw / 0.75)
    x0 = (w - cw) // 2; y0 = (h - ch) // 2
    base = src.crop((x0, y0, x0 + cw, y0 + ch)).resize((270, 360), Image.LANCZOS)
    for lid in LOOK_IDS:
        raw = np.fromfile(os.path.join(ROOT, "app", "Shared", "Resources", "Looks", lid + ".lut"), dtype="<f4")
        lut = raw.reshape(33, 33, 33, 4)
        apply_lut(base, lut).save(os.path.join(OUT, f"look_{lid}.jpg"), quality=84)
    print("   swatches")

if __name__ == "__main__":
    import sys
    only = sys.argv[1:]
    jobs = {
        "leather": make_leather, "dial": make_speed_dial,
        "knobs": lambda: (make_knob("knob_ribbed.png", 270), make_knob("knob_filter.png", 330, rim_frac=0.13)),
        "rings": lambda: (make_ring("ring_filter.png", 470, 0.70, label="FILTER · FILM"),
                          make_ring("collar_shutter.png", 330, 0.66, knurled=True, teeth=96)),
        "cap": make_shutter_cap, "lever": make_lever, "counter": make_counter, "meter": make_meter,
        "toggle": make_toggle, "button": make_small_button, "shadow": make_shadow, "icon": make_icon, "sounds": make_sounds, "swatches": make_swatches,
    }
    for k, f in jobs.items():
        if not only or k in only:
            print(k); f()
