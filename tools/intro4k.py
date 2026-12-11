# Lahza intro (build 29+): the themed camera assembles itself piece by piece, with its internals shown before they are
# enclosed (circuit board + screws, lens barrel with glass elements and iris, leaf shutter, film pack, eject rollers and
# gears, flash capacitor and tube), macro close-ups with shallow depth of field, then a pull back to the finished camera,
# a test shot, the whole print slides out and develops from blank to the photo (no wordmark).
# Original model built in code on top of tools/realbody.py (same camera, same materials). Blender 4.2, Cycles.
# Usage: blender -b -P tools/intro4k.py -- <variant> <outdir> <W> <H> <samples> <fstart> <fend> <fstep>
# Writes <outdir>/<frame:04d>.png, <outdir>/events.json (sound / haptic events), <outdir>/timing.txt.
import bpy, sys, os, math, json, time, random
from mathutils import Vector, Euler, Matrix

A = sys.argv[sys.argv.index("--") + 1:]
VAR = A[0] if A else "funny"
OUT = A[1] if len(A) > 1 else "/tmp/intro"
W, H = (int(A[2]), int(A[3])) if len(A) > 3 else (540, 960)
SAMPLES = int(A[4]) if len(A) > 4 else 16
F0, F1, FS = (int(A[5]), int(A[6]), int(A[7])) if len(A) > 7 else (1, 690, 30)
ADAPT = float(A[8]) if len(A) > 8 else 0.04   # Cycles adaptive noise threshold; OIDN cleans the rest
FPS = 30
DURATION = 23.0
NFRAMES = int(DURATION * FPS)
os.makedirs(OUT, exist_ok=True)
HERE = os.path.dirname(os.path.abspath(__file__))
THEME = VAR
# every camera ends on its own original sample print (sample_<camera>.jpg), the first four keep their launch photos
PHOTO = {"funny": "sample_puppy", "luxury": "sample_fireworks", "rage": "sample_lantern", "love": "sample_cafe",
         "chill": "sample_beach", "ramadan": "sample_lantern", "birthday": "sample_birthday", "newyear": "sample_fireworks"}.get(VAR, "sample_" + VAR)
PHOTO_PATH = os.path.join(HERE, "..", "app", "Lahza", "Resources", PHOTO + ".jpg")

# ---------------------------------------------------------------- the camera from realbody.py (model + materials only)
src = open(os.path.join(HERE, "realbody.py")).read()
cut = src.index("# ---------------------------------------------------------------- light")
sys.argv = [sys.argv[0], "--", THEME, "/tmp/rb_unused", str(SAMPLES), "100"]
G = {"__name__": "realbody"}
exec(compile(src[:cut], "realbody.py", "exec"), G)
sc = bpy.context.scene
slab, disc, knurl, mat, put, coll = G["slab"], G["disc"], G["knurl"], G["mat"], G["put"], G["coll"]
brushed, turned, text, sphere = G["brushed"], G["turned"], G["text"], G["sphere"]
M, COLL, BH, WIN, INNER = G["M"], G["COLL"], G["BH"], G["WIN"], G["INNER"]
SHUT, DIAL, ALBUM, FLIP, KN, FLASH, LUG, SLOT, CR, LIFT, T = (G[k] for k in
    ("SHUT", "DIAL", "ALBUM", "FLIP", "KN", "FLASH", "LUG", "SLOT", "CR", "LIFT", "T"))
srgb = G["srgb"]

# film-only body tweaks: under the film's brighter key light some velvet faces wash out (Christmas read salmon, not the
# app's deep red 0xB3232F), so deepen the base colour and cut the sheen/specular haze for those cameras only
FILM_FACE = {"christmas": ((0.245, 0.003, 0.006), 0.0, 0.2)}   # test frame 600 at 0.36 read (213,49,61); target 0xB3232F
if THEME in FILM_FACE:
    _col, _sheen, _spec = FILM_FACE[THEME]
    for _m in bpy.data.materials:
        if _m.name.split(".")[0] == "face" and _m.use_nodes and "Principled BSDF" in _m.node_tree.nodes:
            _b = _m.node_tree.nodes["Principled BSDF"]; _b.inputs["Base Color"].default_value = (*_col, 1)
            G["setin"](_b, ("Sheen Weight", "Sheen"), _sheen); G["setin"](_b, ("Specular IOR Level", "Specular"), _spec)

def objs(cname):
    return list(COLL[cname].objects) if cname in COLL else []

def apply_mod(o, name):
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o], selected_editable_objects=[o]):
        bpy.ops.object.modifier_apply(modifier=name)

def delete(os_):
    for o in os_:
        bpy.data.objects.remove(o, do_unlink=True)

# window bezel / lip: bake the holes, drop helper planes and the pressed shutter
for o in objs("bezel"):
    if "hole" in o.modifiers: apply_mod(o, "hole")
for c in ("cutters", "topcatch", "facecatch", "wall", "shutter_down"): delete(objs(c))

# the body shell becomes an open tray so the internals can go in before the face closes over them
frame = [o for o in objs("plate") if o.name == "frame"][0]
cav = slab("cavity", "cutters", M["black"], 0.5, BH / 2, 0.94, BH - 0.06, max(0.02, CR - 0.03), 0.22, front=-0.05, edge=0.0)
bm = frame.modifiers.new("cav", "BOOLEAN"); bm.operation = "DIFFERENCE"; bm.object = cav
try: bm.solver = "EXACT"
except Exception: pass
apply_mod(frame, "cav"); delete([cav])

# the flip knob is modelled away from the body: move it onto its track
dx, dz = (FLIP[0] - FLIP[2] / 2 + 0.05) - KN[0], KN[1] - FLIP[1]
for o in objs("flipknob"): o.location.x += dx; o.location.z += dz

# sort the plate: face screws (with their slots), nameplate, everything else rides on the face panel
plate = [o for o in objs("plate") if o is not frame]
screws = [o for o in plate if o.name.split(".")[0] == "screw"]
slots = [o for o in plate if o.name.split(".")[0] == "slot"]
name_parts = [o for o in plate if o.name.split(".")[0] in ("nameplate", "ledring", "ledlens") or (o.type == "FONT" and o.data.body == "lahza")]
face_parts = [o for o in plate if o not in screws and o not in slots and o not in name_parts]
known = {"plate", "bezel", "shutter_up", "dial", "album", "fliptrack", "flipknob", "flash", "strap", "top", "cutters"}
for cname in COLL:
    if cname not in known: face_parts += objs(cname)

