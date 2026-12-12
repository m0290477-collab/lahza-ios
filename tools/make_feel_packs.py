#!/usr/bin/env python3
"""Build 65: Lahza's sound + haptic packs, one per camera (29).

Every sound is synthesized here from first principles (noise bursts, modal resonators, Karplus-Strong strings,
membranes, FM, additive bells, motors, friction creaks). No samples, no third-party material.
Each primitive also writes the haptic events it implies (a click -> a sharp transient, a body thump -> a strong
dull transient, a motor -> a continuous buzz with gear ticks, a boing -> a decaying wobble...), so every haptic is
shaped by the very sound it goes with. Output (app/Shared/Resources/Sounds):
    <pack>__<feel>.caf   48 kHz mono ALAC (lossless, small), peak -1 dBFS, loudness normalised per role
    <feel>.caf           the default pack (coral) without prefix: fallback + Lock Screen capture extension
    haptics.json         {pack: {feel: [[t, intensity, sharpness, duration, attack, decay], ...]}}
Usage: python3 tools/make_feel_packs.py [--out DIR] [--wav] [--only pack,pack]
"""
import json, os, subprocess, sys, tempfile, wave, zlib
import numpy as np
from scipy import signal

SR = 48000
BITRATE = "96k"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app", "Shared", "Resources", "Sounds")

FEELS = ["speed_click", "focus_tick", "filter_click", "set_click", "lens_clunk", "toggle_flip", "lever_ratchet",
         "lever_wind", "lever_return", "counter_tick", "shutter_down", "shutter_fire", "shutter_locked", "rec_start",
         "rec_stop", "switch_slide", "dof_lever", "button_click", "theme_swap", "end_stop", "pop", "snap", "knob_click",
         "shutter_clack", "motor_whirr", "print_slide", "drawer_open", "drawer_close", "sparkle", "flash_pop",
         "timer_tick", "whoosh", "chime", "paint_sweep", "lens_pop",
         # build 65
         "camera_flip", "album_open", "like", "share", "error", "develop", "pin"]

# loudness target per feel (dB of the loudest 10 ms RMS) and haptic strength (max intensity)
ROLE = {}
for f in ["speed_click", "focus_tick", "filter_click", "set_click", "counter_tick", "lever_ratchet", "timer_tick", "knob_click"]:
    ROLE[f] = (-22, 0.62)
for f in ["button_click", "pop", "lens_pop", "dof_lever", "pin", "like", "share"]:
    ROLE[f] = (-18, 0.75)
for f in ["toggle_flip", "switch_slide", "snap", "camera_flip", "lens_clunk", "theme_swap", "drawer_open", "drawer_close",
          "album_open", "rec_start", "rec_stop", "error", "end_stop", "shutter_locked", "lever_return"]:
    ROLE[f] = (-16, 0.9)
for f in ["shutter_fire", "shutter_clack", "flash_pop"]:
    ROLE[f] = (-11, 1.0)
for f in ["motor_whirr", "print_slide", "develop", "sparkle", "chime", "whoosh", "paint_sweep", "lever_wind", "shutter_down"]:
    ROLE[f] = (-19, 0.7)
ROLE["shutter_down"] = (-24, 0.5)

# longest each feel may ring (s): a tick never drags a long hall tail behind the next tick
MAXLEN = {f: 0.14 for f in ["speed_click", "focus_tick", "filter_click", "set_click", "counter_tick", "lever_ratchet", "knob_click"]}
MAXLEN.update({f: 0.3 for f in ["button_click", "pop", "lens_pop", "dof_lever", "pin", "shutter_down", "end_stop", "shutter_locked", "timer_tick"]})
MAXLEN.update({f: 0.5 for f in ["toggle_flip", "switch_slide", "snap", "camera_flip", "lens_clunk", "drawer_open", "drawer_close", "lever_return", "lever_wind", "error"]})
MAXLEN.update({f: 0.8 for f in ["theme_swap", "rec_start", "rec_stop", "like", "share", "album_open", "shutter_fire", "flash_pop", "whoosh"]})
MAXLEN.update({"shutter_clack": 1.0, "motor_whirr": 1.3, "print_slide": 0.7, "develop": 1.3, "sparkle": 1.0, "chime": 1.5, "paint_sweep": 0.9})

rng = np.random.default_rng(65)


# ------------------------------------------------------------------ signal + haptic container
class S:
    """Audio samples plus the haptic events they imply: (t, intensity, sharpness, duration, attack, decay)."""
    def __init__(self, x, h=None):
        self.x = np.asarray(x, dtype=np.float64)
        self.h = list(h or [])

    @property
    def dur(self):
        return len(self.x) / SR


def n_(d):
    return max(1, int(round(d * SR)))


def tt(d):
    return np.arange(n_(d)) / SR


def bp(x, lo, hi, order=2):
    lo = max(20.0, lo); hi = min(SR / 2 - 200, hi)
    if hi <= lo + 10:
        return x * 0
    sos = signal.butter(order, [lo, hi], btype="band", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lp(x, f, order=2):
    f = min(SR / 2 - 200, f)
    return signal.sosfilt(signal.butter(order, f, btype="low", fs=SR, output="sos"), x)


def hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, max(20, f), btype="high", fs=SR, output="sos"), x)


def expenv(d, decay, attack=0.0003):
    t = tt(d)
    e = np.exp(-t / max(decay, 1e-4))
    a = n_(attack)
    if a > 1:
        e[:a] *= np.linspace(0, 1, a) ** 1.5
    return e


def place(total, parts):
    """parts: (at, S, gain). Mixes audio and offsets haptic events."""
    out = np.zeros(n_(total))
    h = []
    for at, s, g in parts:
        if s is None or g == 0:
            continue
        i = n_(at) if at > 0 else 0
        j = min(len(out), i + len(s.x))
        if j > i:
            out[i:j] += s.x[: j - i] * g
        for e in s.h:
            h.append((e[0] + at, e[1] * min(1.0, abs(g) ** 0.6), *e[2:]))
    return S(out, h)


def seq(parts):
    total = max(at + s.dur for at, s, g in parts if s is not None)
    return place(total + 0.002, parts)


# ------------------------------------------------------------------ primitives
def click(d=0.012, decay=0.0012, lo=2500, hi=14000, hi_i=0.75, sharp=None):
    x = rng.normal(0, 1, n_(d)) * expenv(d, decay, 0.00005)
    x = bp(x, lo, hi)
    s = sharp if sharp is not None else float(np.clip((lo - 300) / 4000, 0.2, 1.0))
    return S(x / (np.max(np.abs(x)) + 1e-9), [(0, hi_i, s, 0, 0, 0)])


def ring(freqs, decays, amps, d=None, jitter=0.0, hap=0.25):
    d = d or min(1.2, max(decays) * 5)
    t = tt(d)
    x = np.zeros(len(t))
    for f, dc, a in zip(freqs, decays, amps):
        f *= 1 + jitter * rng.uniform(-1, 1)
        if f >= SR / 2 - 500:
            continue
        x += a * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / dc)
    a = n_(0.0004)
    x[:a] *= np.linspace(0, 1, a)
    mf = np.average(freqs, weights=amps)
    return S(x / (np.max(np.abs(x)) + 1e-9), [(0, hap, float(np.clip(mf / 4000, 0.1, 1)), 0, 0, 0)] if hap else [])


def thump(f, d=0.08, decay=0.018, drop=0.6, hap=1.0):
    t = tt(d)
    fr = f * (1 + drop * np.exp(-t / 0.004))
    x = np.sin(2 * np.pi * np.cumsum(fr) / SR) * expenv(d, decay, 0.0004)
    return S(x, [(0, hap, float(np.clip(f / 500, 0.0, 0.5)), 0, 0, 0)])


def swell(d, lo, hi, shape="up", hap=0.3, grain=0.0):
    x = bp(rng.normal(0, 1, n_(d)), lo, hi)
    t = np.linspace(0, 1, len(x))
    env = {"up": t ** 1.6, "down": (1 - t) ** 1.4, "flat": np.sin(np.pi * t) ** 0.6, "bump": np.sin(np.pi * t) ** 2}[shape]
    if grain:
        env = env * (1 + grain * (rng.random(len(x)) < 0.002) * 6)
    x = x * env
    x /= np.max(np.abs(x)) + 1e-9
    sh = float(np.clip(lo / 3000, 0.05, 0.9))
    h = [(0, hap, sh, d, d * 0.6 if shape == "up" else 0.01, d * 0.6 if shape == "down" else 0.02)] if hap else []
    return S(x, h)


def tone(f, d, ratios, decays, amps, attack=0.001, hap=0.35, sharp=0.7):
    t = tt(d)
    x = np.zeros(len(t))
    for r, dc, a in zip(ratios, decays, amps):
        if f * r >= SR / 2 - 500:
            continue
        x += a * np.sin(2 * np.pi * f * r * t + rng.uniform(0, 6.28)) * np.exp(-t / dc)
    a = n_(attack)
    x[:a] *= np.linspace(0, 1, a) ** 2
    return S(x / (np.max(np.abs(x)) + 1e-9), [(0, hap, sharp, 0, 0, 0)] if hap else [])


# instruments (all additive / physical, original)
def bell(f, d=0.9, bright=1.0, hap=0.4):
    r = [0.5, 1.0, 1.19, 1.5, 2.0, 2.51, 2.66, 3.01, 4.1]
    dc = [d * 0.9, d * 0.7, d * 0.45, d * 0.4, d * 0.3, d * 0.2, d * 0.18, d * 0.12, d * 0.08]
    a = [0.35, 1, 0.5, 0.35, 0.45 * bright, 0.25 * bright, 0.2 * bright, 0.15 * bright, 0.1 * bright]
    return tone(f, d, r, dc, a, 0.0006, hap, 0.9)


def glock(f, d=0.6, hap=0.35):
    return tone(f, d, [1, 2.76, 5.40, 8.93], [d * 0.5, d * 0.18, d * 0.08, d * 0.04], [1, 0.4, 0.2, 0.08], 0.0004, hap, 1.0)


def marimba(f, d=0.45, hap=0.4):
    s = tone(f, d, [1, 3.93, 9.2], [d * 0.45, d * 0.12, d * 0.04], [1, 0.35, 0.08], 0.002, hap, 0.45)
    m = click(0.006, 0.0008, 800, 5000, 0)
    return place(d, [(0, s, 1), (0, m, 0.12)])


def tine(f, d=0.8, hap=0.3):   # music-box comb tooth
    return tone(f, d, [1, 2.0, 5.6, 13.1], [d * 0.55, d * 0.2, d * 0.07, d * 0.02], [1, 0.12, 0.25, 0.1], 0.0003, hap, 0.95)


def glass(f, d=0.9, hap=0.3):
    return tone(f, d, [1, 2.32, 4.25, 6.63], [d * 0.6, d * 0.35, d * 0.18, d * 0.1], [1, 0.5, 0.25, 0.12], 0.0002, hap, 1.0)


