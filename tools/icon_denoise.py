# OIDN pass for icon renders: python3 icon_denoise.py render.png auxdir out.png
# denoises the display-referred (LDR) colour, premultiplied by alpha, with the albedo + normal passes Blender wrote.
import sys, os, subprocess, numpy as np, OpenEXR
from PIL import Image
src, aux, dst = sys.argv[1:4]
OIDN = os.environ.get("OIDN", "/tmp/oidn_inst/bin/oidnDenoise")
def rd_exr(p):
    f = OpenEXR.File(p); ch = f.channels()
    k = list(ch.keys())
    if "RGB" in ch: return np.asarray(ch["RGB"].pixels, np.float32)[..., :3]
    if "RGBA" in ch: return np.asarray(ch["RGBA"].pixels, np.float32)[..., :3]
    return np.stack([np.asarray(ch[c].pixels, np.float32) for c in (("R", "G", "B") if "R" in ch else ("X", "Y", "Z"))], -1)
def wpfm(p, a):
    a = np.ascontiguousarray(a[::-1].astype("<f4"))
    with open(p, "wb") as f: f.write(b"PF\n%d %d\n-1.0\n" % (a.shape[1], a.shape[0])); f.write(a.tobytes())
def rpfm(p):
    with open(p, "rb") as f:
        f.readline(); w, h = map(int, f.readline().split()); f.readline()
        return np.frombuffer(f.read(), "<f4").reshape(h, w, 3)[::-1]
im = np.asarray(Image.open(src).convert("RGBA"), np.float32) / 255.0 if Image.open(src).mode != "RGBA;16" else None
I = Image.open(src)
arr = np.array(I)
mx = 65535.0 if arr.dtype == np.uint16 or arr.max() > 255 else 255.0
arr = arr.astype(np.float32) / mx
if arr.shape[2] == 3: arr = np.concatenate([arr, np.ones_like(arr[..., :1])], -1)
rgb, al = arr[..., :3], arr[..., 3:4]
pre = rgb * al
albp = [f for f in os.listdir(aux) if f.startswith("albedo_")][0]; nrmp = [f for f in os.listdir(aux) if f.startswith("normal_")][0]
alb = np.clip(rd_exr(os.path.join(aux, albp)), 0, 1); nrm = rd_exr(os.path.join(aux, nrmp))
t = "/tmp/icdn_%d" % os.getpid(); os.makedirs(t, exist_ok=True)
wpfm(t + "/c.pfm", pre); wpfm(t + "/a.pfm", alb); wpfm(t + "/n.pfm", nrm)
subprocess.run([OIDN, "--ldr", t + "/c.pfm", "--alb", t + "/a.pfm", "--nrm", t + "/n.pfm", "-q", "high", "-o", t + "/o.pfm"],
               check=True, env=dict(os.environ, LD_LIBRARY_PATH="/tmp/oidn_inst/lib"), stdout=subprocess.DEVNULL)
out = np.clip(rpfm(t + "/o.pfm"), 0, 1)
a = np.clip(al, 0, 1)
straight = np.where(a > 1e-4, out / np.maximum(a, 1e-4), 0)
res = np.concatenate([np.clip(straight, 0, 1), a], -1)
Image.fromarray((res * 255 + 0.5).astype(np.uint8), "RGBA").save(dst)