# ---------------------------------------------------------------- extra materials
def m_(name, col, **k): return mat(name, col, **k)
MI = {
    "pcb": mat("pcb", 0x1E5A3C, rough=0.42, coat=0.45, noise=(600, 0.04)),
    "chip": mat("chip", 0x121214, rough=0.35, noise=(900, 0.03)),
    "smd": mat("smd", 0xB89B6A, rough=0.4),
    "copper": mat("copper", 0xB8733E, rough=0.22, metal=1.0),
    "plastic": mat("plastic", 0x19191B, rough=0.48, noise=(800, 0.05)),
    "frost": mat("frost", 0x8C9298, rough=0.35, coat=0.2),
    "label": mat("label", 0xE9E4D8, rough=0.55),
    "blade": mat("blade", 0x2A2B2F, rough=0.24, metal=0.92, noise=(1400, 0.03)),
    "coat": mat("coatglass", (0.86, 0.93, 1.0, 1), rough=0.0, transmission=1.0),
    "sleeve": mat("sleeve", 0x1A1F2E, rough=0.3, coat=0.6),
    "flex": mat("flex", 0xC27A1E, rough=0.35, coat=0.4),
    "ivory": mat("ivory", 0xEDEAE2, rough=0.5),
    "backdrop": mat("backdrop", (0.018, 0.018, 0.02, 1), rough=0.7),
}
MI["steel"], MI["chrome"], MI["gold"], MI["rubber"], MI["alu"] = M["steel"], M["chrome"], M["gold"], M["rubber"], M["alu"]
L = "internals"

def cyl(name, m, x, y, r, depth, front, verts=64, axis="Y", x1=None):
    """cylinder; axis Y: centre (x, y) app coords, from Y=front to front+depth. axis X: from x to x1 at app y, Y=front."""
    if axis == "Y":
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=(x, front + depth / 2, -y), rotation=(math.pi / 2, 0, 0))
    else:
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=abs(x1 - x), location=((x + x1) / 2, front, -y), rotation=(0, math.pi / 2, 0))
    o = bpy.context.object; o.name = name
    mod = o.modifiers.new("bev", "BEVEL"); mod.width = min(0.002, r * 0.1); mod.segments = 3; mod.limit_method = "ANGLE"
    bpy.ops.object.shade_smooth()
    return put(o, L, m)

def ring(name, m, x, y, ro, ri, depth, front, verts=96):
    o = cyl(name, m, x, y, ro, depth, front, verts)
    c = cyl("rc", m, x, y, ri, depth + 0.05, front - 0.025, verts)
    b = o.modifiers.new("hole", "BOOLEAN"); b.operation = "DIFFERENCE"; b.object = c
    try: b.solver = "EXACT"
    except Exception: pass
    apply_mod(o, "hole"); delete([c])
    return o

def helix(name, m, x, y, r, y0, y1, turns, wire, axis="Y"):
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = wire; cu.bevel_resolution = 3
    sp = cu.splines.new("POLY"); n = int(turns * 24); sp.points.add(n)
    for i in range(n + 1):
        a = 2 * math.pi * turns * i / n; s = y0 + (y1 - y0) * i / n
        if axis == "Y": sp.points[i].co = (x + r * math.cos(a), s, -y + r * math.sin(a), 1)
        else: sp.points[i].co = (s, x + r * math.cos(a), -y + r * math.sin(a), 1)   # axis X: x = Y position here
    o = bpy.data.objects.new(name, cu); sc.collection.objects.link(o)
    return put(o, L, m)

def iscrew(x, y, front, d=0.026, m=None):
    """a small machine screw facing the camera (head front at Y=front), with a threaded shank behind"""
    m = m or MI["steel"]
    parts = [disc("iscrew", L, m, x, y, d / 2, d * 0.28, front=front, edge=d * 0.1, verts=48)]
    s1 = slab("islot", L, M["black"], x, y, d * 0.72, d * 0.14, d * 0.05, 0.002, front=front - 0.0006, edge=0.0003)
    s2 = slab("islot", L, M["black"], x, y, d * 0.14, d * 0.72, d * 0.05, 0.002, front=front - 0.0006, edge=0.0003)
    parts += [s1, s2, cyl("ishank", m, x, y, d * 0.22, d * 1.4, front + d * 0.28, verts=24)]
    for k in range(5):
        bpy.ops.mesh.primitive_torus_add(major_radius=d * 0.22, minor_radius=d * 0.05, location=(x, front + d * (0.42 + 0.24 * k), -y), rotation=(math.pi / 2, 0, 0))
        parts.append(put(bpy.context.object, L, m))
    return parts

# ---------------------------------------------------------------- internals (original design)
rnd = random.Random(29)
# circuit board with chips, passives, traces, pads and a flex cable to the lens
PCB = (0.5, 1.15, 0.80, 0.32)
pcb = [slab("pcb", L, MI["pcb"], PCB[0], PCB[1], PCB[2], PCB[3], 0.02, 0.012, front=0.15, edge=0.0015)]
for (cx, cy, w_, h_) in ((0.33, 1.12, 0.12, 0.12), (0.6, 1.17, 0.08, 0.08), (0.76, 1.08, 0.06, 0.1), (0.46, 1.25, 0.1, 0.04)):
    pcb.append(slab("chip", L, MI["chip"], cx, cy, w_, h_, 0.004, 0.008, front=0.142, edge=0.0012))
    for k in range(int(w_ / 0.012)):                     # gull-wing legs along two edges
        for sy in (-1, 1):
            pcb.append(slab("leg", L, MI["chrome"], cx - w_ / 2 + 0.008 + k * 0.012, cy + sy * (h_ / 2 + 0.004), 0.004, 0.008, 0.001, 0.002, front=0.147, edge=0.0004))
for k in range(46):
    x, y = rnd.uniform(0.13, 0.87), rnd.uniform(1.01, 1.29)
    if any(abs(x - cx) < w_ / 2 + 0.02 and abs(y - cy) < h_ / 2 + 0.02 for (cx, cy, w_, h_) in ((0.33, 1.12, 0.12, 0.12), (0.6, 1.17, 0.08, 0.08), (0.76, 1.08, 0.06, 0.1), (0.46, 1.25, 0.1, 0.04))): continue
    o = slab("smd", L, MI["smd"] if k % 3 else MI["chip"], x, y, 0.014, 0.007, 0.001, 0.004, front=0.146, edge=0.0006)
    o.rotation_euler[1] = rnd.choice((0, math.pi / 2)); pcb.append(o)
for k in range(34):
    x, y = rnd.uniform(0.13, 0.87), rnd.uniform(1.0, 1.3)
    hz = rnd.random() < 0.5
    pcb.append(slab("trace", L, MI["gold"], x, y, rnd.uniform(0.04, 0.16) if hz else 0.0028, 0.0028 if hz else rnd.uniform(0.03, 0.1), 0.001, 0.0006, front=0.1494, edge=0.0002))
for k in range(12):
    pcb.append(disc("pad", L, MI["gold"], 0.14 + k * 0.066, 1.295, 0.008, 0.0008, front=0.1492, edge=0.0002, verts=24))
pcb.append(cyl("elcap", MI["sleeve"], 0.2, 1.22, 0.022, 0.05, 0.1, verts=48))
pcb.append(disc("elcaptop", L, MI["alu"], 0.2, 1.22, 0.0215, 0.002, front=0.0985, edge=0.0005, verts=48))
flex = slab("flex", L, MI["flex"], 0.5, 0.9, 0.12, 0.2, 0.004, 0.002, front=0.135, edge=0.0005)
springs = [helix("bspring", MI["chrome"], 0.15 + 0.07 * i, 1.04, 0.016, 0.105, 0.145, 6, 0.0024) for i in range(2)]
pcb_screws = [iscrew(x, y, 0.138) for (x, y) in ((0.14, 1.02), (0.86, 1.02), (0.14, 1.28), (0.86, 1.28))]

