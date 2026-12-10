# Lahza photoreal camera body, rendered as separate layers that line up with BodyLayout (portrait, stretch 0).
# Original model built in code. Blender 4.2, Cycles, orthographic front view.
# Usage: blender -b -P tools/realbody.py -- <theme> <outdir> [samples] [px_per_W]
# Units: the body width W = 1. App coords (x right, y down from the body's top-left) map to world (X = x, Z = -y);
# the face is the plane Y = 0 and the camera looks along +Y.
import bpy, math, sys, os, glob

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
THEME = argv[0] if argv else "sunny"
OUT = argv[1] if len(argv) > 1 else "/tmp/rb"
SAMPLES = int(argv[2]) if len(argv) > 2 else 96
PX = int(argv[3]) if len(argv) > 3 else 1050
os.makedirs(OUT, exist_ok=True)

def srgb(h):
    r, g, b = ((h >> 16) & 255) / 255, ((h >> 8) & 255) / 255, (h & 255) / 255
    f = lambda c: c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (f(r), f(g), f(b), 1)

# muted, grown-up versions of the app colourways (real materials, not candy plastic)
THEMES = {
    # Sunny: ochre satin-painted metal face, brushed aluminium frame, deep teal anodised parts
    "sunny": dict(face=0xCF9B2E, face_kind="paint", frame=0xB8B6B0, part=0x1E5A5A, part_metal=0.85, cap=0xD9D7D2,
                  plate=0x18191B, strap=0x5A3A22, label="N\u00B016  SUNNY", accent=0xC24A2C),
    # Orange (the Night colourway): black pebbled leatherette, gunmetal frame, burnt-orange anodised parts
    "night": dict(face=0x1A1A1C, face_kind="leather", frame=0x5A5B60, part=0xB5521F, part_metal=0.85, cap=0xB5521F,
                  plate=0x101012, strap=0x2A1C14, label="N\u00B017  NIGHT", accent=0xD06A2A),
}
T = THEMES.get(THEME, THEMES["sunny"])

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = SAMPLES
sc.cycles.use_adaptive_sampling = True
sc.cycles.adaptive_threshold = 0.02
sc.cycles.use_denoising = True
try: sc.cycles.denoiser = "OPENIMAGEDENOISE"
except Exception: pass
sc.cycles.max_bounces = 8
sc.render.film_transparent = True
sc.view_settings.view_transform = "AgX" if "AgX" in [i.identifier for i in sc.view_settings.bl_rna.properties["view_transform"].enum_items] else "Filmic"
for lk in ("AgX - Punchy", "AgX - Medium High Contrast", "Medium High Contrast"):
    try:
        sc.view_settings.look = lk; break
    except Exception: pass
sc.view_settings.exposure = 0.0
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"

# ---------------------------------------------------------------- materials
def node_mat(name):
    m = bpy.data.materials.new(name); m.use_nodes = True
    return m, m.node_tree, m.node_tree.nodes["Principled BSDF"]

def setin(b, keys, v):
    for k in keys:
        if k in b.inputs:
            b.inputs[k].default_value = v; return

def bump(nt, b, tex, strength, dist=0.0004):
    bp = nt.nodes.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = strength; bp.inputs["Distance"].default_value = dist
    nt.links.new(tex, bp.inputs["Height"]); nt.links.new(bp.outputs["Normal"], b.inputs["Normal"])

def mat(name, col, rough=0.4, metal=0.0, coat=0.0, noise=None, aniso=0.0, emission=None, transmission=0.0):
    m, nt, b = node_mat(name)
    b.inputs["Base Color"].default_value = srgb(col) if isinstance(col, int) else col
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    setin(b, ("Coat Weight", "Clearcoat"), coat)
    setin(b, ("Coat Roughness", "Clearcoat Roughness"), 0.12)
    setin(b, ("Anisotropic",), aniso)
    setin(b, ("Transmission Weight", "Transmission"), transmission)
    if emission:
        setin(b, ("Emission Color", "Emission"), emission[0]); setin(b, ("Emission Strength",), emission[1])
    if noise:
        n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = noise[0]
        setin(n, ("Detail",), 10)
        bump(nt, b, n.outputs["Fac"], noise[1])
    return m

