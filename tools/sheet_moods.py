# Preview contact sheet for the mood styles: the same non-personal sample (art/lahza_demo_scene.png) under every
# mood, each on a small instant print in the mood's frame tint, with emoji + EN + AR name.
import arabic_reshaper
from bidi.algorithm import get_display
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from make_assets import apply_lut_img

F = "/workspace/work/lahza/fonts/"
EMO = {"😂": "1f602", "💖": "1f496", "💢": "1f4a2", "👑": "1f451", "🌧️": "1f327", "🍃": "1f343", "☁️": "2601", "📼": "1f4fc",
       "🎉": "1f389", "🕵️": "1f575", "😡": "1f621", "🌙": "1f319", "🏰": "1f3f0", "😎": "1f60e", "⚡": "26a1", "👻": "1f47b",
       "☀️": "2600", "🎞️": "1f39e"}

from PIL import features
RAQM = features.check("raqm")

def ar(t):
    # with libraqm Pillow shapes and orders Arabic itself
    return t if RAQM else get_display(arabic_reshaper.reshape(t))

def render(meta, luts, out):
    src = Image.open("/workspace/work/lahza/art/lahza_demo_scene.png").convert("RGB")
    pw = 300
    ph = int(pw * 4 / 3)
    src = src.resize((pw, int(src.height * pw / src.width)))
    if src.height < ph:
        src = src.resize((int(src.width * ph / src.height), ph))
    src = src.crop(((src.width - pw) // 2, (src.height - ph) // 2, (src.width - pw) // 2 + pw, (src.height - ph) // 2 + ph))
    cols = 6
    m = 18
    cw, chh = pw + 2 * m, ph + m + 110
    rows = (len(meta) + cols - 1) // cols
    W, H = cols * cw + 60, rows * (chh + 26) + 170
    sheet = Image.new("RGB", (W, H), (250, 240, 226))
    d = ImageDraw.Draw(sheet)
    fT = ImageFont.truetype(F + "Barlow-SemiBold.ttf", 54)
    fA = ImageFont.truetype(F + "NotoNaskhArabic-Bold.ttf", 46)
    fE = ImageFont.truetype(F + "Barlow-SemiBold.ttf", 30)
    fAr = ImageFont.truetype(F + "NotoNaskhArabic-Bold.ttf", 30)
    fC = ImageFont.truetype(F + "BarlowCondensed-Medium.ttf", 22)
    d.text((40, 40), "Lahza mood styles", font=fT, fill=(79, 61, 56))
    t = ar("طوابع المزاج - لحظة")
    d.text((W - 40 - d.textlength(t, font=fA), 34), t, font=fA, fill=(79, 61, 56))
    d.text((40, 110), f"{len(meta)} moods · same sample photo · one LUT each (no extra heat)", font=fC, fill=(140, 120, 110))
    for i, mo in enumerate(meta):
        x = 30 + (i % cols) * cw
        y = 160 + (i // cols) * (chh + 26)
        fr = tuple(int(mo["frame"][k:k + 2], 16) for k in (1, 3, 5))
        sh = Image.new("RGBA", (cw, chh), (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle((8, 14, cw - 4, chh), 10, fill=(90, 60, 50, 70))
        sheet.paste(sh.filter(ImageFilter.GaussianBlur(8)), (x, y), sh.filter(ImageFilter.GaussianBlur(8)))
        d.rounded_rectangle((x, y, x + cw - 10, y + chh - 8), 8, fill=fr, outline=(220, 210, 200))
        sheet.paste(apply_lut_img(src, luts[mo["id"]]), (x + m - 5, y + m))
        dark = sum(fr) < 300
        ink = (245, 235, 225) if dark else (79, 61, 56)
        try:
            e = Image.open(f"/tmp/emo_{EMO[mo['emoji']]}.png").convert("RGBA").resize((46, 46))
            sheet.paste(e, (x + m, y + m + ph + 18), e)
        except Exception:
            pass
        d.text((x + m + 56, y + m + ph + 14), mo["en"], font=fE, fill=ink)
        a = ar(mo["ar"])
        d.text((x + m + 56, y + m + ph + 52), a, font=fAr, fill=ink)
        d.text((x + cw - 58, y + m + ph + 20), mo["code"], font=fC, fill=ink)
    sheet.save(out, quality=88)
    print("sheet", out, sheet.size)