# lens barrel: outer tube, knurled focus ring with engraved scale, three glass elements on rings, a seven-blade iris
LC = (0.5, 0.62)
barrel = [ring("barrel", brushed("barrelm", 0x2A2B2E, rough=0.34), LC[0], LC[1], 0.17, 0.138, 0.13, 0.03)]
barrel.append(ring("barrelcollar", MI["chrome"], LC[0], LC[1], 0.176, 0.15, 0.006, 0.026))
focus = [ring("focusring", MI["alu"], LC[0], LC[1], 0.185, 0.155, 0.03, 0.035),
         knurl("focusknurl", L, MI["alu"], LC[0], LC[1], 0.185, 0.026, 0.037, n=140, h=0.0035)]
for k, s in enumerate(("0.3", "0.6", "1", "2", "5", "INF")):
    a = math.radians(200 + k * 28)
    o = text(s, L, M["engrave"], LC[0] + 0.168 * math.cos(a), LC[1] - 0.168 * math.sin(a), 0.016, 0.0335, extrude=0.0004)
    o.rotation_euler[1] = -a - math.pi / 2 + math.pi; focus.append(o)
glass = []
for k, (yy, r_, fl) in enumerate(((0.045, 0.128, 0.16), (0.085, 0.118, 0.22), (0.125, 0.11, 0.3))):
    el = [sphere("element", L, MI["coat"], LC[0], LC[1], r_, yy - r_ * fl, flat=fl, seg=64),
          ring("retainer", MI["chrome"], LC[0], LC[1], r_ + 0.008, r_ - 0.006, 0.004, yy + r_ * fl * 0.2)]
    glass.append(el)
blades = []
for i in range(7):
    ph = 2 * math.pi * i / 7
    px, py = LC[0] + 0.122 * math.cos(ph), LC[1] - 0.122 * math.sin(ph)
    tx, ty = -math.sin(ph), -math.cos(ph)                  # tangent in app coords
    o = slab("blade", L, MI["blade"], px + tx * 0.042 - math.cos(ph) * 0.012, py + ty * 0.042 + math.sin(ph) * 0.012, 0.09, 0.032, 0.014, 0.0014, front=0.062 + i * 0.0003, edge=0.0004)
    o.rotation_euler[1] = ph - math.pi / 2
    pv = disc("bladepin", L, MI["chrome"], px, py, 0.006, 0.003, front=0.061, edge=0.0008, verts=24)
    blades.append(([o, pv], (px, py)))

# leaf shutter unit on the front of the barrel: housing ring, five leaves, a solenoid with a copper coil, return spring
shut_unit = [ring("shutring", brushed("shutm", 0x3A3B40, rough=0.3), LC[0], LC[1], 0.215, 0.13, 0.012, 0.012),
             cyl("solenoid", MI["steel"], 0.74, 0.43, 0.022, 0.03, 0.006, verts=48),
             cyl("coil", MI["copper"], 0.74, 0.43, 0.025, 0.018, 0.012, verts=48),
             helix("rspring", MI["chrome"], 0.27, 0.43, 0.008, 0.012, 0.03, 7, 0.0016)]
for k in range(4):
    shut_unit.append(iscrew(LC[0] + 0.195 * math.cos(math.pi / 4 + k * math.pi / 2), LC[1] - 0.195 * math.sin(math.pi / 4 + k * math.pi / 2), 0.0095, d=0.016))
shut_unit = [p for x in shut_unit for p in (x if isinstance(x, list) else [x])]
leaves = []
for i in range(5):
    ph = 2 * math.pi * i / 5 + 0.3
    px, py = LC[0] + 0.16 * math.cos(ph), LC[1] - 0.16 * math.sin(ph)
    o = slab("leaf", L, mat("leafm", 0x1A1B1E, rough=0.2, metal=0.9, noise=(1400, 0.03)), px - math.cos(ph) * 0.045, py + math.sin(ph) * 0.045, 0.11, 0.05, 0.022, 0.0012, front=0.0095 - i * 0.0002, edge=0.0003)
    o.rotation_euler[1] = ph
    leaves.append(([o], (px, py)))

# film pack: black plastic cartridge with a frosted window and a label
FP = (0.45, 1.545, 0.72, 0.33)
film = [slab("filmpack", L, MI["plastic"], FP[0], FP[1], FP[2], FP[3], 0.015, 0.11, front=0.045, edge=0.004),
        slab("filmwin", L, MI["frost"], FP[0] - 0.06, FP[1] - 0.02, 0.52, 0.2, 0.01, 0.003, front=0.0435, edge=0.001),
        slab("filmlabel", L, MI["label"], FP[0] + 0.27, FP[1] + 0.02, 0.12, 0.26, 0.006, 0.002, front=0.0436, edge=0.0005),
        text("10", L, M["black"], FP[0] + 0.27, FP[1] - 0.06, 0.05, 0.0428, extrude=0.0005),
        text("EXP", L, M["black"], FP[0] + 0.27, FP[1] + 0.0, 0.02, 0.0428, extrude=0.0004),
        text("ISO 640", L, M["black"], FP[0] + 0.27, FP[1] + 0.08, 0.016, 0.0428, extrude=0.0004)]
for k in range(5):
    film.append(slab("rib", L, MI["plastic"], FP[0] - 0.3 + k * 0.03, FP[1] + 0.12, 0.012, 0.05, 0.003, 0.004, front=0.041, edge=0.001))
# eject rollers (rubber on steel axles) and the gear train that drives them, plus a small motor
RY = 1.80
rollers = [[cyl("roller", MI["rubber"], 0.13, RY, 0.019, 0, 0.035, verts=64, axis="X", x1=0.83),
            cyl("axle", MI["steel"], 0.10, RY, 0.006, 0, 0.035, verts=24, axis="X", x1=0.86)],
           [cyl("roller", MI["rubber"], 0.13, RY, 0.019, 0, 0.075, verts=64, axis="X", x1=0.83),
            cyl("axle", MI["steel"], 0.10, RY, 0.006, 0, 0.075, verts=24, axis="X", x1=0.86)]]
for rl in rollers:      # grip ridges so the turning reads
    for k in range(18):
        a = 2 * math.pi * k / 18; Yc = rl[0].location.y
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0.48, Yc + 0.0195 * math.sin(a), -RY + 0.0195 * math.cos(a)), rotation=(-a, 0, 0))
        o = bpy.context.object; o.scale = (0.68, 0.003, 0.002); rl.append(put(o, L, MI["rubber"]))
GEARS = [((0.9, 1.72), 0.04, 26), ((0.9, 1.65), 0.03, 20), ((0.86, 1.80), 0.022, 14)]
gears = []
for (gx, gy), r_, n in GEARS:
    g_ = [disc("gear", L, MI["alu"], gx, gy, r_, 0.008, front=0.03, edge=0.001),
          knurl("teeth", L, MI["alu"], gx, gy, r_ + 0.004, 0.008, 0.03, n=n, h=0.006),
          disc("hub", L, MI["chrome"], gx, gy, r_ * 0.3, 0.012, front=0.026, edge=0.001, verts=32)]
    for k in range(5):     # spokes as cut-outs read better as dark slots
        a = 2 * math.pi * k / 5
        o = slab("spoke", L, M["black"], gx + r_ * 0.6 * math.cos(a), gy - r_ * 0.6 * math.sin(a), r_ * 0.35, r_ * 0.18, r_ * 0.08, 0.002, front=0.0295, edge=0.0004)
        o.rotation_euler[1] = a; g_.append(o)
    gears.append(g_)