def brushed(name, col, rough=0.28):
    # brushed metal: long stretched noise as bump + roughness variation
    m, nt, b = node_mat(name)
    b.inputs["Base Color"].default_value = srgb(col); b.inputs["Metallic"].default_value = 1.0
    b.inputs["Roughness"].default_value = rough
    tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1, 1, 260)
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 60; setin(n, ("Detail",), 12)
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], n.inputs["Vector"])
    bump(nt, b, n.outputs["Fac"], 0.12)
    return m

def turned(name, col, metal=1.0, rough=0.24):
    # machined concentric finish (lathe rings) around the object's own axis
    m, nt, b = node_mat(name)
    b.inputs["Base Color"].default_value = srgb(col); b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    tc = nt.nodes.new("ShaderNodeTexCoord")
    w = nt.nodes.new("ShaderNodeTexWave"); w.wave_type = "RINGS"; w.inputs["Scale"].default_value = 420
    setin(w, ("Distortion",), 0.6)
    nt.links.new(tc.outputs["Object"], w.inputs["Vector"])
    bump(nt, b, w.outputs["Fac"], 0.06)
    return m

def leather(name, col):
    m, nt, b = node_mat(name)
    b.inputs["Base Color"].default_value = srgb(col); b.inputs["Roughness"].default_value = 0.62
    setin(b, ("Coat Weight", "Clearcoat"), 0.08)
    v = nt.nodes.new("ShaderNodeTexVoronoi"); v.inputs["Scale"].default_value = 340
    setin(v, ("Randomness",), 1.0)
    v.feature = "DISTANCE_TO_EDGE"
    bump(nt, b, v.outputs["Distance"], 0.55)
    return m

def paint(name, col):
    # satin paint over metal: fine orange-peel + a clear coat
    return mat(name, col, rough=0.38, coat=0.35, noise=(700, 0.05))

M = {
    "face": leather("face", T["face"]) if T["face_kind"] == "leather" else paint("face", T["face"]),
    "frame": brushed("frame", T["frame"]),
    "part": mat("part", T["part"], rough=0.3, metal=T["part_metal"], noise=(900, 0.03)),
    "partb": brushed("partb", T["part"], rough=0.32),
    "cap": turned("cap", T["cap"], metal=1.0 if THEME == "sunny" else 0.85, rough=0.3),
    "alu": turned("alu", 0xC9C8C4, rough=0.3),
    "steel": mat("steel", 0x8E8F93, rough=0.3, metal=1.0),
    "chrome": mat("chrome", 0xE6E6E8, rough=0.08, metal=1.0),
    "black": mat("black", 0x070708, rough=0.55),
    "anod": mat("anod", T["plate"], rough=0.32, metal=0.6, noise=(1200, 0.02)),
    "rubber": mat("rubber", 0x141415, rough=0.8, noise=(500, 0.25)),
    "engrave": mat("engrave", 0xD8D8DA, rough=0.25, metal=1.0),
    "accent": mat("accent", T["accent"], rough=0.4),
    "lens": mat("lens", (0.9, 0.9, 0.92, 1), rough=0.05, transmission=0.85),
    "fresnel": mat("fresnel", (0.95, 0.95, 0.95, 1), rough=0.18, transmission=0.7),
    "strap": leather("strap", T["strap"]),
}

# ---------------------------------------------------------------- geometry helpers (app coords in)
COLL = {}
def coll(name):
    if name not in COLL:
        c = bpy.data.collections.new(name); sc.collection.children.link(c); COLL[name] = c
    return COLL[name]

def put(o, layer, m):
    for c in o.users_collection: c.objects.unlink(o)
    coll(layer).objects.link(o)
    if m is not None:
        o.data.materials.clear(); o.data.materials.append(m)
    return o

def rr_points(w, h, r, n=12):
    r = min(r, w / 2, h / 2); pts = []
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n); pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts

def slab(name, layer, m, x, y, w, h, r, depth, front=0.0, edge=0.004):
    """rounded-rect slab; (x, y) its centre in app coords; front face at Y = front - depth... sits from Y=front to front+depth"""
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "2D"; cu.fill_mode = "BOTH"
    sp = cu.splines.new("POLY"); pts = rr_points(w - 2 * edge, h - 2 * edge, max(0.0005, r - edge))
    sp.points.add(len(pts) - 1)
    for p_, (px, py) in zip(sp.points, pts): p_.co = (px, py, 0, 1)
    sp.use_cyclic_u = True
    cu.extrude = max(0.0001, depth / 2 - edge); cu.bevel_depth = edge; cu.bevel_resolution = 4
    o = bpy.data.objects.new(name, cu); sc.collection.objects.link(o)
    o.rotation_euler = (math.pi / 2, 0, 0)
    o.location = (x, front + depth / 2, -y)
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.convert(target="MESH")
    o = bpy.context.object; o.name = name
    return put(o, layer, m)

