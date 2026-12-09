# Lahza instant-camera assets: playful plastic sounds (added next to the 20 mechanical ones, same
# 48 kHz mono 16-bit format so they share one audio graph) and the app icon (owner's pick, no alpha).
# Run from repo root:  python3 tools/make_instant.py [--icon /path/to/icon_v4.png]
import os, sys, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SND = os.path.join(ROOT, "app", "Shared", "Resources", "Sounds")
ASSETS = os.path.join(ROOT, "app", "Lahza", "Assets.xcassets")
SR = 48000
rng = np.random.default_rng(77)


def t_(n):
    return np.arange(n) / SR


def env(n, attack, decay):
    e = np.exp(-t_(n) / decay)
    a = int(attack * SR)
    if a > 0:
        e[:a] *= np.linspace(0, 1, a)
    return e


def band(x, lo, hi):
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    X[(f < lo) | (f > hi)] *= 0.02
    return np.fft.irfft(X, n)


def noise(dur, decay, lo=1500, hi=12000, attack=0.0002):
    n = int(dur * SR)
    return band(rng.normal(0, 1, n) * env(n, attack, decay), lo, hi)


def modal(freqs, decays, amps, dur, attack=0.0004):
    n = int(dur * SR)
    t = t_(n)
    out = np.zeros(n)
    for f, d, a in zip(freqs, decays, amps):
        out += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / d)
    k = max(1, int(attack * SR))
    out[:k] *= np.linspace(0, 1, k)
    return out


def chirp(dur, f0, f1, decay, shape=0.012):
    """Sine whose pitch glides f0 -> f1 (exponential), e.g. a bubble pop."""
    n = int(dur * SR)
    t = t_(n)
    f = f1 + (f0 - f1) * np.exp(-t / shape)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.0005, decay)


def thump(freq, dur, decay, drop=0.7):
    n = int(dur * SR)
    t = t_(n)
    f = freq * (1 + drop * np.exp(-t / 0.005))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.0005, decay)


def swish(dur, f0, f1, rise=0.5):
    n = int(dur * SR)
    x = rng.normal(0, 1, n)
    # moving band: crossfade two filtered copies
    a = band(x, f0 * 0.7, f0 * 1.4)
    b = band(x, f1 * 0.7, f1 * 1.4)
    m = np.linspace(0, 1, n)
    y = a * (1 - m) + b * m
    e = np.sin(np.linspace(0, np.pi, n)) ** 1.4
    pk = int(rise * n)
    e2 = np.concatenate([np.linspace(0, 1, max(1, pk)) ** 1.5, np.linspace(1, 0, n - max(1, pk)) ** 1.2])
    return y * (0.5 * e + 0.5 * e2)


def place(total, parts):
    out = np.zeros(int(total * SR))
    for at, sig, gain in parts:
        i = int(at * SR)
        j = min(len(out), i + len(sig))
        if j > i:
            out[i:j] += sig[: j - i] * gain
    return out


def plastic(x, amt=0.18):
    """Small hollow plastic body: two short reflections."""
    y = x.copy()
    for d, g in [(0.0017, 0.5), (0.0041, 0.28), (0.0073, 0.14)]:
        k = int(d * SR)
        y[k:] += x[:-k] * g * amt / 0.18
    return y


