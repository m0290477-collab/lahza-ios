# Lahza asset generator (original work, 2026-12-09).
# Writes: 3D LUTs (float32 RGBA, dim 33) for every look, synthesized mechanical sounds (WAV),
# brushed-metal plate textures per theme, a studio environment map, app icon + demo scene.
# Usage: python3 tools/make_assets.py  (run from repo root)
import json, os, struct, wave
import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "app", "Shared", "Resources")
ASSETS = os.path.join(ROOT, "app", "Lahza", "Assets.xcassets")
ART = "/workspace/work/lahza/art"
os.makedirs(os.path.join(RES, "Looks"), exist_ok=True)
os.makedirs(os.path.join(RES, "Sounds"), exist_ok=True)
os.makedirs(os.path.join(RES, "Textures"), exist_ok=True)

# ---------------------------------------------------------------- looks
DIM = 33

def lum(c):
    return 0.2126 * c[..., 0] + 0.7152 * c[..., 1] + 0.0722 * c[..., 2]

def sat(c, s):
    l = lum(c)[..., None]
    return l + (c - l) * s

def scurve(x, k):
    # smooth contrast around 0.5, k in [0,1)
    y = x + k * (x - 0.5) * (1 - np.abs(2 * x - 1)) * 2 * 0.5
    return y

def contrast(c, k, pivot=0.45):
    return pivot + (c - pivot) * (1 + k) - k * 0.0

def soft(x):
    # filmic shoulder for highlights + toe
    return np.clip(x, 0, None) / (1 + 0.18 * np.clip(x - 0.75, 0, None) * 4)

def fade(c, black, white=1.0):
    return black + c * (white - black)

def split(c, sh, hi, amount=1.0):
    l = np.clip(lum(c), 0, 1)[..., None]
    ws = (1 - l) ** 2
    wh = l ** 1.6
    return c + amount * (ws * np.array(sh) + wh * np.array(hi))

def hue_push(c, src, dst, width=0.6, strength=0.5):
    # move colors near `src` direction toward `dst` (both rgb unit-ish)
    src = np.array(src, float); dst = np.array(dst, float)
    l = lum(c)[..., None]
    chroma = c - l
    s = src - src.mean(); s /= (np.linalg.norm(s) + 1e-6)
    d = dst - dst.mean(); d /= (np.linalg.norm(d) + 1e-6)
    n = np.linalg.norm(chroma, axis=-1, keepdims=True) + 1e-6
    cosang = (chroma / n * s).sum(-1, keepdims=True)
    w = np.clip((cosang - (1 - width)) / width, 0, 1) * strength
    newchroma = chroma * (1 - w) + d * n * w
    return l + newchroma

def look_natural(c):
    c = soft(c)
    c = scurve(c, 0.10)
    return sat(c, 1.04)

def look_baghdad_dusk(c):
    c = soft(c)
    c = split(c, (-0.015, 0.004, 0.05), (0.07, 0.018, -0.045))
    c = hue_push(c, (0.4, 0.8, 0.2), (0.55, 0.6, 0.25), strength=0.35)  # greens -> olive
    c = scurve(c, 0.18)
    c = sat(c, 1.06)
    return fade(c, 0.03, 0.985)

def look_desert_gold(c):
    c = soft(c)
    c = c * np.array([1.07, 1.0, 0.84]) + np.array([0.01, 0.005, 0.0])
    c = split(c, (0.03, 0.02, 0.0), (0.03, 0.015, -0.03))
    c = hue_push(c, (1.0, 0.9, 0.1), (1.0, 0.75, 0.15), strength=0.4)
    l = lum(c)[..., None]
    c = sat(c, 0.92)
    c = scurve(c, 0.08)
    return fade(c, 0.045, 0.97)

def look_tigris_night(c):
    c = soft(c)
    c = c * np.array([0.95, 1.0, 1.08])
    c = split(c, (-0.03, 0.01, 0.06), (0.05, 0.02, -0.02))
    c = hue_push(c, (0.3, 0.9, 0.3), (0.2, 0.8, 0.75), strength=0.45)  # greens -> cyan
    c = scurve(c, 0.24)
    c = np.clip(c - 0.015, 0, None) * 1.015
    return sat(c, 0.96)