def disc(name, layer, m, x, y, r, depth, front=0.0, edge=0.003, verts=96):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=(x, front + depth / 2, -y), rotation=(math.pi / 2, 0, 0))
    o = bpy.context.object; o.name = name
    if edge > 0:
        mod = o.modifiers.new("bev", "BEVEL"); mod.width = edge; mod.segments = 4; mod.limit_method = "ANGLE"
    bpy.ops.object.shade_smooth()
    return put(o, layer, m)

def dome(name, layer, m, x, y, r, flat, front):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=(x, front, -y), segments=96, ring_count=48)
    o = bpy.context.object; o.name = name; o.scale = (1, flat, 1); bpy.ops.object.transform_apply(scale=True); bpy.ops.object.shade_smooth()
    return put(o, layer, m)

def knurl(name, layer, m, x, y, r, depth, front, n=90, h=0.004):
    objs = []
    for i in range(n):
        a = 2 * math.pi * i / n
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x + r * math.cos(a), front + depth / 2, -y + r * math.sin(a)), rotation=(0, -a, 0))
        o = bpy.context.object; o.scale = (h * 2, depth, 2 * math.pi * r / n * 0.48); objs.append(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]; bpy.ops.object.join()
    o = bpy.context.object; o.name = name; bpy.ops.object.transform_apply(scale=True, rotation=True)
    mod = o.modifiers.new("bev", "BEVEL"); mod.width = h * 0.35; mod.segments = 2
    bpy.ops.object.shade_smooth()
    return put(o, layer, m)

def screw(layer, x, y, d, front=-0.0015):
    disc("screw", layer, M["steel"], x, y, d / 2, 0.004, front=front - 0.002, edge=d * 0.12, verts=40)
    slab("slot", layer, M["black"], x, y, d * 0.7, d * 0.13, d * 0.05, 0.002, front=front - 0.0028, edge=0.0003).rotation_euler[1] = math.radians(35)

def text(s, layer, m, x, y, size, front, align="CENTER", font="DejaVuSans.ttf", extrude=0.0006, spacing=1.0):
    bpy.ops.object.text_add(location=(x, front, -y), rotation=(math.pi / 2, 0, 0))
    o = bpy.context.object
    o.data.body = s; o.data.size = size; o.data.extrude = extrude; o.data.align_x = align; o.data.align_y = "CENTER"
    o.data.space_character = spacing
    for p in ("/usr/share/fonts/truetype/dejavu/" + font,):
        if os.path.exists(p): o.data.font = bpy.data.fonts.load(p)
    return put(o, layer, m)

# ---------------------------------------------------------------- the camera (BodyLayout portrait, stretch 0)
BH = 1.95
WIN = (0.07, 0.10, 0.86, 1.1093)            # x, y, w, h
RING = 0.056
INNER = (WIN[0] + RING, WIN[1] + RING, WIN[2] - 2 * RING, WIN[3] - 2 * RING)
ROW = 1.2943
ALBUM = (0.155, ROW, 0.115)
FLIP = (0.83, ROW, 0.19, 0.095)
SHUT = (0.48, 1.4943, 0.29)
DIAL = (0.83, 1.4993, 0.235)
SLOT = (0.07, 1.765, 0.86, 0.13)
HANDLE = (0.35, 1.6675, 0.30, 0.07)
FLASH = (0.625, -0.175, 0.21, 0.315)
LUG = (-0.01, WIN[1] + 0.42 * WIN[3])