motor = [cyl("motor", MI["steel"], 0.13, 1.70, 0.035, 0.07, 0.06, verts=64),
         disc("motorcap", L, MI["copper"], 0.13, 1.70, 0.03, 0.004, front=0.058, edge=0.001)]
# flash: storage capacitor, xenon tube in a polished reflector, trigger coil
flashint = [cyl("cap", MI["sleeve"], 0.61, 0.2, 0.04, 0, 0.1, verts=64, axis="X", x1=0.86),
            cyl("capend", MI["alu"], 0.858, 0.2, 0.041, 0, 0.1, verts=64, axis="X", x1=0.868),
            cyl("capband", MI["ivory"], 0.66, 0.2, 0.0405, 0, 0.1, verts=64, axis="X", x1=0.672)]
for k in (-1, 1): flashint.append(cyl("lead", MI["chrome"], 0.6, 0.2 + k * 0.015, 0.002, 0, 0.1, verts=12, axis="X", x1=0.61))
fx = FLASH[0] + FLASH[2] / 2
tubeY = 0.055
fl_y = -LIFT + 0.048
flashtube = [cyl("xenon", M["glass"], fx - 0.07, fl_y, 0.009, 0, tubeY, verts=32, axis="X", x1=fx + 0.07),
             cyl("xenonfill", mat("xe", (0.7, 0.8, 1.0, 1), rough=0.1, emission=((0.6, 0.75, 1.0, 1), 0.0)), fx - 0.065, fl_y, 0.0035, 0, tubeY, verts=16, axis="X", x1=fx + 0.065),
             cyl("tubeend", MI["chrome"], fx - 0.078, fl_y, 0.0105, 0, tubeY, verts=24, axis="X", x1=fx - 0.068),
             cyl("tubeend", MI["chrome"], fx + 0.068, fl_y, 0.0105, 0, tubeY, verts=24, axis="X", x1=fx + 0.078),
             helix("trig", MI["copper"], fx, fl_y, 0.006, fx + 0.08, fx + 0.1, 6, 0.0012, axis="X")]
refl = cyl("reflector", MI["chrome"], fx - 0.08, fl_y, 0.028, 0, tubeY + 0.012, verts=64, axis="X", x1=fx + 0.08)
rc = slab("rc", "cutters", M["black"], fx, fl_y, 0.3, 0.1, 0.0, 0.06, front=tubeY + 0.012 - 0.06, edge=0.0)
b_ = refl.modifiers.new("half", "BOOLEAN"); b_.operation = "DIFFERENCE"; b_.object = rc
try: b_.solver = "EXACT"
except Exception: pass
apply_mod(refl, "half"); delete([rc]); flashtube.append(refl)

# viewfinder screen (lights up with the scene) and a glass pane in front of it
def plane(name, m, x, y, w_, h_, front):
    bpy.ops.mesh.primitive_plane_add(size=1, location=(x, front, -y), rotation=(math.pi / 2, 0, 0))
    o = bpy.context.object; o.name = name; o.scale = (w_, h_, 1); bpy.ops.object.transform_apply(scale=True)
    return put(o, L, m)

photo_img = bpy.data.images.load(PHOTO_PATH) if os.path.exists(PHOTO_PATH) else None
def photo_nodes(nt, aspect):
    """image node cropped (centre) to a window of aspect w/h"""
    tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); im = nt.nodes.new("ShaderNodeTexImage")
    im.image = photo_img; im.extension = "EXTEND"
    if photo_img:
        iw, ih = photo_img.size[0] or 1, photo_img.size[1] or 1
        ia = iw / ih
        sx, sy = (aspect / ia, 1.0) if ia > aspect else (1.0, ia / aspect)
        mp.inputs["Scale"].default_value = (sx, sy, 1); mp.inputs["Location"].default_value = ((1 - sx) / 2, (1 - sy) / 2, 0)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], im.inputs["Vector"])
    return im

scr_m = bpy.data.materials.new("screen"); scr_m.use_nodes = True; nt = scr_m.node_tree
for n in list(nt.nodes): nt.nodes.remove(n)
outn = nt.nodes.new("ShaderNodeOutputMaterial"); emn = nt.nodes.new("ShaderNodeEmission")
im = photo_nodes(nt, INNER[2] / INNER[3]); nt.links.new(im.outputs["Color"], emn.inputs["Color"])
emn.inputs["Strength"].default_value = 0.0; nt.links.new(emn.outputs["Emission"], outn.inputs["Surface"])
SCREEN_STRENGTH = emn.inputs["Strength"]
screen = plane("screen", scr_m, INNER[0] + INNER[2] / 2, INNER[1] + INNER[3] / 2, INNER[2], INNER[3], -0.0047)
pane = plane("pane", mat("pane", (0.97, 0.98, 1.0, 1), rough=0.015, transmission=1.0), INNER[0] + INNER[2] / 2, INNER[1] + INNER[3] / 2, INNER[2] + 0.01, INNER[3] + 0.01, -0.033)

# flash burst: an emitter in front of the fresnel window (invisible when off) and a light
fb_m = bpy.data.materials.new("burst"); fb_m.use_nodes = True; nt = fb_m.node_tree
for n in list(nt.nodes): nt.nodes.remove(n)
o_ = nt.nodes.new("ShaderNodeOutputMaterial"); tr = nt.nodes.new("ShaderNodeBsdfTransparent"); e_ = nt.nodes.new("ShaderNodeEmission")
e_.inputs["Color"].default_value = (1.0, 0.97, 0.92, 1); e_.inputs["Strength"].default_value = 0.0
ad = nt.nodes.new("ShaderNodeAddShader"); nt.links.new(tr.outputs[0], ad.inputs[0]); nt.links.new(e_.outputs[0], ad.inputs[1]); nt.links.new(ad.outputs[0], o_.inputs["Surface"])
BURST = e_.inputs["Strength"]
burst = plane("burst", fb_m, fx + 0.006, fl_y, FLASH[2] * 0.7, 0.055, 0.0055)
fl_light = bpy.data.lights.new("flashlight", "AREA"); fl_light.size = 0.15; fl_light.energy = 0.0; fl_light.color = (1.0, 0.97, 0.92)
fl_lo = bpy.data.objects.new("flashlight", fl_light); sc.collection.objects.link(fl_lo); fl_lo.location = (fx, -0.05, -fl_y)
fl_lo.rotation_euler = (-math.pi / 2, 0, 0)