def woodblock(f, d=0.12, hap=0.6):
    s = tone(f, d, [1, 2.57, 4.2], [0.03, 0.012, 0.006], [1, 0.4, 0.2], 0.0003, hap, 0.5)
    return place(d, [(0, s, 1), (0, click(0.005, 0.0006, 1500, 8000, 0), 0.25)])


def ks(f, d=0.6, bright=0.5, hap=0.4, damp=0.996):
    """Karplus-Strong plucked string (harp / qanun / guitar-ish)."""
    N = int(SR / f)
    buf = rng.uniform(-1, 1, N)
    buf = lp(buf, 1500 + 9000 * bright, 1)
    out = np.zeros(n_(d))
    for i in range(len(out)):
        v = buf[i % N]
        out[i] = v
        buf[i % N] = damp * 0.5 * (v + buf[(i + 1) % N])
    out = hp(out, 60)
    return S(out / (np.max(np.abs(out)) + 1e-9), [(0, hap, 0.6 + 0.3 * bright, 0, 0, 0)])


def fm(f, d=0.6, ratio=1.0, index=2.0, idecay=0.15, decay=0.3, hap=0.35, sharp=0.7):
    t = tt(d)
    mod = index * np.exp(-t / idecay) * np.sin(2 * np.pi * f * ratio * t)
    x = np.sin(2 * np.pi * f * t + mod) * expenv(d, decay, 0.001)
    return S(x, [(0, hap, sharp, 0, 0, 0)] if hap else [])


def synth(f, d=0.25, wave_="saw", cutoff=4000, cdecay=0.06, decay=0.12, hap=0.45, glide=0.0):
    t = tt(d)
    fr = f * (1 + glide * np.exp(-t / 0.02))
    ph = np.cumsum(fr) / SR
    if wave_ == "saw":
        x = 2 * (ph % 1) - 1
    elif wave_ == "square":
        x = np.sign(np.sin(2 * np.pi * ph)) * 0.7
    else:
        x = np.sin(2 * np.pi * ph)
    # cheap time-varying low-pass: blocks
    out = np.zeros_like(x)
    blk = 256
    for i in range(0, len(x), blk):
        c = 200 + cutoff * np.exp(-(i / SR) / cdecay)
        out[i:i + blk] = lp(x[max(0, i - blk):i + blk], c, 1)[-len(x[i:i + blk]):]
    out *= expenv(d, decay, 0.001)
    return S(out / (np.max(np.abs(out)) + 1e-9), [(0, hap, 0.85, 0, 0, 0)])


def glide(f0, f1, d, wave_="sine", vib=0.0, vibf=6.0, hap=0.35, shape="bump"):
    t = tt(d)
    fr = f0 * (f1 / f0) ** (t / d)
    fr = fr * (1 + vib * np.sin(2 * np.pi * vibf * t))
    ph = np.cumsum(fr) / SR
    x = np.sin(2 * np.pi * ph)
    if wave_ == "tri":
        x = 2 / np.pi * np.arcsin(x)
    if wave_ == "rich":
        x = x + 0.3 * np.sin(4 * np.pi * ph) + 0.15 * np.sin(6 * np.pi * ph)
    tn = np.linspace(0, 1, len(t))
    env = {"bump": np.sin(np.pi * tn) ** 0.5, "down": (1 - tn) ** 1.2 * np.minimum(1, tn * 40), "up": tn ** 0.8 * np.minimum(1, (1 - tn) * 30)}[shape]
    x = x * env
    sh = float(np.clip(max(f0, f1) / 2000, 0.1, 1.0))
    return S(x / (np.max(np.abs(x)) + 1e-9), [(0, hap, sh, d, 0.02, 0.05)] if hap else [])


def boing(f, d=0.45, wob=14.0, depth=0.35, hap=0.8):
    """Cartoon spring: a jaw-harp tone whose pitch wobbles and settles; the haptic wobbles with it."""
    t = tt(d)
    fr = f * (1 + depth * np.exp(-t / (d * 0.35)) * np.sin(2 * np.pi * wob * t))
    ph = np.cumsum(fr) / SR
    x = (np.sin(2 * np.pi * ph) + 0.45 * np.sin(4 * np.pi * ph) + 0.2 * np.sin(6 * np.pi * ph)) * expenv(d, d * 0.35, 0.001)
    h = []
    k = 0
    tk = 0.0
    while tk < d * 0.8 and k < 7:
        h.append((tk, hap * np.exp(-tk / (d * 0.3)), 0.35, 0, 0, 0))
        tk += 1 / wob
        k += 1
    return S(x / (np.max(np.abs(x)) + 1e-9), h)


def drum(f, d=0.3, decay=0.12, snare=0.0, hap=0.95):
    ratios = [1, 1.59, 2.14, 2.30, 2.65, 2.92]
    s = tone(f, d, ratios, [decay, decay * 0.6, decay * 0.45, decay * 0.4, decay * 0.3, decay * 0.25],
             [1, 0.5, 0.35, 0.3, 0.2, 0.15], 0.0005, 0)
    th = thump(f * 0.8, d, decay * 0.8, 1.2, 0)
    nz = S(bp(rng.normal(0, 1, n_(d)), 1500, 9000) * expenv(d, decay * 0.35, 0.0002))
    out = place(d, [(0, s, 0.7), (0, th, 0.8), (0, nz, 0.15 + snare)])
    out.h = [(0, hap, float(np.clip(f / 600, 0.05, 0.5)), 0, 0, 0)]
    return out


def crackle(d, density=60, lo=2500, hi=12000, hap=0.35):
    x = np.zeros(n_(d))
    hs = []
    for _ in range(int(density * d)):
        i = rng.integers(0, len(x) - 200)
        a = rng.uniform(0.2, 1.0) ** 2
        x[i:i + 120] += a * rng.normal(0, 1, 120) * np.exp(-np.arange(120) / 18)
        if a > 0.5 and len(hs) < 6:
            hs.append((i / SR, hap * a, 0.95, 0, 0, 0))
    x = bp(x, lo, hi)
    return S(x / (np.max(np.abs(x)) + 1e-9), hs)


def motor(d, f=110, gear=38, grit=0.4, hap=0.45, pitch_up=0.15):
    t = tt(d)
    fr = f * (1 + pitch_up * np.minimum(1, t / 0.08)) * (1 - 0.1 * np.maximum(0, (t - d + 0.12) / 0.12))
    ph = np.cumsum(fr) / SR
    buzz = (2 * (ph % 1) - 1) * 0.5 + np.sin(2 * np.pi * ph * 2) * 0.3
    buzz = lp(buzz, 2400)
    gt = (np.sin(2 * np.pi * gear * t) > 0.92).astype(float)
    gnz = bp(rng.normal(0, 1, len(t)), 2000, 9000) * lp(gt, 300) * 3
    x = buzz + grit * gnz
    tn = t / d
    x *= np.minimum(1, tn * 25) * np.minimum(1, (1 - tn) * 12)
    h = [(0, hap * 0.55, 0.85, d, 0.04, 0.08)]
    for k in range(min(14, int(d * gear / 2))):
        h.append((0.03 + k * 2 / gear, hap * 0.7, 1.0, 0, 0, 0))
    return S(x / (np.max(np.abs(x)) + 1e-9), h)


def creak(d=0.35, f=420, rate=55, hap=0.5):
    """Stick-slip friction (old wood / hinge): an irregular impulse train through wood resonances."""
    x = np.zeros(n_(d))
    tk = 0.0
    hs = []
    while tk < d - 0.01:
        i = int(tk * SR)
        x[i] = rng.uniform(0.5, 1)
        if len(hs) < 8 and rng.random() < 0.4:
            hs.append((tk, hap * 0.6, 0.4, 0, 0, 0))
        tk += 1 / (rate * (1 + 0.6 * np.sin(tk * 17) + 0.3 * rng.uniform(-1, 1)))
    y = np.zeros_like(x)
    for fr, q in [(f, 0.02), (f * 2.3, 0.012), (f * 3.9, 0.008)]:
        b, a = signal.iirpeak(fr, fr / 30, fs=SR)
        y += signal.lfilter(b, a, x)
    y *= np.sin(np.pi * np.linspace(0, 1, len(y))) ** 0.5
    return S(y / (np.max(np.abs(y)) + 1e-9), hs)


def metal_slam(f=95, d=0.55, hap=1.0):
    """Heavy steel plate hit: dense inharmonic plate modes + boom + grit."""
    fr = list(f * np.array([2.1, 3.3, 4.7, 6.2, 8.9, 11.3, 14.7, 19.2, 25.0, 33.0]) * (1 + rng.uniform(-0.03, 0.03, 10)))
    pl = ring(fr, [0.25, 0.2, 0.18, 0.12, 0.1, 0.08, 0.06, 0.05, 0.04, 0.03], [1, .8, .7, .6, .5, .45, .4, .3, .25, .2], d, hap=0)
    out = place(d, [(0, thump(f, d, 0.09, 1.5, 0), 1.0), (0, pl, 0.6), (0, click(0.02, 0.003, 800, 9000, 0), 0.9)])
    out.h = [(0, hap, 0.25, 0, 0, 0), (0.004, hap * 0.6, 0.1, 0.09, 0, 0.08)]
    return out


def reverse(s):
    x = s.x[::-1].copy()
    return S(x, [(s.dur * 0.6, 0.3, 0.3, s.dur * 0.4, s.dur * 0.35, 0.01)])


# ------------------------------------------------------------------ effects
def room(x, t60=0.35, mix=0.15, dark=6000, pre=0.008):
    if mix <= 0:
        return x
    d = t60 * 1.2
    ir = rng.normal(0, 1, n_(d)) * np.exp(-np.arange(n_(d)) / SR * 6.9 / t60)
    ir = lp(ir, dark)
    ir = np.concatenate([np.zeros(n_(pre)), ir])
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    wet = signal.fftconvolve(x, ir)[: len(x) + len(ir)]
    y = np.zeros(len(wet))
    y[: len(x)] += x
    rx = np.sqrt(np.mean(x ** 2)) + 1e-12
    rw = np.sqrt(np.mean(wet[: len(x)] ** 2)) + 1e-12
    y += wet * mix * rx / rw
    return y


def drive(x, k=0.0):
    if k <= 0:
        return x
    m = np.max(np.abs(x)) + 1e-9
    return np.tanh(x / m * (1 + 8 * k)) / np.tanh(1 + 8 * k) * m


def wow(x, depth=0.0015, rate=0.7):
    if depth <= 0:
        return x
    t = np.arange(len(x)) / SR
    idx = np.arange(len(x)) + depth * SR * np.sin(2 * np.pi * rate * t)
    return np.interp(idx, np.arange(len(x)), x)