# plate: frame + face + static details
slab("frame", "plate", M["frame"], 0.5, BH / 2, 1.0, BH, 0.075, 0.22, front=0.0, edge=0.012)
slab("face", "plate", M["face"], 0.5, BH / 2, 1.0 - 0.048, BH - 0.048, 0.056, 0.01, front=-0.003, edge=0.002)
# viewfinder recess shadow well (sits under the bezel layer)
slab("winwell", "plate", M["black"], WIN[0] + WIN[2] / 2, WIN[1] + WIN[3] / 2, WIN[2] - 0.01, WIN[3] - 0.01, 0.05, 0.004, front=-0.0045, edge=0.001)
# nameplate: black anodised, engraved name, ready-LED lens
slab("nameplate", "plate", M["anod"], 0.5, 0.055, 0.36, 0.056, 0.012, 0.006, front=-0.009, edge=0.0025)
text("lahza", "plate", M["engrave"], 0.52, 0.056, 0.034, front=-0.0096, font="DejaVuSans.ttf", spacing=1.15)
disc("ledring", "plate", M["chrome"], 0.355, 0.055, 0.016, 0.004, front=-0.0105, edge=0.001, verts=48)
disc("ledlens", "plate", M["black"], 0.355, 0.055, 0.011, 0.004, front=-0.0112, edge=0.002, verts=48)
# corner screws
for sx, sy in ((0.045, 0.045), (0.955, 0.045), (0.045, BH - 0.045), (0.955, BH - 0.045)):
    screw("plate", sx, sy, 0.026)
# seam under the window with a screw each end
seamY = WIN[1] + WIN[3] + 0.022
slab("seam", "plate", M["black"], 0.5, seamY, 0.76, 0.004, 0.002, 0.003, front=-0.0034, edge=0.0008)
screw("plate", 0.075, seamY, 0.028); screw("plate", 0.925, seamY, 0.028)
# side vents beside the window
for i in range(5):
    slab("vent", "plate", M["black"], 0.965, 0.62 - 2 * 0.033 + i * 0.033, 0.03, 0.011, 0.0055, 0.003, front=-0.0034, edge=0.0008)
# counter housing (digits are live in the app)
slab("counterwell", "plate", M["anod"], 0.155, 1.43, 0.21, 0.086, 0.012, 0.004, front=-0.0062, edge=0.0015)
slab("counterwin", "plate", M["black"], 0.155, 1.43, 0.19, 0.066, 0.008, 0.003, front=-0.0072, edge=0.0008)
# shutter well + dial seat + their index marks
disc("shutwell", "plate", M["black"], SHUT[0], SHUT[1], SHUT[2] / 2 * 0.96, 0.004, front=-0.0042, edge=0.002)
disc("shutring", "plate", M["frame"], SHUT[0], SHUT[1], SHUT[2] / 2, 0.003, front=-0.0036, edge=0.0015)
disc("dialseat", "plate", M["black"], DIAL[0], DIAL[1], DIAL[2] / 2 * 1.02, 0.003, front=-0.0036, edge=0.0015)
slab("dialidx", "plate", M["accent"], DIAL[0], DIAL[1] - DIAL[2] / 2 - 0.022, 0.006, 0.018, 0.003, 0.003, front=-0.0045, edge=0.0008)
# speaker grille under the dial
for r in range(2):
    for c in range(8 if r else 7):
        gx = DIAL[0] - (3.5 if r else 3.0) * 0.026 + c * 0.026
        disc("hole", "plate", M["black"], gx, 1.7025 - 0.013 + r * 0.026, 0.0062, 0.003, front=-0.0034, edge=0.0008, verts=20)
# engraved model label
text(T["label"], "plate", M["engrave"] if THEME == "night" else mat("ink", 0x2A2620, rough=0.5), 0.155, 1.7025, 0.026, front=-0.0034, font="DejaVuSans.ttf", spacing=1.1)
# print slot: anodised frame and a dark mouth
slab("slotframe", "plate", M["part"], SLOT[0] + SLOT[2] / 2, SLOT[1] + SLOT[3] / 2, SLOT[2], SLOT[3], SLOT[3] / 2, 0.012, front=-0.012, edge=0.006)
slab("slotmouth", "plate", M["black"], SLOT[0] + SLOT[2] / 2, SLOT[1] + SLOT[3] / 2 + 0.06 * SLOT[3], SLOT[2] * 0.78, SLOT[3] * 0.3, SLOT[3] * 0.15, 0.004, front=-0.0125, edge=0.0015)
# PRO tab seat (the tab itself is live)
slab("tabseat", "plate", M["black"], HANDLE[0] + HANDLE[2] / 2, HANDLE[1] + HANDLE[3] / 2, HANDLE[2] + 0.012, HANDLE[3] + 0.012, 0.02, 0.003, front=-0.0036, edge=0.001)