# the print: cream card, square picture window (0.88 W, 0.06 W from the top), develops blank -> photo. No wordmark.
PW = 0.70; PH = PW * 1.15
SLOT_LINE = SLOT[1] + SLOT[3] / 2 + 0.06 * SLOT[3]          # the slot mouth's line (app y)
P_Y0 = SLOT_LINE - PH / 2                                     # centre when its bottom edge is at the slot line (hidden)
P_Y1 = SLOT_LINE + 0.02 + PH / 2                              # fully out
P_FRONT = -0.014
paper_m = bpy.data.materials.new("paper"); paper_m.use_nodes = True; nt = paper_m.node_tree
pb = nt.nodes["Principled BSDF"]; pb.inputs["Base Color"].default_value = srgb(0xF1ECE0); pb.inputs["Roughness"].default_value = 0.55
G["setin"](pb, ("Coat Weight", "Clearcoat"), 0.15)
def masked(nt, surf_out):
    """transparent above the slot line (world z), so the print appears out of the slot mouth"""
    geo = nt.nodes.new("ShaderNodeNewGeometry"); sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    thr = nt.nodes.new("ShaderNodeValue"); thr.outputs[0].default_value = -SLOT_LINE
    gt = nt.nodes.new("ShaderNodeMath"); gt.operation = "GREATER_THAN"
    nt.links.new(geo.outputs["Position"], sep.inputs[0]); nt.links.new(sep.outputs["Z"], gt.inputs[0]); nt.links.new(thr.outputs[0], gt.inputs[1])
    tr = nt.nodes.new("ShaderNodeBsdfTransparent"); mx = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(gt.outputs[0], mx.inputs[0]); nt.links.new(surf_out, mx.inputs[1]); nt.links.new(tr.outputs[0], mx.inputs[2])
    out = [n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"][0]
    nt.links.new(mx.outputs[0], out.inputs["Surface"])
    return thr.outputs[0]
THR = [masked(nt, pb.outputs[0])]
ph_m = bpy.data.materials.new("printphoto"); ph_m.use_nodes = True; nt = ph_m.node_tree
pb2 = nt.nodes["Principled BSDF"]; pb2.inputs["Roughness"].default_value = 0.22; G["setin"](pb2, ("Coat Weight", "Clearcoat"), 0.5)
im2 = photo_nodes(nt, 1.0)
hs = nt.nodes.new("ShaderNodeHueSaturation"); nt.links.new(im2.outputs["Color"], hs.inputs["Color"])
dev = nt.nodes.new("ShaderNodeValue"); dev.outputs[0].default_value = 0.0
satm = nt.nodes.new("ShaderNodeMapRange"); satm.inputs["To Min"].default_value = 0.15; satm.inputs["To Max"].default_value = 1.0
nt.links.new(dev.outputs[0], satm.inputs["Value"]); nt.links.new(satm.outputs[0], hs.inputs["Saturation"])
grad = nt.nodes.new("ShaderNodeTexGradient"); tc2 = nt.nodes.new("ShaderNodeTexCoord"); nt.links.new(tc2.outputs["UV"], grad.inputs["Vector"])
cr = nt.nodes.new("ShaderNodeValToRGB"); cr.color_ramp.elements[0].color = (0.84, 0.82, 0.73, 1); cr.color_ramp.elements[1].color = (0.67, 0.74, 0.78, 1)
nt.links.new(grad.outputs["Fac"], cr.inputs["Fac"])
mixc = nt.nodes.new("ShaderNodeMix"); mixc.data_type = "RGBA"
nt.links.new(dev.outputs[0], mixc.inputs["Factor"]); nt.links.new(cr.outputs["Color"], mixc.inputs[6]); nt.links.new(hs.outputs["Color"], mixc.inputs[7])
nt.links.new(mixc.outputs[2], pb2.inputs["Base Color"])
THR.append(masked(nt, pb2.outputs[0]))
DEVELOP = dev.outputs[0]
print_parts = [slab("print", L, paper_m, 0.5, P_Y0, PW, PH, 0.006, 0.006, front=P_FRONT, edge=0.0015)]
ptop = P_Y0 - PH / 2
print_parts.append(plane("printphoto", ph_m, 0.5, ptop + 0.06 * PW + 0.44 * PW, 0.88 * PW, 0.88 * PW, P_FRONT - 0.0003))

# ---------------------------------------------------------------- groups, timeline, events
EV = []
def ev(t, sound, feel): EV.append({"t": round(t, 3), "sound": sound, "feel": feel})

def ease_back(u, s=1.5):
    c3 = s + 1; return 1 + c3 * (u - 1) ** 3 + s * (u - 1) ** 2
def smooth(u): u = min(1, max(0, u)); return u * u * (3 - 2 * u)
def smoother(u): u = min(1, max(0, u)); return u ** 3 * (u * (6 * u - 15) + 10)
def flat(L_):
    out = []
    for x in L_: out += flat(x) if isinstance(x, (list, tuple)) else [x]
    return out

GROUPS = []
class Grp:
    def __init__(self, name, parts, pivot):
        self.e = bpy.data.objects.new(name, None); sc.collection.objects.link(self.e)
        self.pivot = Vector(pivot); self.e.location = self.pivot; self.e.rotation_mode = "XYZ"
        bpy.context.view_layer.update()
        inv = self.e.matrix_world.inverted()
        for o in flat(parts):
            o.parent = self.e; o.matrix_parent_inverse = inv
        self.tracks = []; self.spins = []; self.custom = None; GROUPS.append(self)
    def fly(self, t0, t1, off=(0, 0, 0), rot=(0, 0, 0), s=1.5, hide=True, sound=None, feel=None):
        self.tracks.append((t0, t1, Vector(off), Vector(rot), s, hide))
        if sound: ev(t1 - 0.04, sound, feel or sound)
        return self
    def spin(self, ts, axis, rate, te=1e9):
        self.spins.append((ts, te, axis, rate)); return self
    def pose(self, t):
        loc, rot, scl = self.pivot.copy(), Vector((0, 0, 0)), 1.0
        for (t0, t1, off, r, s, hide) in self.tracks:
            u = (t - t0) / (t1 - t0)
            k = 1.0 if u <= 0 else (0.0 if u >= 1 else 1 - ease_back(u, s))
            loc += off * k; rot += r * k
            if hide and t < t0 - 0.12: scl = 0.0
        for (ts, te, ax, rate) in self.spins:
            if t > ts: rot[ax] += rate * (min(t, te) - ts)
        if self.custom: loc, rot, scl = self.custom(t, loc, rot, scl)
        return loc, rot, scl

def app(x, y, Y=0.0): return (x, Y, -y)
D2R = math.radians

# 1. tray (body shell) rises in                                    shot 1: 0.0 - 1.6
Grp("g_tray", [frame], app(0.5, BH / 2, 0.11)).fly(0.15, 1.0, off=(0.0, 0.6, -2.6), rot=(D2R(-35), D2R(25), D2R(10)), s=1.1, sound="snap", feel="snap")
ev(0.15, "whoosh", "whoosh")
# 2. circuit board drops in, four screws turn in                   shot 2: 1.6 - 3.6
Grp("g_pcb", pcb + springs, app(PCB[0], PCB[1], 0.15)).fly(1.62, 2.1, off=(0, -0.7, 0.25), rot=(D2R(30), 0, D2R(-12)), sound="snap", feel="snap")
for i, sp_ in enumerate(pcb_screws):
    t0 = 2.3 + i * 0.27
    hx, hy = [(0.14, 1.02), (0.86, 1.02), (0.14, 1.28), (0.86, 1.28)][i]
    Grp("g_pscrew%d" % i, sp_, app(hx, hy, 0.14)).fly(t0, t0 + 0.42, off=(0, -0.05, 0), rot=(0, D2R(-900), 0), s=0.3, sound="knob_click", feel="knob")
# 3. lens barrel, focus ring, glass elements, iris                  shot 3: 3.6 - 6.4
LCw = app(LC[0], LC[1], 0.09)
Grp("g_barrel", barrel + [flex], LCw).fly(3.6, 4.05, off=(0, -0.9, 0), rot=(0, D2R(120), 0), sound="lens_clunk", feel="lensPop")
Grp("g_focus", focus, LCw).fly(4.15, 4.6, off=(0, -0.5, 0), rot=(0, D2R(-240), 0), s=0.8, sound="knob_click", feel="knob").spin(4.6, 1, 0.25, 6.4)
for k, el in enumerate(glass):
    t0 = 4.55 + k * 0.33
    Grp("g_glass%d" % k, el, LCw).fly(t0, t0 + 0.38, off=(0, -0.55, 0.02), rot=(0, 0, 0), s=0.6, sound="lens_pop" if k == 2 else "pop", feel="lensPop" if k == 2 else "pop")
iris = []
for i, (parts, (px, py)) in enumerate(blades):
    g_ = Grp("g_blade%d" % i, parts, app(px, py, 0.062))
    g_.fly(5.5, 5.75, off=(0, -0.08, 0), rot=(0, D2R(-40), 0), s=0.6)
    def ir(t, loc, rot, scl, _g=g_):
        if 5.85 < t < 6.4: rot[1] += 0.62 * math.sin(math.pi * (t - 5.85) / 0.55)    # closes and opens again
        return loc, rot, scl
    g_.custom = ir; iris.append(g_)
ev(5.72, "speed_click", "knob"); ev(5.9, "set_click", "knob"); ev(6.3, "set_click", "knob")
# 4. leaf shutter unit clicks onto the barrel, leaves flick           shot 4: 6.4 - 7.8
Grp("g_shut", shut_unit, app(LC[0], LC[1], 0.012)).fly(6.42, 6.9, off=(0.0, -0.6, 0.15), rot=(D2R(25), D2R(60), 0), sound="shutter_locked", feel="snap")
for i, (parts, (px, py)) in enumerate(leaves):
    g_ = Grp("g_leaf%d" % i, parts, app(px, py, 0.0095))
    g_.fly(6.42, 6.9, off=(0.0, -0.6, 0.15), rot=(0, D2R(60), 0), s=1.5)
    def lf(t, loc, rot, scl):
        if 7.2 < t < 7.5: rot[1] += 0.75 * math.sin(math.pi * (t - 7.2) / 0.3)
        return loc, rot, scl
    g_.custom = lf
ev(7.2, "shutter_fire", "clack")
# 5. film pack slides in, rollers and gears turn                    shot 5: 7.8 - 9.8
Grp("g_film", film, app(FP[0], FP[1], 0.1)).fly(7.82, 8.6, off=(0, -0.25, -1.1), rot=(D2R(-12), 0, 0), s=0.9, sound="print_slide", feel="printSlide")
ev(7.82, "switch_slide", "whoosh")
for k, rl in enumerate(rollers):
    Grp("g_roll%d" % k, rl, app(0.48, RY, rl[0].location.y)).fly(8.55 + k * 0.12, 8.9 + k * 0.12, off=(0, -0.3, 0.05), s=0.8).spin(9.0, 0, (-1) ** k * 9.0)
for k, ((gx, gy), r_, n) in enumerate(GEARS):
    Grp("g_gear%d" % k, gears[k], app(gx, gy, 0.034)).fly(8.7 + k * 0.08, 9.0 + k * 0.08, off=(0.25, -0.2, 0), rot=(0, D2R(180), 0), s=0.8, sound="knob_click" if k == 0 else None, feel="knob").spin(9.0, 1, (-1) ** k * 0.36 / r_)
Grp("g_motor", motor, app(0.13, 1.70, 0.09)).fly(8.6, 8.95, off=(-0.3, -0.25, 0), s=0.8)
ev(9.0, "motor_whirr", "whirr")
# 6. flash internals: capacitor, xenon tube in its reflector        shot 6: 9.8 - 11.2
Grp("g_cap", flashint, app(0.73, 0.2, 0.1)).fly(9.82, 10.25, off=(0, -0.3, 0.6), rot=(D2R(40), 0, D2R(-20)), sound="snap", feel="snap")
Grp("g_tube", flashtube, app(fx, fl_y, tubeY)).fly(10.3, 10.75, off=(0.1, -0.35, 0.35), rot=(0, 0, D2R(30)), sound="lens_pop", feel="lensPop")
ev(10.95, "sparkle", "sparkle")
# 7. the face closes over the internals, bezel + glass, corner screws  shot 7: 11.2 - 13.2
Grp("g_face", face_parts + [screen], app(0.5, BH / 2, -0.003)).fly(11.3, 11.95, off=(0, -1.6, 0.1), rot=(D2R(8), 0, 0), s=0.8, sound="shutter_clack", feel="clack")
ev(11.3, "whoosh", "whoosh")
bez = objs("bezel")
lip = [o for o in bez if o.name.split(".")[0] == "lip"]
Grp("g_bezel", [o for o in bez if o not in lip], app(WIN[0] + WIN[2] / 2, WIN[1] + WIN[3] / 2, -0.03)).fly(12.0, 12.45, off=(0, -1.0, 0), rot=(0, D2R(90), 0), sound="lens_pop", feel="lensPop")
Grp("g_lip", lip + [pane], app(WIN[0] + WIN[2] / 2, WIN[1] + WIN[3] / 2, -0.031)).fly(12.3, 12.7, off=(0, -0.7, 0), sound="snap", feel="snap")
sc_pairs = []
for s_ in screws:
    sl = min(slots, key=lambda o: (o.location - s_.location).length)
    sc_pairs.append((s_, sl))
for i, (s_, sl) in enumerate(sc_pairs):
    t0 = 12.55 + i * 0.07
    Grp("g_fscrew%d" % i, [s_, sl], tuple(s_.location)).fly(t0, t0 + 0.35, off=(0, -0.06, 0), rot=(0, D2R(-720), 0), s=0.3, sound="counter_tick", feel="knob")
Grp("g_flash", objs("flash"), app(fx, -LIFT / 2, 0.07)).fly(12.5, 12.95, off=(0, 0, 0.9), rot=(0, 0, D2R(15)), sound="snap", feel="snap")
# 8. buttons, dial, album, flip, nameplate, strap, toppers           shot 8: 13.2 - 14.8
Grp("g_shutter", objs("shutter_up"), app(SHUT[0], SHUT[1], -0.03)).fly(13.3, 13.65, off=(0, -0.7, 0), rot=(0, D2R(180), 0), sound="pop", feel="pop")
Grp("g_dial", objs("dial"), app(DIAL[0], DIAL[1], -0.03)).fly(13.45, 13.85, off=(0.6, -0.4, 0), rot=(0, D2R(-300), 0), sound="knob_click", feel="knob")
Grp("g_album", objs("album"), app(ALBUM[0], ALBUM[1], -0.01)).fly(13.6, 13.95, off=(-0.5, -0.4, 0), sound="pop", feel="pop")
Grp("g_flip", objs("fliptrack") + objs("flipknob"), app(FLIP[0], FLIP[1], -0.01)).fly(13.75, 14.1, off=(0.5, -0.3, 0.1), sound="toggle_flip", feel="knob")
Grp("g_name", name_parts, app(0.5, 0.055, -0.009)).fly(13.95, 14.3, off=(0, -0.5, 0.2), sound="snap", feel="snap")
Grp("g_strap", objs("strap"), app(LUG[0], LUG[1], -0.01)).fly(14.0, 14.6, off=(-0.4, -0.2, 0.3), rot=(0, D2R(-80), 0), s=1.2, sound="whoosh", feel="whoosh")
if objs("top"):
    Grp("g_top", objs("top"), app(0.5, -0.1, 0.0)).fly(14.2, 14.65, off=(0, 0, 0.8), s=1.8, sound="sparkle", feel="sparkle")
# 9. reveal (camera), screen on 15.6, test shot: shutter 16.45, flash 16.6
gsh = [g for g in GROUPS if g.e.name == "g_shutter"][0]
def press(t, loc, rot, scl):
    if 16.45 <= t < 16.75: loc[1] += 0.012 * math.sin(math.pi * min(1, (t - 16.45) / 0.3))
    return loc, rot, scl
gsh.custom = press
ev(15.0, "whoosh", "whoosh"); ev(15.85, "chime", "chime")
ev(16.45, "shutter_down", "shutterDown"); ev(16.6, "flash_pop", "flashPop"); ev(16.65, "shutter_clack", "clack")
# 10. eject 17.0 - 19.2, 11. the print comes to you 19.2 - 19.85 and develops 19.85 - 22.2
P_FINAL = Vector((0.5, -2.08, -0.885))
gp = Grp("g_print", print_parts, app(0.5, P_Y0, P_FRONT))
def pr(t, loc, rot, scl):
    if t < 16.9: return loc, rot, 0.0
    if t < 19.2:
        u = smoother((t - 17.0) / 2.2); loc = Vector(app(0.5, P_Y0 + (P_Y1 - P_Y0) * u, P_FRONT)); return loc, rot, 1.0
    out = Vector(app(0.5, P_Y1, P_FRONT)); u = smoother((t - 19.2) / 0.65)
    loc = out.lerp(P_FINAL, u); loc.y -= 0.0
    rot = Vector((0.35 * math.sin(math.pi * u), -0.05 * u, 0.0))
    return loc, rot, 1.0
gp.custom = pr
ev(17.0, "motor_whirr", "whirr"); ev(19.15, "print_slide", "printSlide"); ev(19.5, "whoosh", "whoosh"); ev(22.2, "sparkle", "sparkle"); ev(22.5, "chime", "chime")

def values(t):
    scr = 1.4 * smooth((t - 15.6) / 0.35)
    b = 0.0; fl = 0.0
    if 16.6 <= t < 16.85:
        k = math.exp(-((t - 16.6) / 0.06)); b = 60 * k; fl = 900 * k
    thr = -SLOT_LINE if t < 19.15 else 100.0
    d = smooth((t - 19.85) / 2.35)
    return scr, b, fl, thr, d

# ---------------------------------------------------------------- camera shots (cuts between them)
cd = bpy.data.cameras.new("cam"); cam = bpy.data.objects.new("cam", cd); sc.collection.objects.link(cam); sc.camera = cam
cd.sensor_width = 36; cd.dof.use_dof = True; cd.clip_start = 0.02
cam.rotation_mode = "QUATERNION"
try: cam.cycles.use_motion_blur = False
except Exception: pass
BODY = Vector((0.5, 0.0, -0.95))
SHOTS = [  # t0, t1, move_end, pos0, pos1, tgt0, tgt1, lens, fstop, focus (None = target)
    (0.0, 1.6, 1.6, (2.3, -3.7, 1.1), (1.8, -4.0, 0.7), (0.5, 0.1, -0.95), (0.5, 0.1, -0.95), 50, 5.6, None),
    (1.6, 3.6, 3.6, (1.3, -1.0, -0.78), (1.12, -0.88, -0.95), (0.78, 0.13, -1.05), (0.6, 0.14, -1.15), 70, 5.0, None),
    (3.6, 6.4, 6.4, (1.22, -1.08, -0.22), (0.96, -0.96, -0.42), (0.5, 0.05, -0.62), (0.5, 0.06, -0.62), 70, 5.6, None),
    (6.4, 7.8, 7.8, (0.0, -1.02, -0.28), (0.16, -0.94, -0.46), (0.5, 0.0, -0.62), (0.52, 0.0, -0.64), 70, 5.6, None),
    (7.8, 9.8, 9.8, (1.22, -1.12, -2.26), (1.06, -1.02, -2.1), (0.58, 0.06, -1.68), (0.62, 0.06, -1.72), 70, 5.6, None),
    (9.8, 11.2, 11.2, (1.48, -1.02, 0.36), (1.26, -0.94, 0.2), (0.72, 0.08, -0.1), (0.72, 0.08, -0.08), 70, 5.6, None),
    (11.2, 13.2, 13.2, (1.95, -2.75, 0.25), (1.35, -3.15, -0.25), (0.5, 0.0, -0.95), (0.5, 0.0, -0.95), 50, 4.0, None),
    (13.2, 14.8, 14.8, (1.25, -1.45, -1.15), (1.05, -1.55, -1.45), (0.6, 0.0, -1.42), (0.58, 0.0, -1.5), 70, 4.0, None),
    (14.8, 16.9, 15.95, (1.75, -3.35, 0.45), (0.5, -6.3, -0.95), (0.5, 0.0, -0.95), (0.5, 0.0, -0.95), 70, 5.6, None),
    (16.9, 19.2, 18.6, (0.5, -6.3, -0.95), (0.5, -6.8, -1.35), (0.5, 0.0, -0.95), (0.5, 0.0, -1.62), 70, 5.6, None),
    (19.2, 23.01, 19.85, (0.5, -6.8, -1.35), (0.5, -6.3, -0.95), (0.5, 0.0, -1.62), (0.5, 0.0, -0.95), 70, 2.8, "print"),
]
def camera(t, shot=None):
    s = shot if shot is not None else next(i for i, x in enumerate(SHOTS) if x[0] <= t < x[1] or i == len(SHOTS) - 1)
    t0, t1, tm, p0, p1, g0, g1, lens, fs, foc = SHOTS[s]
    u = smooth((t - t0) / max(0.01, tm - t0))
    pos = Vector(p0).lerp(Vector(p1), u); tgt = Vector(g0).lerp(Vector(g1), u)
    q = (tgt - pos).to_track_quat("-Z", "Y")
    if foc == "print":
        pl, _, _ = gp.pose(t); dist = (pl - pos).length
    else: dist = (tgt - pos).length
    return pos, q, lens, fs, dist, s

# ---------------------------------------------------------------- studio: backdrop, lights, world
bpy.ops.mesh.primitive_plane_add(size=1, location=(0.5, 3.2, -0.9), rotation=(math.pi / 2, 0, 0))
bd = bpy.context.object; bd.scale = (40, 40, 1); put(bd, "studio", MI["backdrop"])
bpy.ops.mesh.primitive_plane_add(size=1, location=(0.5, 0, -3.4))
fl_ = bpy.context.object; fl_.scale = (40, 40, 1); put(fl_, "studio", MI["backdrop"])
world = bpy.data.worlds.new("w"); sc.world = world; world.use_nodes = True
wn = world.node_tree; env = wn.nodes.new("ShaderNodeTexEnvironment")
import glob
hdr = sorted(glob.glob(os.path.join(os.path.dirname(bpy.app.binary_path), "*", "datafiles", "studiolights", "world", "*.exr")))
pick = [h for h in hdr if "studio" in os.path.basename(h)] or hdr
if pick: env.image = bpy.data.images.load(pick[0])
wn.nodes["Background"].inputs["Strength"].default_value = 0.22
wn.links.new(env.outputs["Color"], wn.nodes["Background"].inputs["Color"])
def area(name, loc, size, power, color=(1, 1, 1), tgt=(0.5, 0, -0.95)):
    ld = bpy.data.lights.new(name, "AREA"); ld.size = size; ld.energy = power; ld.color = color
    lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo); lo.location = loc
    e = bpy.data.objects.new(name + "_t", None); sc.collection.objects.link(e); e.location = tgt
    tc = lo.constraints.new("TRACK_TO"); tc.target = e; tc.track_axis = "TRACK_NEGATIVE_Z"; tc.up_axis = "UP_Y"