def look_silver60(c):
    g = 0.42 * c[..., 0] + 0.46 * c[..., 1] + 0.12 * c[..., 2]
    g = soft(g)
    g = scurve(g, 0.32)
    g = 0.018 + np.clip(g, 0, 1) * 0.975
    out = np.stack([g, g, g], -1)
    out = out + ((1 - g) ** 3)[..., None] * np.array([0.012, 0.006, -0.004]) + (g ** 3)[..., None] * np.array([-0.004, 0.0, 0.008])
    return out

def look_souq_brass(c):
    c = soft(c)
    c = hue_push(c, (0.2, 0.3, 1.0), (0.5, 0.5, 0.55), strength=0.55)  # tame blues
    c = c * np.array([1.05, 0.98, 0.86])
    c = split(c, (0.02, 0.0, -0.02), (0.06, 0.03, -0.03))
    c = scurve(c, 0.28)
    return sat(c, 1.02)

def look_palm_grove(c):
    c = soft(c)
    c = hue_push(c, (0.6, 0.9, 0.1), (0.2, 0.75, 0.25), strength=0.35)
    l = lum(c)[..., None]
    chroma = c - l
    green = np.clip(c[..., 1] - np.maximum(c[..., 0], c[..., 2]), 0, 1)[..., None]
    c = l + chroma * (1 + 1.3 * green)
    c = split(c, (0.0, 0.015, 0.01), (0.03, 0.02, -0.01))
    c = scurve(c, 0.12)
    return fade(c, 0.025, 0.99)

def look_basra_haze(c):
    c = soft(c)
    c = sat(c, 0.78)
    c = split(c, (0.02, 0.0, 0.045), (0.035, 0.03, 0.0))
    c = scurve(c, -0.10)
    return fade(c, 0.085, 0.965)

LOOKS = [
    ("natural", look_natural),
    ("baghdad_dusk", look_baghdad_dusk),
    ("desert_gold", look_desert_gold),
    ("tigris_night", look_tigris_night),
    ("silver60", look_silver60),
    ("souq_brass", look_souq_brass),
    ("palm_grove", look_palm_grove),
    ("basra_haze", look_basra_haze),
]

def build_lut(fn):
    a = np.linspace(0, 1, DIM)
    b, g, r = np.meshgrid(a, a, a, indexing="ij")  # r fastest
    c = np.stack([r, g, b], -1).astype(np.float64)
    out = np.clip(np.nan_to_num(fn(c.copy()), nan=0.0), 0, 1)
    rgba = np.concatenate([out, np.ones(out.shape[:-1] + (1,))], -1).astype(np.float32)
    return rgba  # shape (b,g,r,4)

def apply_lut_img(img, lut):
    x = np.asarray(img).astype(np.float64) / 255.0
    idx = np.clip(np.rint(x * (DIM - 1)).astype(int), 0, DIM - 1)
    out = lut[idx[..., 2], idx[..., 1], idx[..., 0], :3]
    return Image.fromarray((out * 255).astype(np.uint8))