def wav(name, x, peak_db=-3.0):
    x = plastic(x)
    x = x / (np.max(np.abs(x)) + 1e-9) * (10 ** (peak_db / 20))
    fd = int(0.004 * SR)
    x[-fd:] *= np.linspace(1, 0, fd)
    with wave.open(os.path.join(SND, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def motor(dur, base=118.0):
    """Little print motor with a gear train: buzzy fundamental + gear tick, spin-up and spin-down."""
    n = int(dur * SR)
    t = t_(n)
    up = np.clip(t / 0.09, 0, 1)
    down = np.clip((dur - t) / 0.12, 0, 1)
    sp = up * down
    f = base * (0.55 + 0.45 * sp) * (1 + 0.012 * np.sin(2 * np.pi * 7 * t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = sum(np.sin(k * ph) / k for k in range(1, 14))
    gear = np.sign(np.sin(ph * 6.0)) * 0.25
    body = band(saw + gear, 90, 5200)
    hiss = band(rng.normal(0, 1, n), 2500, 9000) * 0.12
    return (body * 0.6 + hiss) * (sp ** 0.7)


def make_sounds():
    os.makedirs(SND, exist_ok=True)
    # bubble pop (parts snapping, buttons)
    wav("pop", place(0.09, [(0, chirp(0.08, 1250, 330, 0.03, 0.01), 1.0),
                            (0, noise(0.01, 0.0012, 2500, 14000), 0.35)]), -4)
    # chunky plastic snap (a part clicks into place)
    wav("snap", place(0.12, [(0, noise(0.012, 0.0012, 1800, 14000), 0.9),
                             (0, modal([1650, 2900, 4300], [0.016, 0.01, 0.006], [0.5, 0.35, 0.2], 0.08), 0.9),
                             (0, thump(210, 0.06, 0.012), 0.8),
                             (0.004, chirp(0.05, 700, 260, 0.018, 0.008), 0.35)]), -3)
    # soft plastic knob detent
    wav("knob_click", place(0.05, [(0, noise(0.006, 0.0008, 2000, 12000), 0.7),
                                   (0, modal([2300, 3900], [0.006, 0.004], [0.45, 0.25], 0.04), 0.8),
                                   (0, thump(260, 0.025, 0.005), 0.5)]), -8)
    # instant-camera shutter: spring + plastic clack + little boing
    wav("shutter_clack", place(0.32, [(0, noise(0.014, 0.0014, 1500, 15000), 1.0),
                                      (0, thump(95, 0.12, 0.03, drop=1.0), 1.0),
                                      (0, modal([1200, 2450, 3900], [0.03, 0.016, 0.008], [0.5, 0.3, 0.2], 0.1), 0.7),
                                      (0.05, noise(0.01, 0.0012, 2000, 13000), 0.8),
                                      (0.05, thump(150, 0.06, 0.014), 0.7),
                                      (0.055, chirp(0.22, 520, 300, 0.07, 0.05) * (1 + 0.4 * np.sin(2 * np.pi * 26 * t_(int(0.22 * SR)))), 0.22)]), -1.5)
    # print motor whirr (about one second, matches the slide-out)
    m = motor(1.05)
    wav("motor_whirr", place(1.12, [(0, m, 0.85), (0.02, swish(1.0, 1800, 3500, 0.6), 0.18),
                                    (1.0, noise(0.01, 0.0015, 1200, 9000), 0.5), (1.0, thump(180, 0.05, 0.012), 0.5)]), -4)
    # paper print sliding out / landing
    wav("print_slide", place(0.5, [(0, swish(0.42, 2200, 5200, 0.35), 0.8),
                                   (0.4, noise(0.02, 0.004, 800, 6000), 0.5)]), -6)
    # pro drawer: slide up and latch / slide down and thunk
    wav("drawer_open", place(0.34, [(0, swish(0.24, 700, 2600, 0.7), 0.6),
                                    (0.24, noise(0.01, 0.0012, 2200, 13000), 0.9),
                                    (0.24, modal([1900, 3300], [0.02, 0.01], [0.4, 0.25], 0.06), 0.8),
                                    (0.24, thump(240, 0.04, 0.008), 0.6)]), -4)
    wav("drawer_close", place(0.32, [(0, swish(0.2, 2600, 700, 0.3), 0.55),
                                     (0.2, thump(130, 0.09, 0.02), 1.0),
                                     (0.2, noise(0.012, 0.002, 600, 6000), 0.6),
                                     (0.2, modal([980, 1700], [0.03, 0.02], [0.4, 0.2], 0.08), 0.5)]), -4)
    # glitter: a run of bright pings
    parts = []
    tt = 0.0
    for k in range(14):
        f = rng.uniform(2600, 7200)
        parts.append((tt, modal([f, f * 2.01], [0.09, 0.05], [0.6, 0.2], 0.25), 0.75 * (1 - k / 18)))
        tt += rng.uniform(0.022, 0.05)
    parts.append((0, swish(0.5, 5000, 9000, 0.2), 0.12))
    wav("sparkle", place(tt + 0.3, parts), -7)
    # flash: charging whine then pop
    n = int(0.32 * SR)
    tw = t_(n)
    whine = np.sin(2 * np.pi * np.cumsum(2200 + 4800 * (tw / 0.32) ** 1.6) / SR) * np.linspace(0, 1, n) ** 2
    wav("flash_pop", place(0.6, [(0, whine, 0.12), (0.32, chirp(0.12, 1500, 260, 0.04, 0.012), 1.0),
                                 (0.32, noise(0.05, 0.012, 3000, 16000), 0.6), (0.32, thump(80, 0.15, 0.04), 0.7)]), -3)
    # self-timer tick (woodblock) and the final beep
    wav("timer_tick", place(0.08, [(0, modal([1150, 2900], [0.025, 0.01], [0.7, 0.3], 0.07), 1.0),
                                   (0, noise(0.005, 0.0008, 2000, 10000), 0.3)]), -7)
    # whoosh for flying parts
    wav("whoosh", place(0.42, [(0, swish(0.4, 500, 2400, 0.75), 1.0)]), -6)
    # bright two-note chime (intro finish)
    def bell(f, dur):
        return modal([f, f * 2.0, f * 2.76, f * 5.4], [0.6, 0.35, 0.2, 0.08], [0.6, 0.3, 0.2, 0.1], dur, 0.002)
    wav("chime", place(1.2, [(0, bell(1046.5, 1.0), 0.8), (0.14, bell(1568.0, 1.0), 0.8)]), -5)
    # paint sweep: soft airbrush hiss
    wav("paint_sweep", place(0.9, [(0, swish(0.85, 3000, 7000, 0.4), 0.9)]), -9)
    # lens chip / small round button
    wav("lens_pop", place(0.08, [(0, chirp(0.06, 900, 420, 0.02, 0.008), 1.0),
                                 (0, noise(0.008, 0.001, 2500, 12000), 0.4)]), -6)
    print("sounds:", sorted(f for f in os.listdir(SND) if f.endswith(".wav")))


def make_icon(src):
    from PIL import Image
    im = Image.open(src).convert("RGB").resize((1024, 1024), Image.LANCZOS)
    im.save(os.path.join(ASSETS, "AppIcon.appiconset", "icon_1024.png"), optimize=True)
    im.resize((512, 512), Image.LANCZOS).save(os.path.join(ASSETS, "LahzaMark.imageset", "mark.png"))
    print("icon:", im.size, im.mode)


if __name__ == "__main__":
    make_sounds()
    if "--icon" in sys.argv:
        make_icon(sys.argv[sys.argv.index("--icon") + 1])