# window bezel: an anodised frame with a hole, glass edge lip
bw, bh = WIN[2], WIN[3]
cx, cy = WIN[0] + bw / 2, WIN[1] + bh / 2
bez = slab("bezel", "bezel", M["partb"], cx, cy, bw, bh, 0.07, 0.03, front=-0.03, edge=0.01)
lip = slab("lip", "bezel", M["chrome"], cx, cy, INNER[2] + 0.016, INNER[3] + 0.016, 0.038, 0.034, front=-0.031, edge=0.003)
for o, (w_, h_) in ((bez, (INNER[2] - 0.004, INNER[3] - 0.004)), (lip, (INNER[2] - 0.004, INNER[3] - 0.004))):
    cut = slab("cut", "cutters", M["black"], cx, cy, w_, h_, 0.03, 0.2, front=-0.1, edge=0.0)
    bpy.context.view_layer.objects.active = o
    o_mesh = o
    bm = o.modifiers.new("hole", "BOOLEAN"); bm.operation = "DIFFERENCE"; bm.object = cut
    try: bm.solver = "EXACT"
    except Exception: pass

# shutter: collar + turned cap (two states)
def shutter(layer, pressed):
    collarR = SHUT[2] / 2 * 0.86
    disc("collar", layer, M["part"], SHUT[0], SHUT[1], collarR, 0.016, front=-0.016, edge=0.005)
    knurl("collarknurl", layer, M["part"], SHUT[0], SHUT[1], collarR, 0.012, -0.015, n=120, h=0.0025)
    capR = SHUT[2] / 2 * 0.66
    travel = 0.012 if pressed else 0.0
    # machined button: straight knurled-free side, flat turned top with a soft chamfer and a dished centre ring
    disc("capside", layer, M["alu"], SHUT[0], SHUT[1], capR, 0.022, front=-0.038 + travel, edge=0.007)
    disc("captop", layer, M["cap"], SHUT[0], SHUT[1], capR * 0.8, 0.002, front=-0.0392 + travel, edge=0.0015)
    disc("capring", layer, M["black"], SHUT[0], SHUT[1], capR * 0.82, 0.0012, front=-0.0386 + travel, edge=0.0)
shutter("shutter_up", False); shutter("shutter_down", True)

# dial: knurled aluminium wheel with a turned top
knurl("dialknurl", "dial", M["alu"], DIAL[0], DIAL[1], DIAL[2] / 2 * 0.97, 0.03, -0.034, n=110, h=0.003)
disc("dialbody", "dial", M["alu"], DIAL[0], DIAL[1], DIAL[2] / 2 * 0.97, 0.03, front=-0.034, edge=0.004)
disc("dialtop", "dial", M["cap"] if THEME == "sunny" else M["alu"], DIAL[0], DIAL[1], DIAL[2] / 2 * 0.80, 0.004, front=-0.037, edge=0.002)
disc("dialhub", "dial", M["part"], DIAL[0], DIAL[1], DIAL[2] / 2 * 0.17, 0.004, front=-0.040, edge=0.0015)

# album button: metal cup with a dark floor (the mini print is live)
disc("albcup", "album", M["frame"], ALBUM[0], ALBUM[1], ALBUM[2] / 2, 0.014, front=-0.014, edge=0.004)
disc("albfloor", "album", M["rubber"], ALBUM[0], ALBUM[1], ALBUM[2] / 2 * 0.78, 0.004, front=-0.0145, edge=0.0015)

# flip switch: rubber track in a metal surround, knurled knob
slab("fliptrack", "fliptrack", M["frame"], FLIP[0], FLIP[1], FLIP[2], FLIP[3], FLIP[3] / 2, 0.01, front=-0.01, edge=0.003)
slab("flipgroove", "fliptrack", M["rubber"], FLIP[0], FLIP[1], FLIP[2] - 0.014, FLIP[3] - 0.014, (FLIP[3] - 0.014) / 2, 0.003, front=-0.0105, edge=0.001)
KN = (0.5, 3.0)  # knob rendered on its own at a scratch spot, far from the body
knurl("knobknurl", "flipknob", M["part"], KN[0], KN[1], 0.038, 0.016, -0.024, n=60, h=0.002)
disc("knob", "flipknob", M["part"], KN[0], KN[1], 0.038, 0.016, front=-0.024, edge=0.003)
disc("knobtop", "flipknob", M["alu"], KN[0], KN[1], 0.029, 0.003, front=-0.026, edge=0.001)

