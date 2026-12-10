# Lahza MOOD styles (build 13, owner 2026-12-09 23:17: "change everything" -> mood styles).
# Every mood is one 3D LUT (dim 33, float RGBA, red fastest): the same single CIColorCube pass as before, so
# no extra heat. Writes app/Shared/Resources/Looks/<id>.lut, app/Shared/Moods.json (emoji, EN/AR names, print
# frame tint, sticker suggestion) and, with --sheet, the preview contact sheet.
import json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_assets import lum, sat, scurve, soft, fade, split, hue_push, build_lut, apply_lut_img, RES  # noqa

def tint(c, rgb, k):
    return c * (1 - k) + np.array(rgb) * lum(c)[..., None] * k * 1.6

def gamma(c, g):
    return np.clip(c, 0, None) ** g

def crush(c, black):
    return np.clip((c - black) / (1 - black), 0, None)

def bloom(c, k):
    # lifts and softens highlights (a glow-like LUT shoulder)
    l = np.clip(lum(c), 0, 1)[..., None]
    return c + k * (l ** 2) * (1 - c)

def mood_funny(c):
    c = soft(c); c = sat(c, 1.55); c = scurve(c, 0.25); c = c * np.array([1.04, 1.03, 0.98]); return gamma(c, 0.92)
def mood_love(c):
    c = soft(c); c = tint(c, (1.0, 0.5, 0.65), 0.38); c = bloom(c, 0.4); c = sat(c, 1.1); return fade(c, 0.06, 1.0)
def mood_hate(c):
    l = lum(c)[..., None]; c = l + (c - l) * 0.35; c = c * np.array([1.35, 0.6, 0.55]); c = crush(c, 0.12); return scurve(c, 0.6)
def mood_luxury(c):
    c = soft(c); c = split(c, (0.0, -0.01, -0.03), (0.09, 0.06, -0.05)); c = crush(c, 0.05); c = sat(c, 0.85); return scurve(c, 0.3)
def mood_sad(c):
    c = soft(c); c = sat(c, 0.35); c = c * np.array([0.9, 0.97, 1.12]); c = scurve(c, -0.1); return fade(c, 0.06, 0.92)
def mood_calm(c):
    c = soft(c); c = sat(c, 0.8); c = split(c, (0.0, 0.02, 0.03), (0.02, 0.03, 0.02)); return fade(c, 0.05, 0.97)
def mood_dreamy(c):
    c = soft(c); c = bloom(c, 0.6); c = split(c, (0.07, 0.0, 0.12), (0.07, 0.03, 0.08)); c = sat(c, 0.8); return fade(c, 0.14, 1.0)
def mood_nostalgia(c):
    c = soft(c); c = c * np.array([1.06, 1.0, 0.82]); c = sat(c, 0.75); c = split(c, (0.03, 0.02, 0.0), (0.04, 0.02, -0.03)); return fade(c, 0.08, 0.94)
def mood_party(c):
    c = soft(c); c = hue_push(c, (0.2, 0.3, 1.0), (0.8, 0.1, 1.0), strength=0.55); c = hue_push(c, (0.3, 1.0, 0.3), (0.1, 0.9, 1.0), strength=0.5)
    c = sat(c, 1.5); return scurve(c, 0.3)
def mood_mystery(c):
    c = soft(c); c = sat(c, 0.6); c = split(c, (0.0, 0.03, 0.05), (-0.01, 0.02, 0.01)); c = gamma(c, 1.35); return scurve(c, 0.25)
def mood_angry(c):
    c = soft(c); c = c * np.array([1.18, 0.92, 0.75]); c = sat(c, 1.25); c = scurve(c, 0.5); return crush(c, 0.06)
def mood_romantic_night(c):
    c = soft(c); c = gamma(c, 1.25); c = split(c, (0.05, -0.01, 0.09), (0.08, 0.02, 0.03)); return sat(c, 1.05)
def mood_royal(c):
    c = soft(c); c = hue_push(c, (0.2, 0.3, 1.0), (0.45, 0.15, 0.9), strength=0.5); c = split(c, (0.03, 0.0, 0.06), (0.06, 0.05, -0.02))
    c = sat(c, 1.12); return scurve(c, 0.25)