area("key", (-1.4, -2.6, 1.5), 1.6, 520, (1.0, 0.95, 0.88))
area("fill", (2.9, -2.8, -1.1), 2.6, 190, (0.86, 0.92, 1.0))
area("top", (0.5, -0.9, 3.0), 1.6, 260)
area("rim", (2.4, 1.6, 0.9), 0.9, 320, (1.0, 0.98, 0.95))
area("kick", (-1.7, 1.3, -1.8), 1.0, 180, (0.8, 0.88, 1.0))
area("glow", (0.5, 2.4, -0.9), 3.5, 160, srgb(T["face"])[:3], tgt=(0.5, 3.2, -0.9))   # soft theme-coloured glow on the backdrop
area("macro", (1.1, -1.2, 0.3), 0.6, 60, (1.0, 0.97, 0.93), tgt=(0.5, 0.08, -0.9))      # small spec light for the internals

# ---------------------------------------------------------------- render settings
r = sc.render
r.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = SAMPLES
sc.cycles.use_adaptive_sampling = True; sc.cycles.adaptive_threshold = ADAPT
sc.cycles.use_denoising = True
try: sc.cycles.denoiser = "OPENIMAGEDENOISE"
except Exception: pass
try:
    sc.cycles.denoising_input_passes = "RGB_ALBEDO_NORMAL"; sc.cycles.denoising_prefilter = "ACCURATE"
