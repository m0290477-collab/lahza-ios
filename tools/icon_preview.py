# side-by-side preview of the icon options: each at 1024 (iOS-rounded) and at 60 px on light and dark wallpapers.
# python3 icon_preview.py out.png option1.png option2.png option3.png
import sys
from PIL import Image, ImageDraw, ImageFont
out, files = sys.argv[1], sys.argv[2:]
def font(n):
    for p in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        try: return ImageFont.truetype(p, n)
        except Exception: pass
    return ImageFont.load_default()
def rounded(im, s):
    im = im.resize((s * 4, s * 4), Image.LANCZOS)
    m = Image.new("L", (s * 4, s * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, s * 4 - 1, s * 4 - 1), radius=int(s * 4 * 0.2237), fill=255)
    im = im.convert("RGBA"); im.putalpha(m)
    return im.resize((s, s), Image.LANCZOS)
PAD, BIG = 60, 1024
W = len(files) * BIG + (len(files) + 1) * PAD
H = 80 + BIG + 40 + 220 + PAD
S = Image.new("RGB", (W, H), (246, 246, 248)); d = ImageDraw.Draw(S)
for i, f in enumerate(files):
    im = Image.open(f).convert("RGB")
    x = PAD + i * (BIG + PAD)
    d.text((x, 22), "Option %d  (1024 px)" % (i + 1), fill=(20, 20, 24), font=font(36))
    S.paste(rounded(im, BIG), (x, 80), rounded(im, BIG))
    y = 80 + BIG + 40
    # 60 px on a light and a dark wallpaper, plus 120 px (60 pt @2x) for reference
    S.paste((235, 228, 214), (x, y, x + 300, y + 200)); S.paste((24, 26, 38), (x + 320, y, x + 620, y + 200))
    s60 = rounded(im, 60); s120 = rounded(im, 120)
    S.paste(s60, (x + 30, y + 70), s60); S.paste(s120, (x + 130, y + 40), s120)
    S.paste(s60, (x + 350, y + 70), s60); S.paste(s120, (x + 450, y + 40), s120)
    d.text((x + 640, y + 60), "60 px and 120 px", fill=(60, 60, 70), font=font(26))
    d.text((x + 640, y + 100), "light / dark wallpaper", fill=(110, 110, 120), font=font(22))
S.save(out)