def mood_chill(c):
    c = soft(c); c = hue_push(c, (1.0, 0.6, 0.1), (0.2, 0.8, 0.7), strength=0.25); c = c * np.array([0.94, 1.02, 1.05]); c = sat(c, 0.9); return fade(c, 0.04, 0.98)
def mood_energy(c):
    c = soft(c); c = sat(c, 1.4); c = c * np.array([1.06, 1.02, 0.9]); c = scurve(c, 0.4); return gamma(c, 0.9)
def mood_horror(c):
    l = lum(c); g = np.stack([l, l, l], -1); g = g * np.array([0.85, 1.0, 0.85]); g = crush(g, 0.1); g = scurve(g, 0.55); return gamma(g, 1.3)
def mood_sunny(c):
    c = soft(c); c = c * np.array([1.08, 1.03, 0.9]); c = bloom(c, 0.2); return sat(c, 1.2)
def mood_mono(c):
    l = soft(lum(c)); l = scurve(l, 0.3); return np.stack([l, l, l], -1)

# id, emoji, EN, AR, print-frame tint (hex), sticker set suggestion
MOODS = [
    ("funny", "😂", "Funny", "مضحك", "#FFF3B0", "funny", mood_funny),
    ("love", "💖", "Love", "حب", "#FFE1EA", "love", mood_love),
    ("hate", "💢", "Hate", "كره", "#2A1414", "rage", mood_hate),
    ("luxury", "👑", "Luxury", "فخامة", "#F3E6C4", "luxury", mood_luxury),
    ("sad", "🌧️", "Sad", "حزين", "#DCE4EE", "rain", mood_sad),
    ("calm", "🍃", "Calm", "هادئ", "#E8F1EA", "nature", mood_calm),
    ("dreamy", "☁️", "Dreamy", "حالم", "#EFE6FA", "sky", mood_dreamy),
    ("nostalgia", "📼", "Nostalgia", "حنين", "#F2E7D3", "retro", mood_nostalgia),
    ("party", "🎉", "Party", "حفلة", "#F9E0FF", "party", mood_party),
    ("mystery", "🕵️", "Mystery", "غموض", "#D9DEE0", "mystery", mood_mystery),
    ("angry", "😡", "Angry", "عصبي", "#FFD9CC", "rage", mood_angry),
    ("romantic_night", "🌙", "Romantic night", "ليلة رومانسية", "#E9DCF2", "love", mood_romantic_night),
    ("royal", "🏰", "Royal", "ملكي", "#E4DDF7", "luxury", mood_royal),
    ("chill", "😎", "Chill", "رايق", "#DDF3F0", "summer", mood_chill),
    ("energy", "⚡", "Energy", "طاقة", "#FFF0C9", "sport", mood_energy),
    ("horror", "👻", "Horror", "رعب", "#CFD6CC", "spooky", mood_horror),
    ("sunny", "☀️", "Sunny", "مشمس", "#FFF1D6", "summer", mood_sunny),
    ("classic", "🎞️", "Classic B&W", "أبيض وأسود", "#FFFFFF", "retro", mood_mono),
]

def main():
    out = os.path.join(RES, "Looks")
    meta = []
    luts = {}
    for i, (mid, emo, en, ar, frame, stick, fn) in enumerate(MOODS):
        lut = build_lut(fn)
        luts[mid] = lut
        with open(os.path.join(out, mid + ".lut"), "wb") as f:
            f.write(lut.tobytes())
        meta.append({"id": mid, "code": f"{i+1:02d}", "emoji": emo, "en": en, "ar": ar, "frame": frame, "stickers": stick})
    with open(os.path.join(os.path.dirname(RES), "Moods.json"), "w") as f:
        json.dump(meta, f, ensure_ascii=False, indent=1)
    print("moods ok", len(meta))
    return meta, luts

if __name__ == "__main__":
    meta, luts = main()
    if "--sheet" in sys.argv:
        import sheet_moods
        sheet_moods.render(meta, luts, sys.argv[sys.argv.index("--sheet") + 1])