except Exception: pass
sc.cycles.max_bounces = 5; sc.cycles.transmission_bounces = 6; sc.cycles.glossy_bounces = 3; sc.cycles.diffuse_bounces = 2
sc.cycles.caustics_reflective = False; sc.cycles.caustics_refractive = False; sc.cycles.blur_glossy = 1.0
r.film_transparent = False
r.use_motion_blur = True; r.motion_blur_shutter = 0.4
r.resolution_x, r.resolution_y, r.resolution_percentage = W, H, 100
r.fps = FPS
r.image_settings.file_format = "PNG"; r.image_settings.color_mode = "RGB"; r.image_settings.color_depth = "8"
try: r.use_persistent_data = True
except Exception: pass
sc.view_settings.exposure = -0.15

# ---------------------------------------------------------------- bake keyframes for the frames we render (+ neighbours for motion blur)
frames = list(range(F0, min(F1, NFRAMES) + 1, FS))
need = sorted({x for f in frames for x in (f - 1, f, f + 1) if 1 <= x <= NFRAMES})
tf = lambda f: (f - 1) / FPS
for f in need:
    t = tf(f)
    for g_ in GROUPS:
        loc, rot, scl = g_.pose(t)
        g_.e.location = loc; g_.e.rotation_euler = Euler(rot, "XYZ"); g_.e.scale = (scl, scl, scl)
        g_.e.keyframe_insert("location", frame=f); g_.e.keyframe_insert("rotation_euler", frame=f); g_.e.keyframe_insert("scale", frame=f)
    scr, b, flp, thr, d = values(t)
    SCREEN_STRENGTH.default_value = scr; SCREEN_STRENGTH.keyframe_insert("default_value", frame=f)
    BURST.default_value = b; BURST.keyframe_insert("default_value", frame=f)
    fl_light.energy = flp; fl_light.keyframe_insert("energy", frame=f)
    for th_ in THR: th_.default_value = thr; th_.keyframe_insert("default_value", frame=f)
    DEVELOP.default_value = d; DEVELOP.keyframe_insert("default_value", frame=f)