# flash housing on the top edge: anodised block, fresnel window
fx, fw = FLASH[0], FLASH[2]
slab("flashbody", "flash", M["partb"], fx + fw / 2, -0.0875, fw, 0.18, 0.035, 0.12, front=0.01, edge=0.008)
slab("flashwin", "flash", M["fresnel"], fx + fw / 2 + 0.006, -0.127, fw * 0.7, 0.055, 0.01, 0.004, front=0.007, edge=0.0015)
for i in range(9):
    slab("fl", "flash", M["fresnel"], fx + fw / 2 + 0.006 - fw * 0.3 + i * fw * 0.075, -0.127, 0.0025, 0.05, 0.001, 0.002, front=0.006, edge=0.0004)
slab("flashfoot", "flash", M["frame"], fx + fw / 2, -0.006, fw * 1.08, 0.014, 0.005, 0.13, front=0.004, edge=0.004)

# strap: a narrow leather strap from a steel ring on the left side, hanging beside the body
bpy.ops.mesh.primitive_torus_add(major_radius=0.02, minor_radius=0.0045, location=(LUG[0], -0.01, -LUG[1]), rotation=(math.pi / 2, 0, 0))
o = bpy.context.object; bpy.ops.object.shade_smooth(); put(o, "strap", M["steel"])
cu = bpy.data.curves.new("strapc", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.0; cu.extrude = 0.0
sp = cu.splines.new("BEZIER")
bottom = BH - 0.16
pts = [(LUG[0] - 0.005, -0.012, -(LUG[1] + 0.02)), (-0.035, -0.012, -(LUG[1] + 0.35)), (-0.045, -0.008, -(bottom - 0.25)), (-0.03, -0.005, -bottom)]
sp.bezier_points.add(len(pts) - 1)
for bp_, pt in zip(sp.bezier_points, pts):
    bp_.co = pt; bp_.handle_left_type = bp_.handle_right_type = "AUTO"
cu.extrude = 0.0
so = bpy.data.objects.new("strap", cu); sc.collection.objects.link(so)
# flat strap: give the curve width with a solidify-free trick, a thin bevel object rectangle
prof = bpy.data.curves.new("prof", "CURVE"); prof.dimensions = "2D"
ps = prof.splines.new("POLY"); rp = rr_points(0.007, 0.034, 0.003, n=3); ps.points.add(len(rp) - 1)
for p_, (px, py) in zip(ps.points, rp): p_.co = (px, py, 0, 1)
ps.use_cyclic_u = True
po = bpy.data.objects.new("prof", prof); sc.collection.objects.link(po); po.hide_render = True
cu.bevel_mode = "OBJECT"; cu.bevel_object = po; cu.use_fill_caps = True
put(so, "strap", M["strap"])
# keeper / stitching sleeve
slab("keeper", "strap", M["steel"], LUG[0] - 0.006, LUG[1] + 0.06, 0.04, 0.03, 0.006, 0.012, front=-0.016, edge=0.003)

# shadow catcher on the face (part layers carry their own contact shadow) and a wall behind for the drop shadow
bpy.ops.mesh.primitive_plane_add(size=1, location=(0.5, -0.0035, -BH / 2), rotation=(math.pi / 2, 0, 0))
fc = bpy.context.object; fc.scale = (3, 5, 1); put(fc, "facecatch", mat("fcm", (1, 1, 1, 1)))
fc.is_shadow_catcher = True
bpy.ops.mesh.primitive_plane_add(size=1, location=(0.5, 0.235, -BH / 2), rotation=(math.pi / 2, 0, 0))
wl = bpy.context.object; wl.scale = (6, 8, 1); put(wl, "wall", mat("wlm", (1, 1, 1, 1)))
wl.is_shadow_catcher = True
for c in ("cutters",): coll(c).hide_render = True

# ---------------------------------------------------------------- light
world = bpy.data.worlds.new("w"); sc.world = world; world.use_nodes = True
wn = world.node_tree; env = wn.nodes.new("ShaderNodeTexEnvironment")
hdr = sorted(glob.glob(os.path.join(os.path.dirname(bpy.app.binary_path), "*", "datafiles", "studiolights", "world", "*.exr")))
pick = [h for h in hdr if "studio" in os.path.basename(h)] or [h for h in hdr if "interior" in os.path.basename(h)] or hdr
if pick: env.image = bpy.data.images.load(pick[0]); print("HDRI", pick[0])
bgn = wn.nodes["Background"]; bgn.inputs["Strength"].default_value = 0.28
wn.links.new(env.outputs["Color"], bgn.inputs["Color"])

def area(name, loc, size, power, color=(1, 1, 1)):
    ld = bpy.data.lights.new(name, "AREA"); ld.size = size; ld.energy = power; ld.color = color
    lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo); lo.location = loc
    e = bpy.data.objects.new(name + "_t", None); sc.collection.objects.link(e); e.location = (0.5, 0, -0.95)
    tc = lo.constraints.new("TRACK_TO"); tc.target = e; tc.track_axis = "TRACK_NEGATIVE_Z"; tc.up_axis = "UP_Y"