def limit(x, ceiling=10 ** (-1 / 20)):
    """Peak limiter: gain from a 2 ms look-ahead max envelope held 30 ms, smoothed; then a hard safety scale."""
    from scipy.ndimage import maximum_filter1d, minimum_filter1d
    a = np.abs(x)
    if a.max() <= ceiling:
        return x
    env = maximum_filter1d(a, size=n_(0.002), origin=-(n_(0.002) // 2 - 1))
    g = np.minimum(1.0, ceiling / (env + 1e-9))
    g = minimum_filter1d(g, size=n_(0.03))
    g = np.minimum(signal.filtfilt(*signal.butter(1, 60, fs=SR), g), 1.0)
    y = x * g
    m = np.abs(y).max()
    return y * min(1.0, ceiling / m)


def loudness(x):
    """Loudest 10 ms RMS (dBFS) after a gentle K-style weighting (low cut, presence lift)."""
    y = hp(x, 120)
    b, a = signal.iirpeak(3000, 1.0, fs=SR)
    y = y + 0.4 * signal.lfilter(b, a, y)
    w = n_(0.01)
    if len(y) < w:
        return 20 * np.log10(np.sqrt(np.mean(y ** 2)) + 1e-12)
    c = np.convolve(y ** 2, np.ones(w) / w, "valid")
    return 10 * np.log10(c.max() + 1e-12)


def finish(s, feel, fx):
    x = s.x.copy()
    x = hp(x, fx.get("hpf", 45))
    if fx.get("lpf"):
        x = lp(x, fx["lpf"])
    x = drive(x, fx.get("drive", 0))
    x = wow(x, fx.get("wow", 0))
    cap = MAXLEN.get(feel, 0.6)
    t60 = min(fx.get("t60", 0.3), cap * 0.8)
    x = room(x, t60, fx.get("room", 0.1), fx.get("dark", 7000))
    if fx.get("hiss"):
        x = x + fx["hiss"] * np.max(np.abs(x)) * hp(rng.normal(0, 1, len(x)), 3000) * np.exp(-np.arange(len(x)) / SR / 0.3)
    # trim tail below -66 dB, fade
    m = np.max(np.abs(x)) + 1e-12
    nz = np.where(np.abs(x) > m * 10 ** (-52 / 20))[0]
    end = min(len(x), (nz[-1] if len(nz) else len(x)) + n_(0.01), n_(cap))
    x = x[:end]
    f = min(n_(0.006 if end < n_(cap) else min(0.12, cap * 0.3)), len(x) // 4)
    x[-f:] *= np.linspace(1, 0, f) ** 2
    target, _ = ROLE[feel]
    target += fx.get("gain", 0)
    x = x * 10 ** ((target - loudness(x)) / 20)
    x = limit(x)
    return x


def haptics(s, feel):
    _, strength = ROLE[feel]
    ev = sorted([list(e) + [0] * (6 - len(e)) for e in s.h if e[1] > 0.02], key=lambda e: e[0])
    if not ev:
        ev = [[0, 0.5, 0.5, 0, 0, 0]]
    m = max(e[1] for e in ev)
    out = []
    for e in ev:
        e[1] = float(np.clip(e[1] / m * strength, 0, 1))
        e[2] = float(np.clip(e[2], 0, 1))
        if e[1] < 0.08:
            continue
        if out and e[3] == 0 and out[-1][3] == 0 and e[0] - out[-1][0] < 0.009:
            out[-1][1] = max(out[-1][1], e[1]); continue
        out.append(e)
    # continuous events never overlap a long tail past the sound
    out = out[:26]
    return [[round(v, 4) for v in e] for e in out]


# ------------------------------------------------------------------ theme palettes
# A theme = materials for its mechanics + an instrument for its music + a signature for its big moments + room.
def semis(root, steps):
    return [root * 2 ** (s / 12) for s in steps]


class Theme:
    def __init__(self, name, mat, inst, key, scale, fx, sig=None, pitch=1.0, tickf=None):
        self.name, self.mat, self.inst, self.key, self.scale, self.fx = name, mat, inst, key, scale, fx
        self.sig = sig or {}
        self.pitch = pitch
        self.tickf = tickf

    def note(self, i, d=0.6, hap=0.35, octave=0):
        sc = self.scale
        f = self.key * 2 ** ((sc[i % len(sc)] + 12 * (i // len(sc)) + 12 * octave) / 12)
        return self.inst(f, d, hap)


# materials: (modal base freq, ratios, decay, click band lo, hi, thump freq, thump decay, ring level)
MAT = {
    "polycarb":  (1900, [1, 1.73, 2.61], 0.006, 1800, 11000, 170, 0.010, 0.45),
    "aluminium": (3300, [1, 1.58, 2.41, 3.9], 0.018, 3000, 16000, 230, 0.006, 0.6),
    "bakelite":  (1250, [1, 1.9, 2.7], 0.004, 900, 6500, 150, 0.012, 0.35),
    "lacquer":   (1600, [1, 2.2, 3.1], 0.005, 1200, 8000, 160, 0.011, 0.3),
    "gunmetal":  (2200, [1, 1.47, 2.33, 3.31], 0.009, 1500, 9000, 105, 0.02, 0.5),
    "brass":     (1450, [1, 1.52, 2.27, 3.05], 0.035, 1100, 9000, 140, 0.012, 0.55),
    "wood":      (900, [1, 2.57, 4.2], 0.008, 700, 6000, 130, 0.014, 0.4),
    "velvet":    (1100, [1, 1.52, 2.27], 0.02, 600, 4200, 120, 0.016, 0.35),
    "steel":     (2800, [1, 1.41, 2.13, 2.98, 4.2], 0.03, 1800, 13000, 85, 0.03, 0.6),
    "rubber":    (650, [1, 1.6], 0.004, 400, 3500, 140, 0.02, 0.2),
    "glass":     (4200, [1, 2.32, 4.25], 0.08, 3500, 16000, 300, 0.004, 0.7),
    "plastic_toy": (2400, [1, 1.81, 2.9], 0.007, 2000, 12000, 190, 0.008, 0.45),
    "bone":      (1700, [1, 2.9, 5.1], 0.005, 1500, 9000, 180, 0.008, 0.5),
    "synthetic": (2600, [1, 2.0], 0.01, 3000, 14000, 110, 0.03, 0.4),
}


def mat_click(m, level=1.0, pitch=1.0, bright=1.0):
    f0, rat, dc, lo, hi, tf, td, rl = MAT[m]
    f0 *= pitch * (1 + rng.uniform(-0.015, 0.015))
    c = click(0.012, 0.0011 * (1.5 - 0.5 * bright), lo, hi * min(1.3, bright + 0.2), 0.7 * level)
    r = ring([f0 * r for r in rat], [dc, dc * 0.7, dc * 0.5, dc * 0.4, dc * 0.3][: len(rat)], [1, 0.6, 0.35, 0.2, 0.1][: len(rat)], hap=0.15 * level)
    th = thump(tf * pitch, 0.04 + td * 2, td, 0.5, 0.7 * level)
    return place(0.04 + max(dc * 4, td * 3), [(0, c, 0.8 * level), (0, r, rl * level), (0, th, 0.55 * level)])


# ---- generic role builders (each theme overrides what makes it itself)
def default_build(T, feel):
    m, p = T.mat, T.pitch
    sg = T.sig
    if feel in sg:
        return sg[feel](T)
    if feel in ("speed_click", "focus_tick", "filter_click", "set_click", "knob_click", "counter_tick", "lever_ratchet"):
        lv = {"focus_tick": 0.55, "counter_tick": 0.6, "lever_ratchet": 0.65, "knob_click": 0.9}.get(feel, 0.8)
        pv = {"focus_tick": 0.8, "filter_click": 1.1, "set_click": 1.2, "counter_tick": 1.35, "lever_ratchet": 1.5, "speed_click": 1.0, "knob_click": 0.95}[feel]
        base = T.tickf(T, lv, pv) if T.tickf else mat_click(m, lv, p * pv)
        return base
    if feel == "timer_tick":
        return place(0.5, [(0, mat_click(m, 0.6, p * 1.3), 0.8), (0.004, T.note(4, 0.35, 0.25, 1), 0.45)])
    if feel in ("button_click", "lens_pop", "dof_lever"):
        pv = {"button_click": 1.0, "lens_pop": 0.75, "dof_lever": 1.2}[feel]
        b = mat_click(m, 1.0, p * pv)
        return place(0.15, [(0, swell(0.008, 600, 3000, "up", 0), 0.15), (0.006, b, 1.0)])
    if feel == "pop":
        return place(0.2, [(0, mat_click(m, 0.8, p * 1.1), 1.0), (0.003, T.note(2, 0.18, 0.2, 1), 0.18)])
    if feel == "snap":
        return seq([(0, mat_click(m, 0.5, p * 1.3), 0.6), (0.028, mat_click(m, 1.0, p * 0.9), 1.0)])
    if feel in ("toggle_flip", "switch_slide"):
        travel = swell(0.05 if feel == "toggle_flip" else 0.075, 700, 4500, "up", 0.22)
        return seq([(0, travel, 0.25), (travel.dur, mat_click(m, 1.0, p * (1.15 if feel == "toggle_flip" else 0.95)), 1.0),
                    (travel.dur + 0.004, thump(MAT[m][5] * 0.8 * p, 0.06, 0.015, 0.4, 0.6), 0.5)])
    if feel == "camera_flip":
        sw = swell(0.16, 500, 5000, "bump", 0.3)
        return seq([(0, mat_click(m, 0.6, p * 1.2), 0.6), (0.02, sw, 0.35), (0.17, mat_click(m, 1.0, p * 0.85), 1.0),
                    (0.172, thump(MAT[m][5] * p * 0.75, 0.08, 0.02, 0.5, 0.8), 0.6)])
    if feel in ("lens_clunk", "theme_swap"):
        pre = mat_click(m, 0.5, p * 1.3)
        seat = place(0.15, [(0, thump(MAT[m][5] * 0.7 * p, 0.12, 0.025, 0.6, 1), 1.0), (0, mat_click(m, 1.0, p * 0.7), 0.9)])
        lead = swell(0.11, 500, 3500, "up", 0.25) if feel == "theme_swap" else None
        parts = [(0, pre, 0.5), (0.035, seat, 1.0)]
        if lead is not None:
            parts = [(0, lead, 0.3), (0.11, seat, 1.0), (0.12, T.note(0, 0.4, 0.3), 0.25)]
        return seq(parts)
    if feel in ("drawer_open", "drawer_close"):
        d = 0.22
        sl = swell(d, 300, 3000, "flat", 0.25)
        seat = place(0.12, [(0, thump(MAT[m][5] * p * (0.8 if feel == "drawer_close" else 1.0), 0.12, 0.025, 0.5, 1), 1.0), (0, mat_click(m, 0.9, p * 0.8), 0.8)])
        return seq([(0, sl, 0.25), (d, seat, 1.0)])
    if feel == "album_open":
        cover = place(0.16, [(0, thump(MAT[m][5] * p * 0.7, 0.14, 0.03, 0.3, 0.9), 1.0), (0, click(0.01, 0.002, 500, 4000, 0.3), 0.4)])
        flutter = swell(0.18, 1500, 8000, "down", 0.2, grain=0.5)
        return seq([(0, swell(0.06, 400, 2500, "up", 0.15), 0.2), (0.06, cover, 1.0), (0.09, flutter, 0.35), (0.1, T.note(0, 0.55, 0.25), 0.22),
                    (0.16, T.note(2, 0.5, 0.2), 0.16)])
    if feel == "pin":
        return seq([(0, mat_click(m, 0.7, p * 1.4), 0.6), (0.012, thump(220 * p, 0.06, 0.01, 0.3, 0.8), 0.6), (0.014, click(0.008, 0.0015, 300, 2500, 0.3), 0.4)])
    if feel == "like":
        return seq([(0, mat_click(m, 0.6, p * 1.2), 0.5), (0.01, T.note(2, 0.5, 0.35, 1), 0.6), (0.085, T.note(4, 0.6, 0.35, 1), 0.7)])
    if feel == "share":
        return seq([(0, mat_click(m, 0.7, p), 0.6), (0.01, swell(0.2, 1500, 9000, "up", 0.25), 0.35), (0.2, T.note(4, 0.4, 0.3, 1), 0.4)])
    if feel == "error":
        dull = thump(MAT[m][5] * 0.7 * p, 0.1, 0.02, 0.3, 1)
        return seq([(0, dull, 0.9), (0, mat_click(m, 0.6, p * 0.6), 0.4), (0.11, dull, 0.8), (0.11, mat_click(m, 0.5, p * 0.55), 0.35),
                    (0.0, T.note(1, 0.25, 0.2, -1), 0.2), (0.11, T.note(0, 0.3, 0.2, -1), 0.22)])
    if feel == "end_stop":
        return place(0.1, [(0, thump(MAT[m][5] * 0.6 * p, 0.09, 0.016, 0.2, 1), 1.0), (0, click(0.01, 0.002, 300, 3000, 0.4), 0.45)])
    if feel == "shutter_down":
        return place(0.06, [(0, mat_click(m, 0.5, p * 0.9), 0.7), (0, thump(MAT[m][5] * p * 1.3, 0.04, 0.006, 0.3, 0.5), 0.5)])
    if feel == "shutter_locked":
        return place(0.1, [(0, thump(MAT[m][5] * 0.6 * p, 0.09, 0.02, 0.2, 1), 1.0), (0, mat_click(m, 0.4, p * 0.5), 0.4)])
    if feel in ("shutter_fire", "shutter_clack"):
        return mech_shutter(T)
    if feel == "flash_pop":
        whine = glide(2200 * p, 6200 * p, 0.28, "sine", 0, 0, 0.18, "up")
        pop_ = place(0.1, [(0, click(0.02, 0.004, 400, 9000, 1.0), 1.0), (0, thump(140 * p, 0.08, 0.02, 0.8, 0.8), 0.7)])
        return seq([(0, whine, 0.12), (0.29, pop_, 1.0)])
    if feel == "rec_start":
        return seq([(0, mat_click(m, 1.0, p), 1.0), (0.02, T.note(0, 0.35, 0.35), 0.45), (0.1, T.note(4, 0.45, 0.35), 0.5)])
    if feel == "rec_stop":
        return seq([(0, T.note(4, 0.3, 0.3), 0.45), (0.09, T.note(0, 0.4, 0.3), 0.45), (0.1, mat_click(m, 1.0, p * 0.85), 1.0)])
    if feel == "motor_whirr":
        mo = motor(0.95, 105 * p, 40)
        return seq([(0, mo, 0.8), (0.93, mat_click(m, 0.8, p * 0.9), 0.7)])
    if feel == "print_slide":
        sl = swell(0.38, 1200, 7000, "flat", 0.3, grain=0.4)
        return seq([(0, sl, 0.55), (0.38, mat_click(m, 0.7, p * 1.1), 0.6)])
    if feel == "develop":
        fizz = swell(0.6, 3500, 12000, "bump", 0.15, grain=1.0)
        return seq([(0, mat_click(m, 0.5, p * 1.2), 0.5), (0.02, fizz, 0.18), (0.25, T.note(0, 0.7, 0.25), 0.22), (0.42, T.note(2, 0.7, 0.2), 0.18)])
    if feel == "sparkle":
        parts = [(i * 0.05, T.note(i + 2, 0.4, 0.3, 1), 0.5 - 0.03 * i) for i in range(6)]
        return seq(parts)
    if feel == "chime":
        return seq([(0, T.note(0, 0.9, 0.5), 0.7), (0.13, T.note(2, 1.0, 0.55), 0.8)])
    if feel == "whoosh":
        return swell(0.32, 400, 5000, "bump", 0.18)
    if feel == "paint_sweep":
        return swell(0.75, 800, 6000, "flat", 0.12, grain=0.3)
    if feel == "lever_wind":
        parts, t = [], 0.0
        for k in range(11):
            parts.append((t, mat_click(m, 0.4 + 0.04 * k, p * 1.4), 0.5 + 0.04 * k)); t += 0.0125 + 0.0012 * k
        parts.append((t + 0.004, mat_click(m, 1.0, p * 0.8), 1.0))
        return seq(parts)
    if feel == "lever_return":
        return seq([(0, swell(0.045, 500, 3000, "up", 0.2), 0.3), (0.045, mat_click(m, 0.9, p), 1.0)])
    raise KeyError(feel)


def mech_shutter(T, leaf=False, mirror=False, weight=1.0):
    m, p = T.mat, T.pitch
    tf = MAT[m][5] * p
    parts = [(0, mat_click(m, 1.0, p * 1.05), 1.0), (0, thump(tf * 0.8, 0.14, 0.03 * weight, 0.8, 1.0), 0.9 * weight),
             (0.004, swell(0.035, 1500, 6000, "down", 0.2), 0.3), (0.045 if not leaf else 0.022, mat_click(m, 0.9, p * 0.9), 0.85),
             (0.047, thump(tf * 1.1, 0.08, 0.02, 0.5, 0.7), 0.55)]
    if mirror:
        parts += [(0.075, thump(tf * 0.6, 0.12, 0.03, 0.4, 0.9), 0.7), (0.075, mat_click(m, 0.7, p * 0.7), 0.5)]
    return seq(parts)


# ------------------------------------------------------------------ signatures per family
def sig_funny():
    return {
        "shutter_clack": lambda T: seq([(0, click(0.01, 0.0015, 1500, 9000, 1.0), 0.7), (0, thump(160, 0.1, 0.03, 1.4), 0.8), (0.02, boing(330, 0.42), 0.8)]),
        "shutter_fire": lambda T: seq([(0, click(0.01, 0.0015, 1500, 9000, 1.0), 0.7), (0.02, boing(300, 0.45), 0.8)]),
        "pop": lambda T: seq([(0, glide(500, 1400, 0.07, "tri", 0, 0, 0.6, "down"), 1.0), (0, click(0.006, 0.0008, 1000, 6000, 0.6), 0.3)]),
        "button_click": lambda T: seq([(0, glide(900, 600, 0.05, "tri", 0, 0, 0.6, "down"), 0.8), (0, mat_click("rubber", 0.9), 0.7)]),
        "toggle_flip": lambda T: seq([(0, glide(400, 900, 0.09, "tri", 0, 0, 0.4, "up"), 0.6), (0.085, mat_click("plastic_toy", 1, 1.2), 1.0)]),
        "camera_flip": lambda T: seq([(0, glide(300, 1500, 0.22, "sine", 0.02, 9, 0.4, "bump"), 0.7), (0.2, boing(520, 0.25, 18, 0.25), 0.6)]),
        "motor_whirr": lambda T: wind_up_toy(),
        "rec_start": lambda T: seq([(0, glide(400, 1200, 0.16, "sine", 0, 0, 0.5, "up"), 0.8), (0.15, mat_click("plastic_toy", 1, 1.3), 0.8)]),
        "rec_stop": lambda T: seq([(0, glide(1200, 380, 0.18, "sine", 0, 0, 0.5, "down"), 0.8), (0.17, mat_click("rubber", 1), 0.9)]),
        "error": lambda T: seq([(0, glide(300, 180, 0.12, "rich", 0.05, 25, 0.8, "down"), 0.9), (0.13, glide(260, 150, 0.16, "rich", 0.05, 25, 0.8, "down"), 0.9)]),
        "like": lambda T: seq([(0, glide(500, 1500, 0.1, "tri", 0, 0, 0.5, "up"), 0.7), (0.09, T.note(4, 0.5, 0.4, 1), 0.7)]),
        "develop": lambda T: seq([(0, glide(300, 1600, 0.6, "sine", 0.04, 7, 0.25, "bump"), 0.35), (0.55, glock(1568, 0.4), 0.5)]),
        "flash_pop": lambda T: seq([(0, glide(600, 2400, 0.25, "sine", 0, 0, 0.2, "up"), 0.3), (0.25, click(0.02, 0.003, 500, 9000, 1), 1.0), (0.25, boing(220, 0.3, 20, 0.3), 0.6)]),
        "end_stop": lambda T: boing(180, 0.25, 22, 0.25, 0.9),
        "album_open": lambda T: seq([(0, glide(250, 700, 0.12, "tri", 0, 0, 0.4, "up"), 0.6), (0.11, boing(440, 0.3, 16, 0.2), 0.7)]),
    }


def wind_up_toy():
    parts, t = [], 0.0
    while t < 0.8:
        parts.append((t, mat_click("plastic_toy", 0.6, 1.3), 0.55)); t += 0.045
    parts.append((0.85, boing(400, 0.3, 18, 0.25), 0.7))
    return seq(parts)


def sig_rage():
    hit = lambda T, f=95, g=1.0: metal_slam(f)
    return {
        "shutter_clack": lambda T: seq([(0, metal_slam(80), 1.0), (0.06, metal_slam(120, 0.4, 0.7), 0.5)]),
        "shutter_fire": lambda T: metal_slam(85),
        "end_stop": lambda T: metal_slam(70, 0.3),
        "error": lambda T: seq([(0, metal_slam(70, 0.25), 0.9), (0.12, metal_slam(62, 0.35), 1.0)]),
        "motor_whirr": lambda T: seq([(0, motor(0.95, 62, 30, 1.2, 0.7, 0.3), 1.0), (0.93, metal_slam(90, 0.3), 0.6)]),
        "rec_start": lambda T: seq([(0, metal_slam(110, 0.25), 0.8), (0.02, synth(73, 0.35, "saw", 1500, 0.1, 0.18, 0.6), 0.6)]),
        "rec_stop": lambda T: seq([(0, synth(55, 0.3, "saw", 1500, 0.1, 0.15, 0.6), 0.6), (0.08, metal_slam(85, 0.3), 0.9)]),
        "camera_flip": lambda T: seq([(0, swell(0.14, 200, 3000, "up", 0.4), 0.5), (0.14, metal_slam(100, 0.35), 1.0)]),
        "drawer_open": lambda T: seq([(0, swell(0.2, 150, 2500, "flat", 0.4, grain=1.0), 0.5), (0.2, metal_slam(100, 0.3), 0.9)]),
        "drawer_close": lambda T: seq([(0, swell(0.17, 150, 2500, "flat", 0.4, grain=1.0), 0.5), (0.17, metal_slam(75, 0.4), 1.0)]),
        "like": lambda T: seq([(0, metal_slam(140, 0.25), 0.7), (0.05, synth(110, 0.3, "saw", 2500, 0.08, 0.2, 0.5), 0.6)]),
        "chime": lambda T: seq([(0, synth(82.4, 0.7, "saw", 3000, 0.15, 0.35, 0.6), 0.8), (0, synth(123.5, 0.7, "saw", 3000, 0.15, 0.35, 0), 0.6), (0, metal_slam(110, 0.4), 0.5)]),
        "sparkle": lambda T: crackle(0.45, 90, 1500, 9000, 0.6),
        "flash_pop": lambda T: seq([(0, glide(400, 3000, 0.25, "rich", 0, 0, 0.2, "up"), 0.2), (0.25, metal_slam(90, 0.35), 1.0)]),
    }


def sig_love():
    heart = lambda: seq([(0, thump(62, 0.12, 0.04, 0.4, 1.0), 1.0), (0.16, thump(58, 0.14, 0.05, 0.4, 0.8), 0.75)])
    return {
        "shutter_clack": lambda T: seq([(0, mat_click("velvet", 0.8, 1.2), 0.6), (0.01, heart(), 1.0), (0.05, T.note(0, 1.0, 0.3, 1), 0.35), (0.18, T.note(2, 1.0, 0.3, 1), 0.3)]),
        "shutter_fire": lambda T: seq([(0, mat_click("velvet", 0.8, 1.2), 0.6), (0.01, heart(), 1.0)]),
        "like": lambda T: seq([(0, heart(), 0.8), (0.02, T.note(4, 0.8, 0.4, 1), 0.6), (0.12, T.note(7, 0.9, 0.4, 1), 0.6)]),
        "error": lambda T: seq([(0, thump(80, 0.12, 0.03, 0.3), 0.8), (0, T.note(3, 0.4, 0.3), 0.4), (0.15, T.note(1, 0.5, 0.3), 0.4)]),
        "motor_whirr": lambda T: seq([(0, motor(0.9, 120, 36, 0.15, 0.35, 0.1), 0.45)] + [(0.08 + 0.14 * k, T.note(k * 2 % 7, 0.5, 0.2, 1), 0.35) for k in range(6)]),
    }


def sig_luxury():
    return {
        "shutter_clack": lambda T: seq([(0, mat_click("velvet", 1.0, 1.0), 0.9), (0, thump(78, 0.2, 0.05, 0.4), 1.0), (0.04, mat_click("brass", 0.8, 0.8), 0.6),
                                        (0.05, bell(392, 1.3, 0.6, 0.2), 0.22)]),
        "shutter_fire": lambda T: seq([(0, mat_click("velvet", 1.0, 1.0), 0.9), (0, thump(78, 0.2, 0.05, 0.4), 1.0), (0.04, mat_click("brass", 0.8, 0.8), 0.6)]),
        "motor_whirr": lambda T: seq([(0, motor(0.95, 92, 34, 0.12, 0.35, 0.08), 0.5), (0.93, mat_click("brass", 0.8, 0.9), 0.8), (0.95, bell(784, 0.8, 0.5, 0.2), 0.15)]),
    }


def sig_royal():
    return {
        "shutter_clack": lambda T: seq([(0, drum(70, 0.6, 0.22), 1.0), (0, mat_click("brass", 1, 0.9), 0.7), (0.06, bell(293.7, 1.5, 0.9, 0.3), 0.35), (0.06, bell(440, 1.5, 0.9, 0), 0.25)]),
        "shutter_fire": lambda T: seq([(0, drum(72, 0.5, 0.2), 1.0), (0, mat_click("brass", 1, 0.9), 0.7)]),
        "sparkle": lambda T: seq([(i * 0.035, ks(T.key * 2 ** (sc / 12) * 2, 0.6, 0.6, 0.3), 0.5) for i, sc in enumerate([0, 2, 4, 7, 9, 12, 14, 16])]),
        "chime": lambda T: seq([(0, bell(293.7, 1.4, 1, 0.5), 0.7), (0.16, bell(370, 1.4, 1, 0.5), 0.6), (0.32, bell(440, 1.6, 1, 0.6), 0.8)]),
        "rec_start": lambda T: seq([(0, drum(90, 0.3, 0.1), 0.8), (0.12, drum(90, 0.4, 0.15), 1.0)]),
        "rec_stop": lambda T: seq([(0, drum(90, 0.25, 0.1), 0.7), (0.1, drum(65, 0.45, 0.18), 1.0)]),
    }


def sig_horror():
    return {
        "shutter_clack": lambda T: seq([(0, creak(0.18, 380, 70), 0.6), (0.16, mat_click("wood", 1, 0.7), 1.0), (0.16, thump(48, 0.4, 0.12, 0.8), 1.0),
                                        (0.16, glide(233, 220, 0.9, "rich", 0.012, 5, 0.15, "down"), 0.25)]),
        "shutter_fire": lambda T: seq([(0, mat_click("wood", 1, 0.7), 1.0), (0, thump(48, 0.35, 0.1, 0.8), 1.0)]),
        "toggle_flip": lambda T: seq([(0, creak(0.09, 520, 90), 0.5), (0.085, mat_click("wood", 1, 1.1), 1.0)]),
        "drawer_open": lambda T: seq([(0, creak(0.3, 300, 45), 0.8), (0.3, mat_click("wood", 0.9, 0.8), 0.9)]),
        "drawer_close": lambda T: seq([(0, creak(0.22, 260, 50), 0.7), (0.22, thump(55, 0.2, 0.06, 0.6), 1.0)]),
        "album_open": lambda T: seq([(0, creak(0.4, 240, 38), 0.8), (0.4, thump(50, 0.25, 0.08, 0.4), 0.8)]),
        "camera_flip": lambda T: seq([(0, reverse(bell(311, 0.4, 1, 0)), 0.5), (0.4, thump(52, 0.2, 0.06, 0.5), 1.0)]),
        "chime": lambda T: seq([(0, tine(587, 1.0, 0.4), 0.6), (0.18, tine(830.6, 1.1, 0.4), 0.6), (0, glide(110, 104, 1.1, "rich", 0.01, 3, 0.25, "bump"), 0.18)]),
        "motor_whirr": lambda T: seq([(0, creak(0.9, 330, 30), 0.7), (0, motor(0.9, 70, 20, 0.6, 0.4, 0.05), 0.35)]),
        "error": lambda T: seq([(0, glide(220, 207, 0.4, "rich", 0.02, 6, 0.5, "down"), 0.6), (0, thump(45, 0.3, 0.1, 0.4), 0.9)]),
        "like": lambda T: seq([(0, reverse(tine(659, 0.35, 0)), 0.5), (0.35, tine(988, 0.8, 0.5), 0.6)]),
        "sparkle": lambda T: seq([(i * 0.07, tine(T.key * 2 ** ([0, 6, 1, 7, 3, 9][i] / 12) * 2, 0.6, 0.3), 0.4) for i in range(6)]),
    }


def sig_party():
    kick = lambda: thump(55, 0.25, 0.09, 3.0, 1.0)
    clap = lambda: place(0.12, [(k * 0.009, S(bp(rng.normal(0, 1, n_(0.03)), 900, 5000) * expenv(0.03, 0.006 if k < 3 else 0.03), [(0, 0.5, 0.6, 0, 0, 0)]), 0.7) for k in range(4)])
    return {
        "shutter_clack": lambda T: seq([(0, kick(), 1.0), (0, clap(), 0.7), (0.02, synth(T.key * 2, 0.25, "saw", 7000, 0.05, 0.1, 0.4), 0.4)]),
        "shutter_fire": lambda T: seq([(0, kick(), 1.0), (0, clap(), 0.7)]),
        "camera_flip": lambda T: glide(300, 2400, 0.18, "rich", 0, 0, 0.4, "up"),
        "motor_whirr": lambda T: seq([(0, swell(0.9, 800, 9000, "up", 0.4), 0.5)] + [(0.07 * k, synth(T.key * 2 ** ((k % 4) * 3 / 12) * 2, 0.08, "square", 5000, 0.02, 0.04, 0.35), 0.35) for k in range(13)] + [(0.92, kick(), 0.8)]),
        "chime": lambda T: seq([(i * 0.07, synth(T.key * 2 ** (s / 12) * 2, 0.3, "saw", 6000, 0.05, 0.12, 0.45), 0.55) for i, s in enumerate([0, 4, 7, 12])]),
        "error": lambda T: seq([(0, synth(110, 0.12, "square", 1200, 0.05, 0.08, 0.7), 0.8), (0.13, synth(98, 0.18, "square", 1200, 0.05, 0.1, 0.7), 0.8)]),
        "like": lambda T: seq([(0, glide(600, 2000, 0.08, "rich", 0, 0, 0.4, "up"), 0.5), (0.07, synth(T.key * 4, 0.25, "saw", 7000, 0.05, 0.1, 0.4), 0.6)]),
        "rec_start": lambda T: seq([(0, kick(), 0.8), (0, glide(200, 1600, 0.2, "rich", 0, 0, 0.3, "up"), 0.5)]),
        "rec_stop": lambda T: seq([(0, glide(1600, 200, 0.2, "rich", 0, 0, 0.3, "down"), 0.5), (0.18, kick(), 0.8)]),
        "sparkle": lambda T: seq([(i * 0.04, synth(T.key * 2 ** ([12, 16, 19, 24, 19, 28][i] / 12), 0.12, "square", 6000, 0.02, 0.05, 0.3), 0.4) for i in range(6)]),
    }


def sig_energy():
    zap = lambda a, b, d=0.12: glide(a, b, d, "rich", 0, 0, 0.5, "down")
    return {
        "shutter_clack": lambda T: seq([(0, thump(65, 0.18, 0.05, 2.5), 1.0), (0, click(0.01, 0.0012, 3000, 15000, 1.0), 0.9), (0.01, zap(3200, 300, 0.14), 0.4)]),
        "shutter_fire": lambda T: seq([(0, thump(65, 0.16, 0.05, 2.5), 1.0), (0, click(0.01, 0.0012, 3000, 15000, 1.0), 0.9)]),
        "pop": lambda T: zap(2400, 900, 0.05),
        "camera_flip": lambda T: seq([(0, zap(400, 3000, 0.12), 0.6), (0.12, click(0.008, 0.001, 3000, 15000, 1), 0.8)]),
        "chime": lambda T: seq([(0, synth(T.key * 2, 0.15, "square", 6000, 0.03, 0.08, 0.5), 0.6), (0.09, synth(T.key * 3, 0.3, "square", 6000, 0.03, 0.12, 0.5), 0.7)]),
        "error": lambda T: seq([(0, synth(140, 0.09, "square", 2000, 0.03, 0.05, 0.8), 0.8), (0.1, synth(140, 0.09, "square", 2000, 0.03, 0.05, 0.8), 0.8)]),
        "motor_whirr": lambda T: seq([(0, glide(200, 1800, 0.9, "rich", 0.01, 30, 0.5, "up"), 0.4), (0, motor(0.9, 140, 60, 0.5), 0.5), (0.9, click(0.01, 0.001, 3000, 15000, 1), 0.8)]),
        "rec_start": lambda T: seq([(0, zap(300, 2400, 0.1), 0.6), (0.1, thump(70, 0.12, 0.03, 2), 0.9)]),
        "rec_stop": lambda T: seq([(0, zap(2400, 300, 0.1), 0.6), (0.1, thump(60, 0.12, 0.03, 2), 0.9)]),
    }


def sig_chill():
    drop = lambda f=1200: glide(f * 0.7, f * 1.6, 0.06, "sine", 0, 0, 0.45, "down")
    return {
        "pop": lambda T: drop(1300),
        "button_click": lambda T: seq([(0, drop(1000), 0.8), (0, mat_click("wood", 0.5, 1.2), 0.3)]),
        "shutter_clack": lambda T: seq([(0, mat_click("wood", 1, 0.9), 0.9), (0, thump(90, 0.12, 0.03, 0.4), 0.8), (0.03, marimba(T.key, 0.6), 0.5), (0.03, drop(900), 0.4)]),
        "like": lambda T: seq([(0, drop(1400), 0.6), (0.07, drop(1900), 0.6)]),
        "develop": lambda T: seq([(i * 0.11, drop(900 + 300 * (i % 3)), 0.35) for i in range(5)]),
        "motor_whirr": lambda T: seq([(0, swell(0.9, 300, 2500, "flat", 0.3), 0.4)] + [(0.1 + 0.2 * k, drop(800 + 250 * k), 0.4) for k in range(4)] + [(0.92, mat_click("wood", 0.7), 0.6)]),
    }


def sig_mystery():
    return {
        "shutter_clack": lambda T: seq([(0, reverse(glass(659, 0.35, 0)), 0.5), (0.35, mat_click("glass", 1, 0.8), 0.8), (0.35, thump(55, 0.3, 0.08, 0.5), 1.0), (0.35, glass(T.key * 2, 1.2), 0.35)]),
        "shutter_fire": lambda T: seq([(0, mat_click("glass", 1, 0.8), 0.8), (0, thump(55, 0.3, 0.08, 0.5), 1.0)]),
        "camera_flip": lambda T: seq([(0, reverse(fm(T.key * 2, 0.3, 1.41, 3, 0.2, 0.15, 0)), 0.6), (0.3, mat_click("glass", 0.9, 1.1), 0.8)]),
        "motor_whirr": lambda T: seq([(0, glide(98, 92, 0.95, "rich", 0.01, 2, 0.4, "bump"), 0.5), (0, motor(0.95, 98, 24, 0.2, 0.3, 0.02), 0.3), (0.9, glass(T.key * 3, 0.6), 0.4)]),
        "error": lambda T: seq([(0, fm(T.key / 2, 0.4, 1.41, 4, 0.2, 0.2, 0.7, 0.3), 0.8), (0.14, fm(T.key / 2 * 0.94, 0.5, 1.41, 4, 0.2, 0.25, 0.7, 0.3), 0.8)]),
    }


def sig_sad():
    return {
        "shutter_clack": lambda T: seq([(0, mat_click("velvet", 0.9, 0.9), 0.9), (0, thump(70, 0.2, 0.05, 0.3), 0.9), (0.05, T.note(0, 1.4, 0.2), 0.4), (0.05, T.note(2, 1.4, 0), 0.3)]),
        "chime": lambda T: seq([(0, T.note(4, 1.2, 0.4), 0.7), (0.2, T.note(2, 1.4, 0.4), 0.7)]),
        "rain": lambda T: None,
        "motor_whirr": lambda T: seq([(0, motor(0.95, 85, 26, 0.12, 0.3, 0.04), 0.4), (0.3, T.note(0, 1.0, 0.2), 0.3), (0.6, T.note(2, 1.0, 0.2), 0.3)]),
    }


def sig_nostalgia():
    return {
        "shutter_clack": lambda T: mech_shutter(T, leaf=True),
        "chime": lambda T: seq([(0, bell(659, 1.2, 0.8, 0.5), 0.8), (0.35, bell(523, 1.4, 0.8, 0.5), 0.8)]),  # ding-dong
        "motor_whirr": lambda T: seq([(0, motor(0.95, 75, 22, 0.25, 0.4, 0.06), 0.7), (0, crackle(0.95, 40, 2000, 8000, 0.15), 0.25)]),
    }


def sig_christmas():
    jingle = lambda d=0.4, n=8: seq([(k * d / n + rng.uniform(0, 0.01), ring([5200 * rng.uniform(0.9, 1.1), 7300 * rng.uniform(0.9, 1.1), 9100], [0.05, 0.03, 0.02], [1, 0.6, 0.3], 0.12, hap=0.3), 0.4 + 0.3 * rng.random()) for k in range(n)])
    return {
        "shutter_clack": lambda T: seq([(0, mech_shutter(T), 1.0), (0.04, jingle(0.35, 9), 0.4), (0.06, glock(T.key * 4, 0.8), 0.3)]),
        "sparkle": lambda T: seq([(0, jingle(0.4, 10), 0.6)] + [(i * 0.06, glock(T.key * 2 ** ([12, 16, 19, 24, 28][i] / 12), 0.5), 0.35) for i in range(5)]),
        "motor_whirr": lambda T: seq([(0, motor(0.9, 100, 36, 0.3), 0.55), (0.05, jingle(0.85, 16), 0.3)]),
        "like": lambda T: seq([(0, jingle(0.15, 4), 0.5), (0.05, glock(T.key * 4 * 2 ** (7 / 12), 0.6), 0.6)]),
    }


def sig_halloween():
    rattle = lambda d=0.25, n=7: seq([(k * d / n * rng.uniform(0.8, 1.2), woodblock(rng.uniform(900, 1700), 0.06, 0.4), 0.5) for k in range(n)])
    return {
        "shutter_clack": lambda T: seq([(0, mat_click("bone", 1, 0.9), 0.9), (0, thump(60, 0.25, 0.07, 0.8), 1.0), (0.03, rattle(0.22, 6), 0.5),
                                        (0.05, glide(700, 520, 0.6, "sine", 0.03, 6, 0.15, "bump"), 0.22)]),
        "camera_flip": lambda T: seq([(0, glide(500, 900, 0.25, "sine", 0.04, 7, 0.3, "bump"), 0.5), (0.22, mat_click("bone", 1), 0.8)]),
        "motor_whirr": lambda T: seq([(0, rattle(0.85, 16), 0.6), (0, glide(400, 260, 0.9, "sine", 0.05, 5, 0.2, "bump"), 0.25)]),
        "chime": lambda T: seq([(0, glide(660, 990, 0.35, "sine", 0.04, 6, 0.3, "bump"), 0.5), (0.28, glide(990, 740, 0.6, "sine", 0.05, 6, 0.3, "bump"), 0.5)]),
        "error": lambda T: seq([(0, rattle(0.15, 4), 0.6), (0.1, glide(300, 200, 0.3, "sine", 0.06, 6, 0.6, "down"), 0.6)]),
    }


def sig_ramadan():
    darbuka_dum = lambda: drum(95, 0.35, 0.14)
    darbuka_tek = lambda: place(0.1, [(0, click(0.012, 0.0025, 1800, 9000, 0.8), 1.0), (0, ring([720, 1150, 1650], [0.03, 0.02, 0.012], [1, 0.5, 0.3], hap=0.2), 0.6)])
    return {
        "shutter_clack": lambda T: seq([(0, darbuka_dum(), 1.0), (0, mat_click("brass", 1, 1.0), 0.6), (0.11, darbuka_tek(), 0.7), (0.05, ks(T.key * 2, 1.2, 0.7, 0.2), 0.35)]),
        "shutter_fire": lambda T: seq([(0, darbuka_dum(), 1.0), (0, mat_click("brass", 1, 1.0), 0.6)]),
        "pop": lambda T: seq([(0, darbuka_tek(), 0.8)]),
        "chime": lambda T: seq([(i * 0.11, ks(T.key * 2 ** (s / 12) * 2, 1.0, 0.7, 0.35), 0.6) for i, s in enumerate([0, 1, 4, 5])]),
        "sparkle": lambda T: seq([(i * 0.045, ks(T.key * 2 ** (s / 12) * 4, 0.5, 0.8, 0.25), 0.45) for i, s in enumerate([0, 1, 4, 5, 7, 8, 12])]),
        "rec_start": lambda T: seq([(0, darbuka_dum(), 0.9), (0.12, darbuka_tek(), 0.8)]),
        "rec_stop": lambda T: seq([(0, darbuka_tek(), 0.8), (0.1, darbuka_dum(), 0.9)]),
        "motor_whirr": lambda T: seq([(0, motor(0.9, 95, 32, 0.25, 0.35), 0.45)] + [(0.1 + 0.2 * k, darbuka_tek(), 0.35) for k in range(4)]),
    }


def sig_eid():
    daf = lambda: place(0.4, [(0, drum(80, 0.4, 0.16, 0.3), 1.0), (0.005, S(bp(rng.normal(0, 1, n_(0.3)), 4000, 12000) * expenv(0.3, 0.08), []), 0.25)])
    return {
        "shutter_clack": lambda T: seq([(0, daf(), 1.0), (0.05, bell(T.key * 2, 1.0, 1.0, 0.3), 0.35), (0.1, bell(T.key * 3, 1.0, 1.0, 0), 0.25)]),
        "shutter_fire": lambda T: daf(),
        "chime": lambda T: seq([(0, bell(T.key * 2, 1.1, 1, 0.5), 0.7), (0.12, bell(T.key * 2 * 1.26, 1.1, 1, 0.4), 0.6), (0.24, bell(T.key * 3, 1.3, 1, 0.5), 0.8)]),
        "rec_start": lambda T: seq([(0, daf(), 0.8), (0.1, daf(), 0.6)]),
        "motor_whirr": lambda T: seq([(0, motor(0.9, 110, 36, 0.3), 0.45)] + [(0.05 + 0.13 * k, S(bp(rng.normal(0, 1, n_(0.08)), 5000, 13000) * expenv(0.08, 0.02), [(0, 0.3, 1, 0, 0, 0)]), 0.3) for k in range(7)]),
    }


def sig_birthday():
    popper = lambda: place(0.3, [(0, click(0.02, 0.003, 600, 12000, 1.0), 1.0), (0, thump(120, 0.1, 0.02, 1.5), 0.8), (0.01, crackle(0.25, 80, 4000, 13000, 0.3), 0.4)])
    squeak = lambda a=900, b=1500: glide(a, b, 0.12, "rich", 0.03, 30, 0.4, "bump")
    return {
        "shutter_clack": lambda T: seq([(0, popper(), 1.0), (0.04, tine(T.key * 4, 0.8), 0.35)]),
        "shutter_fire": lambda T: popper(),
        "pop": lambda T: squeak(1100, 1600),
        "like": lambda T: seq([(0, squeak(800, 1700), 0.6), (0.1, tine(T.key * 4 * 2 ** (7 / 12), 0.7), 0.6)]),
        "chime": lambda T: seq([(i * 0.12, tine(T.key * 2 ** (s / 12) * 2, 0.9, 0.35), 0.6) for i, s in enumerate([7, 7, 9, 7, 12, 11])]),
        "motor_whirr": lambda T: seq([(0, motor(0.9, 120, 40, 0.3), 0.5)] + [(0.06 + 0.12 * k, tine(T.key * 2 ** ([0, 4, 7, 12, 7, 4, 0][k] / 12) * 2, 0.4, 0.2), 0.3) for k in range(7)]),
    }


def sig_wedding():
    clink = lambda f=2900: place(0.6, [(0, click(0.004, 0.0004, 3000, 16000, 0.7), 0.6), (0, glass(f, 0.7, 0.4), 0.8), (0.0, glass(f * 1.013, 0.7, 0), 0.5)])
    return {
        "shutter_clack": lambda T: seq([(0, mech_shutter(T, leaf=True), 1.0), (0.05, clink(3100), 0.4)]),
        "pop": lambda T: clink(3400),
        "like": lambda T: seq([(0, clink(2900), 0.6), (0.12, clink(3600), 0.6)]),
        "chime": lambda T: seq([(i * 0.06, ks(T.key * 2 ** (s / 12) * 2, 1.1, 0.4, 0.3), 0.55) for i, s in enumerate([0, 4, 7, 12, 16])]),
        "sparkle": lambda T: seq([(i * 0.04, ks(T.key * 2 ** (s / 12) * 4, 0.6, 0.5, 0.25), 0.4) for i, s in enumerate([0, 4, 7, 11, 12, 16, 19])]),
    }


def sig_newyear():
    cork = lambda: place(0.2, [(0, thump(240, 0.05, 0.01, 2.0), 1.0), (0, click(0.015, 0.002, 800, 8000, 1), 0.8), (0.02, swell(0.15, 2500, 10000, "down", 0.2), 0.3)])
    firework = lambda: seq([(0, glide(400, 2200, 0.25, "sine", 0, 0, 0.2, "up"), 0.25), (0.25, thump(55, 0.3, 0.1, 1.5), 1.0), (0.27, crackle(0.5, 70, 3000, 13000, 0.4), 0.6)])
    tick = lambda: woodblock(2200, 0.06, 0.5)
    return {
        "shutter_clack": lambda T: seq([(0, cork(), 1.0), (0.05, crackle(0.3, 50, 3500, 13000, 0.3), 0.35)]),
        "shutter_fire": lambda T: cork(),
        "timer_tick": lambda T: tick(),
        "speed_click": lambda T: tick(),
        "sparkle": lambda T: crackle(0.5, 90, 3500, 14000, 0.5),
        "chime": lambda T: seq([(0, bell(T.key, 1.6, 0.8, 0.6), 0.8), (0.4, bell(T.key, 1.6, 0.8, 0.6), 0.6)]),
        "flash_pop": lambda T: firework(),
        "motor_whirr": lambda T: seq([(0, motor(0.9, 100, 36, 0.3), 0.5), (0.0, tick(), 0.3), (0.5, tick(), 0.3), (0.9, cork(), 0.5)]),
    }


def sig_kids():
    xylo = lambda f, d=0.4: marimba(f, d)
    return {
        "shutter_clack": lambda T: seq([(0, mat_click("plastic_toy", 1, 1.0), 0.9), (0, thump(150, 0.1, 0.03, 1.0), 0.8), (0.02, glide(700, 1500, 0.15, "rich", 0.03, 35, 0.4, "bump"), 0.4)]),
        "pop": lambda T: glide(900, 1300, 0.08, "rich", 0.04, 40, 0.5, "bump"),
        "chime": lambda T: seq([(i * 0.1, glock(T.key * 2 ** (s / 12) * 2, 0.6), 0.65) for i, s in enumerate([0, 4, 7, 12])]),
        "sparkle": lambda T: seq([(i * 0.045, glock(T.key * 2 ** (s / 12) * 4, 0.4), 0.45) for i, s in enumerate([12, 7, 4, 0, 4, 7, 12])]),
        "motor_whirr": lambda T: seq([(k * 0.04, woodblock(rng.uniform(1500, 2500), 0.05, 0.3), 0.35) for k in range(22)] + [(0.9, xylo(T.key * 2), 0.6)]),
        "like": lambda T: seq([(0, glide(700, 1400, 0.1, "rich", 0.04, 40, 0.4, "bump"), 0.6), (0.1, glock(T.key * 4, 0.5), 0.6)]),
    }


def sig_graduation():
    gavel = lambda: place(0.25, [(0, woodblock(520, 0.15, 1.0), 1.0), (0, thump(110, 0.15, 0.04, 0.5), 0.9)])
    return {
        "shutter_clack": lambda T: seq([(0, gavel(), 1.0), (0.08, bell(T.key, 1.6, 1.0, 0.3), 0.3)]),
        "shutter_fire": lambda T: gavel(),
        "error": lambda T: seq([(0, gavel(), 0.7), (0.15, gavel(), 0.6)]),
        "chime": lambda T: seq([(i * 0.18, bell(T.key * 2 ** (s / 12), 1.5, 1.0, 0.5), 0.7) for i, s in enumerate([0, 4, 7])]),
        "album_open": lambda T: seq([(0, thump(80, 0.2, 0.05, 0.3), 1.0), (0.03, swell(0.25, 1500, 9000, "down", 0.2, grain=0.8), 0.4)]),
    }


def sig_engagement():
    ring_clink = lambda f=4100: place(0.7, [(0, click(0.003, 0.0003, 4000, 16000, 0.6), 0.5), (0, ring([f, f * 2.76, f * 1.006], [0.25, 0.08, 0.22], [1, 0.3, 0.6], 0.8, hap=0.4), 0.9)])
    return {
        "shutter_clack": lambda T: seq([(0, mat_click("velvet", 0.9, 1.1), 0.8), (0, thump(85, 0.14, 0.035, 0.4), 0.9), (0.04, ring_clink(3800), 0.4)]),
        "pop": lambda T: ring_clink(4300),
        "like": lambda T: seq([(0, ring_clink(3600), 0.6), (0.1, ring_clink(4800), 0.6)]),
        "sparkle": lambda T: seq([(i * 0.05, ring_clink(3000 + 300 * i), 0.4) for i in range(7)]),
        "chime": lambda T: seq([(0, glass(T.key * 4, 1.2, 0.4), 0.7), (0.15, glass(T.key * 4 * 2 ** (4 / 12), 1.2, 0.4), 0.7), (0.3, glass(T.key * 4 * 2 ** (7 / 12), 1.3, 0.5), 0.8)]),
    }


def tick_drop(T, lv, pv):  # chill: water-drop detents
    return place(0.06, [(0, glide(900 * pv, 1700 * pv, 0.035, "sine", 0, 0, 0.5 * lv, "down"), 0.8), (0, mat_click(T.mat, 0.4 * lv, pv), 0.4)])


def tick_bloop(T, lv, pv):  # funny: rubber bloop detents
    return place(0.06, [(0, glide(700 * pv, 1100 * pv, 0.03, "tri", 0, 0, 0.5 * lv, "down"), 0.7), (0, mat_click("rubber", lv, pv), 0.5)])


def tick_blip(T, lv, pv):  # party / energy: synth blip detents
    return place(0.06, [(0, synth(1600 * pv, 0.03, "square", 6000, 0.01, 0.012, 0.5 * lv), 0.45), (0, click(0.006, 0.0007, 3500, 15000, 0.6 * lv), 0.6)])


def tick_ratchet(T, lv, pv):  # rage: heavy steel ratchet
    return place(0.08, [(0, mat_click("steel", lv, 0.7 * pv), 1.0), (0, thump(75, 0.06, 0.012, 1.0, lv), 0.6)])


def tick_creak(T, lv, pv):  # horror: wood tick with a tiny creak
    return place(0.08, [(0, mat_click("wood", lv, pv), 1.0), (0.004, creak(0.04, 400 * pv, 140, 0.2), 0.25)])


def tick_jingle(T, lv, pv):  # christmas
    return place(0.07, [(0, mat_click(T.mat, lv, pv), 0.9), (0, ring([5400 * pv, 7600 * pv], [0.03, 0.02], [1, 0.5], 0.06, hap=0.1), 0.15)])


# ------------------------------------------------------------------ the 29 cameras
def themes():
    out = []
    A = lambda *a, **k: out.append(Theme(*a, **k))
    major, minor, penta, hijaz = [0, 2, 4, 5, 7, 9, 11], [0, 2, 3, 5, 7, 8, 10], [0, 2, 4, 7, 9], [0, 1, 4, 5, 7, 8, 10]
    lowish = lambda f: f
    # classics: real cameras, each its own body material and shutter
    A("coral", "polycarb", lambda f, d, h: bell(f, min(d, 0.8), 0.7, h), 880, major, {"t60": 0.25, "room": 0.08},
      {"shutter_clack": lambda T: mech_shutter(T), "shutter_fire": lambda T: mech_shutter(T)})
    A("mint", "bakelite", lambda f, d, h: bell(f, d, 0.5, h), 659, major, {"t60": 0.35, "room": 0.12, "lpf": 9000},
      {"shutter_clack": lambda T: mech_shutter(T, leaf=True, weight=1.2)}, 0.95)
    A("lilac", "lacquer", lambda f, d, h: glock(f, d, h), 784, penta, {"t60": 0.3, "room": 0.1, "lpf": 11000},
      {"shutter_clack": lambda T: mech_shutter(T, leaf=True)}, 1.05)
    A("sunny", "aluminium", lambda f, d, h: tone(f, d, [1, 2.9, 5.1], [d * 0.6, d * 0.3, d * 0.15], [1, .4, .2], 0.0003, h, 1.0), 1046, major,
      {"t60": 0.22, "room": 0.08}, {"shutter_clack": lambda T: mech_shutter(T)}, 1.1)
    A("night", "gunmetal", lambda f, d, h: tone(f, d, [1, 2.76], [d * 0.4, d * 0.15], [1, .3], 0.0004, h, 0.6), 523, minor,
      {"t60": 0.28, "room": 0.08, "lpf": 12000}, {"shutter_clack": lambda T: mech_shutter(T, mirror=True, weight=1.4),
                                                    "shutter_fire": lambda T: mech_shutter(T, mirror=True, weight=1.4)}, 0.85)
    A("allcream", "brass", lambda f, d, h: bell(f, d, 0.6, h), 740, major, {"t60": 0.4, "room": 0.1, "lpf": 10000},
      {"shutter_clack": lambda T: mech_shutter(T, leaf=True, weight=0.7)}, 1.0)
    A("berry", "wood", lambda f, d, h: marimba(f, d, h), 587, penta, {"t60": 0.3, "room": 0.12},
      {"shutter_clack": lambda T: seq([(0, mech_shutter(T, leaf=True), 1.0), (0.04, woodblock(780), 0.4)])}, 1.0)
    # moods
    A("funny", "plastic_toy", lambda f, d, h: marimba(f, min(d, 0.4), h), 784, major, {"t60": 0.2, "room": 0.05}, sig_funny(), 1.2, tick_bloop)
    A("love", "velvet", lambda f, d, h: tine(f, d, h), 698.5, major, {"t60": 0.7, "room": 0.2, "dark": 5000, "lpf": 10000}, sig_love(), 1.0)
    A("rage", "steel", lambda f, d, h: synth(f, min(d, 0.4), "saw", 2500, 0.08, 0.2, h), 82.4, minor,
      {"t60": 0.5, "room": 0.18, "drive": 0.45, "dark": 4000, "gain": 1.5}, sig_rage(), 0.8, tick_ratchet)
    A("luxury", "velvet", lambda f, d, h: bell(f, d * 1.3, 0.45, h), 523.3, major, {"t60": 0.9, "room": 0.16, "dark": 4500, "lpf": 9000}, sig_luxury(), 0.9)
    A("royal", "brass", lambda f, d, h: bell(f, d * 1.2, 0.9, h), 293.7, major, {"t60": 1.1, "room": 0.22, "dark": 5000}, sig_royal(), 0.85)
    A("horror", "wood", lambda f, d, h: tine(f, d, h), 466, [0, 1, 6, 7, 10], {"t60": 1.4, "room": 0.3, "dark": 3000, "lpf": 9000}, sig_horror(), 0.7, tick_creak)
    A("party", "synthetic", lambda f, d, h: synth(f, min(d, 0.35), "saw", 6000, 0.05, 0.12, h), 440, [0, 3, 5, 7, 10],
      {"t60": 0.4, "room": 0.12}, sig_party(), 1.0, tick_blip)
    A("nostalgia", "bakelite", lambda f, d, h: bell(f, d, 0.5, h), 523, major, {"t60": 0.35, "room": 0.1, "lpf": 6500, "wow": 0.0012, "hiss": 0.03}, sig_nostalgia(), 0.9)
    A("chill", "wood", lambda f, d, h: marimba(f, d, h), 392, penta, {"t60": 0.6, "room": 0.18, "dark": 5000, "lpf": 10000}, sig_chill(), 0.9, tick_drop)
    A("mystery", "glass", lambda f, d, h: fm(f, d, 3.5, 2.5, 0.2, d * 0.5, h, 0.9), 329.6, minor, {"t60": 1.2, "room": 0.28, "dark": 4000}, sig_mystery(), 0.8)
    A("sad", "velvet", lambda f, d, h: fm(f, d, 1.0, 1.2, 0.08, d * 0.45, h, 0.4), 440, minor, {"t60": 0.9, "room": 0.22, "dark": 3500, "lpf": 6000}, sig_sad(), 0.85)
    A("energy", "synthetic", lambda f, d, h: synth(f, min(d, 0.3), "square", 7000, 0.04, 0.1, h), 523, major, {"t60": 0.2, "room": 0.06, "drive": 0.15}, sig_energy(), 1.25, tick_blip)
    # occasions
    A("christmas", "lacquer", lambda f, d, h: glock(f, d, h), 784, major, {"t60": 0.6, "room": 0.16}, sig_christmas(), 1.05, tick_jingle)
    A("halloween", "bone", lambda f, d, h: woodblock(f, min(d, 0.2), h), 349, [0, 1, 6, 7, 8], {"t60": 0.9, "room": 0.22, "dark": 4000}, sig_halloween(), 0.85)
    A("ramadan", "brass", lambda f, d, h: ks(f, d, 0.7, h), 293.7, hijaz, {"t60": 0.9, "room": 0.2, "dark": 5000}, sig_ramadan(), 0.9)
    A("birthday", "plastic_toy", lambda f, d, h: tine(f, d, h), 523.3, major, {"t60": 0.3, "room": 0.1}, sig_birthday(), 1.1)
    A("eid", "brass", lambda f, d, h: bell(f, d, 1.0, h), 349.2, hijaz, {"t60": 0.7, "room": 0.18}, sig_eid(), 1.0)
    A("wedding", "glass", lambda f, d, h: ks(f, d, 0.4, h), 349.2, major, {"t60": 1.0, "room": 0.22, "dark": 6000}, sig_wedding(), 1.0)
    A("newyear", "aluminium", lambda f, d, h: bell(f, d, 0.8, h), 392, major, {"t60": 0.7, "room": 0.18}, sig_newyear(), 0.95)
    A("kids", "plastic_toy", lambda f, d, h: marimba(f, d, h), 523.3, major, {"t60": 0.2, "room": 0.06}, sig_kids(), 1.15, tick_bloop)
    A("graduation", "wood", lambda f, d, h: bell(f, d, 0.9, h), 261.6, major, {"t60": 1.0, "room": 0.2, "dark": 5000}, sig_graduation(), 0.85)
    A("engagement", "velvet", lambda f, d, h: glass(f, d, h), 587.3, major, {"t60": 0.8, "room": 0.2, "dark": 6000}, sig_engagement(), 1.0)
    return out


CHARACTER = {
    "coral": "instant camera in polycarbonate: crisp plastic clacks, motor eject, small bright bell",
    "mint": "1950s bakelite: dense warm clicks, leaf shutter, soft radio-bell",
    "lilac": "soft-touch lacquer: muted gentle clicks, glockenspiel accents",
    "sunny": "brushed aluminium: bright ringing metal clicks, triangle-like chime",
    "night": "gunmetal pro SLR: deep mirror slap + focal-plane shutter, dark damped bar chime",
    "allcream": "vintage brass rangefinder: whisper leaf shutter, brass gears, small brass bell",
    "berry": "wooden box camera: woody clicks, wood-block shutter accent, marimba",
    "funny": "cartoon: rubber bloops, springy boings, wind-up toy eject, slide-whistle flips",
    "love": "felt and music box: heartbeat shutter, soft tine chimes, music-box eject",
    "rage": "heavy metal: steel-plate slams, grinding motor, distorted power hits",
    "luxury": "velvet and brass: damped soft clicks, deep thumps, warm brass bell, long hall",
    "royal": "ceremonial: timpani shutter, brass bells fanfare, harp sparkle",
    "horror": "haunted wood: creaking hinges, deep thuds, detuned drone, eerie music box",
    "party": "club: kick + clap shutter, synth plucks and arps, risers",
    "nostalgia": "old bakelite with tape wow and vinyl hiss, ding-dong doorbell",
    "chill": "water drops and marimba, soft wooden clicks, airy room",
    "mystery": "glass harmonica: reversed swells, FM glass tones, low pulses",
    "sad": "felt piano in minor: muted clicks, soft falling chimes",
    "energy": "electronic: punchy kick, laser zips, square-wave bleeps",
    "christmas": "sleigh bells + glockenspiel over a lacquered shutter",
    "halloween": "rattling bones, theremin glides, deep thump",
    "ramadan": "darbuka dum/tek shutter, brass lantern clicks, qanun-style plucks in Hijaz",
    "birthday": "party popper shutter, balloon squeaks, music-box happy tune",
    "eid": "daf frame drum with jingles, bright festive bells (Hijaz)",
    "wedding": "crystal glass clinks, harp arpeggios, quiet leaf shutter",
    "newyear": "champagne cork shutter, firework flash, clock ticks, midnight bell",
    "kids": "toy xylophone, squeaky toy pops, rattling wind-up eject",
    "graduation": "wooden gavel shutter, stately bells, turning pages",
    "engagement": "ring-on-glass clinks, velvet clicks, crystal chime chord",
}


def write_wav(path, x):
    d = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(d)


def decoded_peak(path):
    r = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-f", "f32le", "-ac", "1", "-"], capture_output=True, check=True)
    y = np.frombuffer(r.stdout, "<f4")
    return float(np.abs(y).max()) if len(y) else 0.0


def encode(wav, dst, x, ceiling=10 ** (-1.05 / 20)):
    """AAC can overshoot the source peak by a dB or two: re-encode lower until the DECODED peak is <= -1 dBFS."""
    for _ in range(4):
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "aac", "-b:a", BITRATE, "-movflags", "+faststart", dst], check=True)
        pk = decoded_peak(dst)
        if pk <= ceiling:
            return
        x = x * (ceiling / pk) * 0.995
        write_wav(wav, x)


def main():
    out = OUT
    args = sys.argv[1:]
    if "--out" in args:
        out = args[args.index("--out") + 1]
    only = None
    if "--only" in args:
        only = set(args[args.index("--only") + 1].split(","))
    keep_wav = "--wav" in args
    hap_only = "--haptics-only" in args
    os.makedirs(out, exist_ok=True)
    book = {}
    tmp = tempfile.mkdtemp()
    for T in themes():
        if only and T.name not in only:
            continue
        book[T.name] = {}
        for feel in FEELS:
            global rng
            rng = np.random.default_rng(zlib.crc32((T.name + feel).encode()))
            s = default_build(T, feel)
            x = finish(s, feel, T.fx)
            book[T.name][feel] = haptics(s, feel)
            if hap_only:
                continue
            wav = os.path.join(tmp if not keep_wav else out, f"{T.name}__{feel}.wav")
            write_wav(wav, x)
            if not keep_wav:
                caf = os.path.join(out, f"{T.name}__{feel}.m4a")
                encode(wav, caf, x)
                os.remove(wav)
        print(T.name, "ok", flush=True)
    with open(os.path.join(out, "haptics.json"), "w") as f:
        json.dump(book, f, separators=(",", ":"))


if __name__ == "__main__":
    os.environ.setdefault("PYTHONHASHSEED", "65")
    main()