for idb in [g_.e for g_ in GROUPS] + [scr_m.node_tree, fb_m.node_tree, fl_light, paper_m.node_tree, ph_m.node_tree]:
    ad_ = getattr(idb, "animation_data", None)
    if ad_ and ad_.action:
        for fc in ad_.action.fcurves:
            for kp in fc.keyframe_points: kp.interpolation = "LINEAR"
for g_ in GROUPS:     # scale 0 -> 1 must not blur in from nothing
    ad_ = g_.e.animation_data
    if ad_ and ad_.action:
        for fc in ad_.action.fcurves:
            if fc.data_path == "scale":
                for kp in fc.keyframe_points: kp.interpolation = "CONSTANT"

json.dump(sorted(EV, key=lambda e: e["t"]), open(os.path.join(OUT, "events.json"), "w"))
tl = open(os.path.join(OUT, "timing.txt"), "a")
print("RENDER", VAR, W, H, SAMPLES, "frames", frames[0], frames[-1], FS, len(frames), flush=True)
for f in frames:
    t = tf(f)
    pos, q, lens, fs, dist, s = camera(t)
    for ff in (f - 1, f, f + 1):            # camera: same shot on both sides of the frame (no blur across a cut)
        if 1 <= ff <= NFRAMES:
            p2, q2, _, _, _, _ = camera(tf(ff), s)
            cam.location = p2; cam.rotation_quaternion = q2
            cam.keyframe_insert("location", frame=ff); cam.keyframe_insert("rotation_quaternion", frame=ff)
    cd.lens = lens; cd.dof.aperture_fstop = fs; cd.dof.focus_distance = dist
    sc.frame_set(f)
    t0 = time.time()
    r.filepath = os.path.join(OUT, "%04d.png" % f)
    bpy.ops.render.render(write_still=True)
    dt = time.time() - t0
    tl.write("%d %.1f\n" % (f, dt)); tl.flush()
    print("FRAME", f, "shot", s, "%.1fs" % dt, flush=True)
tl.close()