area("key", (-0.7, -1.5, 0.75), 1.1, 230, (1.0, 0.96, 0.9))     # soft box top-left front
area("fill", (2.6, -2.2, -1.2), 2.4, 110, (0.88, 0.93, 1.0))   # cool fill right
area("top", (0.5, -0.6, 2.6), 1.2, 160)                      # top strip: highlights on upper edges
area("rim", (2.2, 1.2, 1.2), 0.8, 90)

# ---------------------------------------------------------------- render passes
cd = bpy.data.cameras.new("cam"); cd.type = "ORTHO"
co = bpy.data.objects.new("cam", cd); sc.collection.objects.link(co); sc.camera = co
co.rotation_euler = (math.pi / 2, 0, 0)

PASSES = {
    # name: (layers shown, holdout layers, catchers, rect x0, y0, x1, y1 in W, px per W)
    "plate": (["plate"], [], [], (-0.02, -0.02, 1.02, BH + 0.02), PX),
    "shadow": ([], ["plate"], ["wall"], (-0.3, -0.3, 1.3, BH + 0.4), 300),
    "bezel": (["bezel"], [], ["facecatch"], (WIN[0] - 0.07, WIN[1] - 0.08, WIN[0] + WIN[2] + 0.07, WIN[1] + WIN[3] + 0.10), PX),
    "shutter_up": (["shutter_up"], [], ["facecatch"], (SHUT[0] - 0.22, SHUT[1] - 0.22, SHUT[0] + 0.22, SHUT[1] + 0.22), PX),
    "shutter_down": (["shutter_down"], [], ["facecatch"], (SHUT[0] - 0.22, SHUT[1] - 0.22, SHUT[0] + 0.22, SHUT[1] + 0.22), PX),
    "dial": (["dial"], [], ["facecatch"], (DIAL[0] - 0.19, DIAL[1] - 0.19, DIAL[0] + 0.19, DIAL[1] + 0.19), PX),
    "album": (["album"], [], ["facecatch"], (ALBUM[0] - 0.11, ALBUM[1] - 0.11, ALBUM[0] + 0.11, ALBUM[1] + 0.11), PX),
    "fliptrack": (["fliptrack"], [], ["facecatch"], (FLIP[0] - 0.15, FLIP[1] - 0.10, FLIP[0] + 0.15, FLIP[1] + 0.10), PX),
    "flipknob": (["flipknob"], [], ["facecatch"], (KN[0] - 0.07, KN[1] - 0.07, KN[0] + 0.07, KN[1] + 0.07), PX),
    "flash": (["flash"], ["plate"], [], (FLASH[0] - 0.04, -0.22, FLASH[0] + FLASH[2] + 0.04, 0.02), PX),
    "strap": (["strap"], ["plate"], ["wall"], (-0.10, LUG[1] - 0.05, 0.03, BH - 0.1), PX),
}
ONLY = os.environ.get("RB_ONLY", "")
lc = bpy.context.view_layer.layer_collection
for name, (show, hold, catch, rect, px) in PASSES.items():
    if ONLY and name not in ONLY.split(","): continue
    for cname, c in COLL.items():
        lcc = lc.children[cname]
        lcc.exclude = not (cname in show or cname in hold or cname in catch)
        lcc.holdout = cname in hold
    x0, y0, x1, y1 = rect
    w, h = x1 - x0, y1 - y0
    sc.render.resolution_x = int(round(w * px)); sc.render.resolution_y = int(round(h * px))
    cd.ortho_scale = max(w, h)
    co.location = ((x0 + x1) / 2, -3.0, -(y0 + y1) / 2)
    sc.render.filepath = os.path.join(OUT, f"{THEME}_{name}.png")
    bpy.ops.render.render(write_still=True)
    print("WROTE", name, sc.render.resolution_x, sc.render.resolution_y, flush=True)