def make_looks():
    sample = Image.open(os.path.join(ART, "lahza_demo_scene.png")).convert("RGB")
    sample.thumbnail((300, 400))
    tiles = []
    for name, fn in LOOKS:
        lut = build_lut(fn)
        with open(os.path.join(RES, "Looks", name + ".lut"), "wb") as f:
            f.write(lut.tobytes())
        tiles.append(apply_lut_img(sample, lut))
    w, h = tiles[0].size
    sheet = Image.new("RGB", (w * 4, h * 2), "black")
    for i, t in enumerate(tiles):
        sheet.paste(t, ((i % 4) * w, (i // 4) * h))
    sheet.save("/workspace/work/lahza/design/b1/looks_sheet.jpg", quality=88)
    print("looks ok", [n for n, _ in LOOKS])

# ---------------------------------------------------------------- sounds
SR = 48000
rng = np.random.default_rng(7)

def env(n, attack, decay):
    t = np.arange(n) / SR
    e = np.exp(-t / decay)
    a = int(attack * SR)
    if a > 0:
        e[:a] *= np.linspace(0, 1, a)
    return e

def modal(freqs, decays, amps, dur, attack=0.0004, jitter=0.0):
    n = int(dur * SR); t = np.arange(n) / SR; out = np.zeros(n)
    for f, d, a in zip(freqs, decays, amps):
        f = f * (1 + jitter * rng.uniform(-1, 1))
        out += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / d)
    a = int(attack * SR)
    out[:a] *= np.linspace(0, 1, a)
    return out

def noise_burst(dur, decay, hp=2000, lp=12000):
    n = int(dur * SR)
    x = rng.normal(0, 1, n) * env(n, 0.0002, decay)
    X = np.fft.rfft(x); f = np.fft.rfftfreq(n, 1 / SR)
    X[(f < hp) | (f > lp)] *= 0.05
    return np.fft.irfft(X, n)

def thump(freq, dur, decay):
    n = int(dur * SR); t = np.arange(n) / SR
    f = freq * (1 + 0.6 * np.exp(-t / 0.004))
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * env(n, 0.0005, decay)

def place(total, parts):
    out = np.zeros(int(total * SR))
    for at, sig, gain in parts:
        i = int(at * SR); j = min(len(out), i + len(sig))
        out[i:j] += sig[: j - i] * gain
    return out

def write_wav(name, x, peak_db=-3.0):
    x = x / (np.max(np.abs(x)) + 1e-9) * (10 ** (peak_db / 20))
    fade = int(0.004 * SR); x[-fade:] *= np.linspace(1, 0, fade)
    data = (x * 32767).astype("<i2").tobytes()
    with wave.open(os.path.join(RES, "Sounds", name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(data)

def make_sounds():
    # film dial detent: bright steel click
    write_wav("dial_tick", place(0.06, [
        (0, noise_burst(0.01, 0.0012, 3000, 14000), 0.8),
        (0, modal([3150, 5120, 7930], [0.012, 0.008, 0.005], [0.5, 0.35, 0.2], 0.05), 1.0),
        (0, thump(210, 0.03, 0.006), 0.6)]), -4)
    # exposure ring detent: softer, lower, oiled
    write_wav("ring_tick", place(0.05, [
        (0, noise_burst(0.008, 0.001, 1500, 8000), 0.6),
        (0, modal([1880, 3310, 4700], [0.010, 0.006, 0.004], [0.5, 0.3, 0.15], 0.04), 1.0),
        (0, thump(160, 0.03, 0.007), 0.7)]), -6)
    # lens turret: spring detent then seat
    write_wav("turret_clunk", place(0.14, [
        (0, noise_burst(0.01, 0.0015, 1800, 9000), 0.5),
        (0, modal([2400, 3900], [0.008, 0.005], [0.4, 0.2], 0.03), 0.8),
        (0.034, thump(120, 0.08, 0.018), 1.0),
        (0.034, modal([910, 1730, 2620], [0.03, 0.02, 0.012], [0.5, 0.3, 0.2], 0.09), 0.9),
        (0.034, noise_burst(0.012, 0.002, 800, 6000), 0.6)]), -3)
    # auto/manual lever: snap + short spring ring
    write_wav("lever_snap", place(0.2, [
        (0, noise_burst(0.012, 0.0014, 2500, 15000), 1.0),
        (0, modal([2410, 4980, 6870], [0.06, 0.02, 0.01], [0.25, 0.2, 0.15], 0.18, jitter=0.002), 0.8),
        (0, thump(180, 0.05, 0.01), 0.8)]), -3)
    # shutter half-press
    write_wav("shutter_down", place(0.05, [
        (0, noise_burst(0.008, 0.001, 1200, 7000), 0.6),
        (0, thump(240, 0.03, 0.006), 0.8),
        (0, modal([2900], [0.006], [0.3], 0.03), 0.6)]), -9)
    # shutter fire: first curtain, travel whoosh, second curtain, body thump
    write_wav("shutter_fire", place(0.24, [
        (0, noise_burst(0.012, 0.0012, 2500, 15000), 1.0),
        (0, thump(95, 0.12, 0.03), 0.9),
        (0, modal([1650, 3420, 5210], [0.02, 0.012, 0.007], [0.4, 0.3, 0.2], 0.06), 0.7),
        (0.004, noise_burst(0.04, 0.012, 1500, 6000), 0.35),
        (0.048, noise_burst(0.012, 0.0013, 2200, 13000), 0.85),
        (0.048, modal([1980, 4110], [0.025, 0.012], [0.4, 0.25], 0.08), 0.7),
        (0.048, thump(140, 0.08, 0.02), 0.6)]), -2)
    # record start / stop latches
    write_wav("rec_start", place(0.16, [
        (0, noise_burst(0.01, 0.0015, 2000, 12000), 0.7),
        (0, thump(150, 0.05, 0.012), 0.7),
        (0.02, modal([1320, 2640], [0.05, 0.03], [0.4, 0.15], 0.12), 0.6)]), -5)
    write_wav("rec_stop", place(0.16, [
        (0, modal([990, 1980], [0.05, 0.03], [0.4, 0.15], 0.12), 0.6),
        (0.05, noise_burst(0.01, 0.0015, 2000, 12000), 0.7),
        (0.05, thump(130, 0.05, 0.012), 0.7)]), -5)
    # photo/video slide switch
    slide = noise_burst(0.07, 0.03, 900, 5000) * np.linspace(0.3, 1, int(0.07 * SR))
    write_wav("switch_slide", place(0.12, [
        (0, slide, 0.4),
        (0.07, noise_burst(0.01, 0.0012, 2500, 13000), 1.0),
        (0.07, modal([2750, 5300], [0.012, 0.006], [0.4, 0.2], 0.04), 0.7)]), -6)
    # theme swap: plate slides in + seats
    write_wav("theme_swap", place(0.22, [
        (0, noise_burst(0.12, 0.06, 600, 4000) * np.linspace(0.2, 1, int(0.12 * SR)), 0.4),
        (0.12, thump(110, 0.08, 0.02), 0.9),
        (0.12, modal([1210, 2350, 3870], [0.04, 0.02, 0.01], [0.4, 0.25, 0.15], 0.09), 0.7)]), -4)
    # end stop (dial hits its limit)
    write_wav("end_stop", place(0.08, [
        (0, thump(90, 0.07, 0.015), 1.0),
        (0, noise_burst(0.01, 0.002, 300, 3000), 0.5)]), -6)
    print("sounds ok")

# ---------------------------------------------------------------- textures
def brushed(size, base, var, angle_streak=True, seed=1):
    r = np.random.default_rng(seed)
    w, h = size
    n = r.normal(0, 1, (h, w))
    # streaks: blur along x heavily
    from scipy.ndimage import uniform_filter1d, gaussian_filter
    s = uniform_filter1d(n, size=181, axis=1, mode="wrap")
    s = s / s.std()
    fine = gaussian_filter(r.normal(0, 1, (h, w)), 0.6)
    v = 0.75 * s + 0.25 * fine
    v = v / (np.abs(v).max() + 1e-6)
    base = np.array(base, float)
    img = base[None, None, :] + v[..., None] * var
    return Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8))

def radial_brushed(size, base, var, seed=3):
    r = np.random.default_rng(seed)
    w = size
    yy, xx = np.mgrid[0:w, 0:w] - w / 2
    ang = np.arctan2(yy, xx)
    rad = np.sqrt(xx ** 2 + yy ** 2)
    # concentric lathe rings: noise along radius only
    ring_noise = r.normal(0, 1, int(w))
    from scipy.ndimage import gaussian_filter1d
    ring_noise = gaussian_filter1d(ring_noise, 0.8)
    v = ring_noise[np.clip(rad.astype(int), 0, w - 1)]
    v = v / (np.abs(v).max() + 1e-6)
    base = np.array(base, float)
    img = base[None, None, :] + v[..., None] * var
    return Image.fromarray(np.clip(img * 255, 0, 255).astype(np.uint8))

THEMES = {
    "titanium": ((0.70, 0.71, 0.72), 0.06),
    "brass": ((0.74, 0.60, 0.33), 0.06),
    "black": ((0.10, 0.10, 0.11), 0.025),
}

def make_textures():
    for name, (base, var) in THEMES.items():
        brushed((1024, 512), base, var, seed=sum(map(ord, name))).save(os.path.join(RES, "Textures", f"plate_{name}.jpg"), quality=86)
        radial_brushed(512, base, var * 1.2).save(os.path.join(RES, "Textures", f"lathe_{name}.jpg"), quality=86)
    # neutral roughness/streak map (grey) for SceneKit normal-ish detail
    brushed((512, 512), (0.5, 0.5, 0.5), 0.12, seed=9).save(os.path.join(RES, "Textures", "streaks.jpg"), quality=86)
    # studio environment (equirect 2048x1024): dark room, two softboxes + a strip + floor bounce
    W, H = 2048, 1024
    yy, xx = np.mgrid[0:H, 0:W]
    lon = (xx / W) * 2 * np.pi - np.pi
    lat = np.pi / 2 - (yy / H) * np.pi
    img = np.zeros((H, W, 3)) + 0.025
    img += np.clip(-lat, 0, None)[..., None] * np.array([0.04, 0.035, 0.03])  # floor bounce

    def box(lon0, lat0, wl, wa, inten, col):
        d = np.exp(-(((lon - lon0 + np.pi) % (2 * np.pi) - np.pi) / wl) ** 8 - ((lat - lat0) / wa) ** 8)
        return d[..., None] * inten * np.array(col)
    img += box(-0.7, 0.6, 0.35, 0.25, 1.6, (1.0, 0.98, 0.95))
    img += box(1.1, 0.35, 0.18, 0.5, 1.0, (0.95, 0.97, 1.0))
    img += box(2.6, 0.1, 0.6, 0.06, 0.7, (1.0, 0.92, 0.85))
    img += box(0.0, 1.35, 1.6, 0.18, 0.5, (1.0, 1.0, 1.0))
    img = np.clip(img, 0, 1) ** (1 / 2.2)
    Image.fromarray((img * 255).astype(np.uint8)).save(os.path.join(RES, "Textures", "studio_env.jpg"), quality=90)
    print("textures ok")

# ---------------------------------------------------------------- icon + demo
def make_icon_and_demo():
    icon = Image.open(os.path.join(ART, "lahza_icon_gen.png")).convert("RGB").resize((1024, 1024), Image.LANCZOS)
    d = os.path.join(ASSETS, "AppIcon.appiconset"); os.makedirs(d, exist_ok=True)
    icon.save(os.path.join(d, "icon_1024.png"))
    json.dump({"images": [{"filename": "icon_1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
               "info": {"author": "xcode", "version": 1}}, open(os.path.join(d, "Contents.json"), "w"), indent=1)
    d = os.path.join(ASSETS, "LahzaMark.imageset"); os.makedirs(d, exist_ok=True)
    m = icon.resize((512, 512), Image.LANCZOS)
    m.save(os.path.join(d, "mark.png"))
    json.dump({"images": [{"filename": "mark.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}},
              open(os.path.join(d, "Contents.json"), "w"), indent=1)
    json.dump({"info": {"author": "xcode", "version": 1}}, open(os.path.join(ASSETS, "Contents.json"), "w"))
    d = os.path.join(ASSETS, "AccentColor.colorset"); os.makedirs(d, exist_ok=True)
    json.dump({"colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {"red": "0.851", "green": "0.682", "blue": "0.380", "alpha": "1.000"}}}],
               "info": {"author": "xcode", "version": 1}}, open(os.path.join(d, "Contents.json"), "w"), indent=1)
    demo = Image.open(os.path.join(ART, "lahza_demo_scene.png")).convert("RGB")
    demo.save(os.path.join(RES, "demo_scene.jpg"), quality=86)
    # widget/extension icon copies are not needed (extensions inherit the app icon)
    print("icon ok")

if __name__ == "__main__":
    # Build 4: sounds, textures and the icon now come from tools/make_retro.py (retro film-camera identity).
    make_looks()
