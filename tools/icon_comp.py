# composite a transparent icon render onto a gradient with a soft drop shadow; opaque renders pass through.
# python3 icon_comp.py in.png out.png <size> <top hex> <bottom hex> [scale] [dx] [dy] [glow hex]
import sys
from PIL import Image, ImageFilter, ImageDraw, ImageChops
src, dst, S = sys.argv[1], sys.argv[2], int(sys.argv[3])
top, bot = sys.argv[4], sys.argv[5]
scale = float(sys.argv[6]) if len(sys.argv) > 6 else 1.0
dx = float(sys.argv[7]) if len(sys.argv) > 7 else 0.0
dy = float(sys.argv[8]) if len(sys.argv) > 8 else 0.0
glow = sys.argv[9] if len(sys.argv) > 9 else None
h = lambda s: tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))
im = Image.open(src).convert("RGBA")
if im.getextrema()[3][0] == 255:            # opaque render
    im.resize((S, S), Image.LANCZOS).convert("RGB").save(dst); sys.exit()
T, B = h(top), h(bot)
bg = Image.new("RGB", (S, S))
px = bg.load()
for y in range(S):                            # vertical gradient with a slight diagonal
    for x in range(S):
        u = min(1, max(0, 0.82 * y / S + 0.18 * x / S))
        px[x, y] = tuple(int(T[k] + (B[k] - T[k]) * u) for k in range(3))
bg = bg.convert("RGBA")
if glow:                                       # soft light pool behind the subject
    g = Image.new("L", (S, S), 0); ImageDraw.Draw(g).ellipse((S * 0.12, S * 0.08, S * 0.88, S * 0.84), fill=150)
    g = g.filter(ImageFilter.GaussianBlur(S * 0.12))
    bg = Image.composite(Image.new("RGBA", (S, S), h(glow) + (255,)), bg, g)
# drop tiny floating specks (stray sub-pixel parts) by keeping only large alpha islands
try:
    import numpy as np, scipy.ndimage as ndi
    A_ = np.array(im)
    lab, k = ndi.label(A_[..., 3] > 8)
    if k > 1:
        sizes = ndi.sum(np.ones_like(lab), lab, range(1, k + 1))
        keep = np.isin(lab, [i + 1 for i, z in enumerate(sizes) if z >= 0.0005 * lab.size])
        A_[..., 3] = np.where(keep, A_[..., 3], 0)
        im = Image.fromarray(A_, "RGBA")
except ImportError:
    pass
n = int(S * scale)
im = im.resize((n, n), Image.LANCZOS)
ox, oy = int((S - n) / 2 + dx * S), int((S - n) / 2 + dy * S)
a = im.split()[3]
sh = Image.new("L", (S, S), 0); sh.paste(a, (ox + int(0.015 * S), oy + int(0.035 * S)))
sh = sh.filter(ImageFilter.GaussianBlur(S * 0.03)).point(lambda v: int(v * 0.42))
bg = Image.composite(Image.new("RGBA", (S, S), (10, 8, 12, 255)), bg, sh)
bg.alpha_composite(im, (ox, oy))
bg.convert("RGB").save(dst)
