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

# muted, grown-up versions of the app colourways (real materials, not candy plastic).
# kind: paint (satin paint over metal), leather (pebbled leatherette), velvet (soft-touch rubberised paint)
def th(face, kind, frame, part, cap, label, accent, shape="block", strap=0x3A2618, plate=0x18191B, ink="dark",
       part_metal=0.85, pattern=None, top=None, pins=None, bezel=None, frame_kind="brushed"):
    return dict(face=face, face_kind=kind, frame=frame, part=part, part_metal=part_metal, cap=cap, plate=plate, strap=strap,
                label=label, accent=accent, shape=shape, ink=ink, pattern=pattern, top=top or [], pins=pins or [], bezel=bezel,
                frame_kind=frame_kind)
ALU, CHAMP, GUN, BRASS, ROSEG, GOLD, SILVER = 0xB8B6B0, 0xC9BFA8, 0x5A5B60, 0xB89A55, 0xC9A08E, 0xC7A24E, 0xC8CACF
THEMES = {
    # classics
    "sunny": th(0xCF9B2E, "paint", ALU, 0x1E5A5A, 0xD9D7D2, "N\u00B016  SUNNY", 0xC24A2C, strap=0x5A3A22),
    # Night: deep black pebbled leatherette (darker than build 22), gunmetal frame, burnt-orange anodised parts
    "night": th(0x0B0B0C, "leather", GUN, 0xB5521F, 0xB5521F, "N\u00B017  NIGHT", 0xD06A2A, strap=0x221710, plate=0x101012, ink="light"),
    "coral": th(0xC27866, "paint", ALU, 0x4E6B86, 0xD9D7D2, "N\u00B013  CORAL", 0xA8432F, shape="classic", strap=0x5E3D2A),
    "mint": th(0x8DB09C, "paint", CHAMP, 0xA65A47, 0xDCD8CE, "N\u00B014  SAGE", 0x9A4A38, shape="pebble", strap=0x5A4030),
    "lilac": th(0x978BB0, "paint", ALU, BRASS, BRASS, "N\u00B015  LILAC", 0x8A6A2A, shape="pebble", strap=0x3E3046),
    "allcream": th(0xD9CEB8, "leather", ALU, 0x9C7D5C, 0xD9D7D2, "N\u00B018  BONE", 0x9C4A32, shape="classic", strap=0x7A5A3C),
    "berry": th(0x7E2A3E, "paint", ROSEG, 0xC99098, ROSEG, "N\u00B019  BERRY", 0xD8A0A8, shape="pebble", strap=0x3E1820, ink="light"),
    # moods
    "funny": th(0xD9AE32, "paint", ALU, 0xC8642A, 0xE8E6E0, "N\u00B001  FUNNY", 0x2A7FA8, shape="pebble",
                pattern="dots", top=["googly"], pins=["star", "star"]),
    "love": th(0xC98A98, "paint", ROSEG, 0x9E3A52, 0x9E3A52, "N\u00B002  LOVE", 0x9E3A52, shape="pebble", strap=0x5A2A34,
               pattern="hearts", top=[], pins=[None, "heart"], bezel="hearts"),
    "rage": th(0x1E1A1B, "leather", GUN, 0x8E1B1F, 0xA8A9AD, "N\u00B003  RAGE", 0xB01E23, ink="light", plate=0x0E0E0F,
               pattern="scratches", top=["spikes"], bezel="studs"),
    "luxury": th(0x161514, "leather", GOLD, 0xB08F45, GOLD, "N\u00B004  LUXURY", 0xC7A24E, shape="classic", ink="gold",
                 pattern="pinstripe", pins=[], top=["diamonds"], frame_kind="polished"),
    "royal": th(0x45215F, "velvet", GOLD, 0xB8963E, 0x8E2436, "N\u00B005  ROYAL", 0xC7A24E, shape="classic", ink="gold",
                pattern="stars_gold", top=["crown"], strap=0x2A1236),
    "horror": th(0x2E3829, "paint", GUN, 0x56703A, 0xB8C49C, "N\u00B006  HORROR", 0x8DBA3F, ink="light",
                 pattern="mottle", top=["drips"], pins=["skull", "skull"]),
    "party": th(0x4A2398, "paint", SILVER, 0xC23A7E, 0xC23A7E, "N\u00B007  PARTY", 0x22B8D8, shape="classic", ink="light",
                pattern="confetti", top=["party_stars"], pins=["disco", "star"]),
    "nostalgia": th(0xE3D6BA, "leather", ALU, 0x6B4A2E, 0xC97A3A, "N\u00B008  NOSTALGIA", 0xD9813B, strap=0x6B4A2E,
                    pattern="rainbow_stripe"),
    "chill": th(0x8FC7B8, "paint", ALU, 0x2E7F8C, 0xE8E6E0, "N\u00B009  CHILL", 0xD9973F, shape="pebble",
                pattern="waves", top=["sun"], pins=[None, "leaf"]),
    "mystery": th(0x241E36, "velvet", GUN, 0x5E5191, 0x9E92D8, "N\u00B010  MYSTERY", 0x9E92D8, shape="classic", ink="light",
                  pattern="night_stars", pins=["qmark", "qmark"], bezel="glow"),
    "sad": th(0x7D90A4, "paint", SILVER, 0x3F5266, 0xD6DDE4, "N\u00B011  BLUE", 0x3F5266, shape="classic", ink="light",
              pattern="rain", top=["cloud"], pins=[None, "drop"]),
    "energy": th(0xB5D83A, "paint", 0x1A1A1A, 0x161616, 0xE0452A, "N\u00B012  ENERGY", 0xE0452A,
                 pattern="hazard", pins=["bolt", "bolt"], top=["bolt_top"], frame_kind="black"),
    # occasions
    "christmas": th(0x8E1E28, "velvet", CHAMP, 0x1E4A33, GOLD, "N\u00B020  CHRISTMAS", 0xC7A24E, shape="pebble", ink="light",
                    pattern="snowdots", top=["snowcap", "bauble"], pins=["holly", "holly"]),
    "halloween": th(0xC9661E, "paint", GUN, 0x3E2358, 0x2A1E2C, "N\u00B021  HALLOWEEN", 0x6FA83A, ink="dark",
                    pattern="ribs", top=["stem", "spider"], pins=["bat", "bat"]),
    "ramadan": th(0x1B2550, "velvet", GOLD, 0x0F4F57, GOLD, "N\u00B022  RAMADAN", 0xC7A24E, shape="classic", ink="gold",
                  pattern="lattice", top=["crescent", "lantern"], pins=["star8", "star8"]),
    "birthday": th(0x5A9CC6, "paint", SILVER, 0xD4A93A, 0xE9E7E2, "N\u00B023  BIRTHDAY", 0xC9476F, shape="pebble", ink="dark",
                   pattern="sprinkles", top=["cone", "bunting"], pins=["balloon_pink", "balloon_gold"]),
    "eid": th(0x146E58, "paint", CHAMP, GOLD, 0xEDE6D3, "N\u00B024  EID", 0xC7A24E, shape="pebble", ink="gold",
              pattern="stars_gold", top=["moonstar", "garland"], pins=["star8", "moonstar_pin"]),
    "wedding": th(0xEAE2D6, "leather", CHAMP, 0xC9A88A, 0xF2EEE8, "N\u00B025  WEDDING", 0xB8906A, shape="classic", ink="dark",
                  pattern="lace", top=["rings", "pearls"], pins=["blossom", "blossom"], strap=0xCDB9A3),
    "newyear": th(0x151A2C, "velvet", SILVER, 0x2C3352, GOLD, "N\u00B026  NEW YEAR", 0xD9B04A, ink="light",
                  pattern="sparkle", top=["firework"], pins=["spark", "spark"]),
    "kids": th(0xC8402F, "paint", ALU, 0x2F62B8, 0xE0B53A, "N\u00B027  KIDS", 0x2F62B8, ink="light",
               pattern="primary_dots", top=["pinwheel", "rainbow"], pins=["star", "heart_green"]),
    "graduation": th(0x13264A, "velvet", GOLD, 0x0B1A33, GOLD, "N\u00B028  GRADUATION", 0xC7A24E, shape="classic", ink="gold",
                     pattern="pinstripe", top=["mortarboard"], pins=["diploma", "star_gold"]),
    "engagement": th(0xD69AA6, "paint", ROSEG, 0xB27A70, 0xF4EEEA, "N\u00B029  ENGAGEMENT", 0xB27A70, shape="pebble", ink="dark",
                     pattern="hearts", top=["solitaire"], pins=["heart_rose", "heart_rose"], strap=0x7A4A44),
}
CORNER = {"block": 0.075, "classic": 0.13, "pebble": 0.21}
FLASHLIFT = {"block": 1.25, "classic": 1.0, "pebble": 0.8}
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
sc.view_settings.exposure = 0.0 if THEME == "sunny" else -0.3   # build 23+: a deeper, less lifted studio exposure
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
    if THEME != "sunny":
        c = srgb(col); col = (c[0] * 0.72, c[1] * 0.72, c[2] * 0.72, 1)
    return mat(name, col, rough=0.38, coat=0.35, noise=(700, 0.05))

def velvet(name, col):
    # soft-touch rubberised paint: matte with a faint sheen and a very fine grain
    m, nt, b = node_mat(name)
    c = srgb(col); b.inputs["Base Color"].default_value = (c[0] * 0.6, c[1] * 0.6, c[2] * 0.6, 1); b.inputs["Roughness"].default_value = 0.6
    setin(b, ("Sheen Weight", "Sheen"), 0.12); setin(b, ("Sheen Roughness",), 0.5)
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 1600; setin(n, ("Detail",), 6)
    bump(nt, b, n.outputs["Fac"], 0.06)
    return m

def mottled(name, col):
    # satin paint with a darker, uneven cloud through it (aged / stained)
    m, nt, b = node_mat(name)
    b.inputs["Roughness"].default_value = 0.5
    setin(b, ("Coat Weight", "Clearcoat"), 0.2)
    n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 9; setin(n, ("Detail",), 8)
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.42; ramp.color_ramp.elements[0].color = srgb(col)
    ramp.color_ramp.elements[1].position = 0.62
    d = srgb(col); ramp.color_ramp.elements[1].color = (d[0] * 0.45, d[1] * 0.5, d[2] * 0.42, 1)
    nt.links.new(n.outputs["Fac"], ramp.inputs["Fac"]); nt.links.new(ramp.outputs["Color"], b.inputs["Base Color"])
    n2 = nt.nodes.new("ShaderNodeTexNoise"); n2.inputs["Scale"].default_value = 700
    bump(nt, b, n2.outputs["Fac"], 0.05)
    return m

def enamel(name, col, rough=0.22):
    return mat(name, col, rough=rough, coat=0.6)

def tint(c, k):
    # mix an int colour towards white (k > 0) or black (k < 0)
    r, g, b = (c >> 16) & 255, (c >> 8) & 255, c & 255
    if k >= 0: r, g, b = (int(v + (255 - v) * k) for v in (r, g, b))
    else: r, g, b = (int(v * (1 + k)) for v in (r, g, b))
    return (r << 16) | (g << 8) | b

FACE_DARK = srgb(T["face"])[0] * 0.2126 + srgb(T["face"])[1] * 0.7152 + srgb(T["face"])[2] * 0.0722 < 0.06
if T["face_kind"] == "leather":
    face_m = leather("face", T["face"])
    if (T["face"] >> 16) + ((T["face"] >> 8) & 255) + (T["face"] & 255) < 120:
        # build 23: a deeper, less glossy leatherette (build 22 rendered a little grey)
        b_ = face_m.node_tree.nodes["Principled BSDF"]; b_.inputs["Roughness"].default_value = 0.74
        setin(b_, ("Coat Weight", "Clearcoat"), 0.02); setin(b_, ("Specular IOR Level", "Specular"), 0.3)
elif T["face_kind"] == "velvet":
    face_m = velvet("face", T["face"])
elif T["pattern"] == "mottle":
    face_m = mottled("face", T["face"])
else:
    face_m = paint("face", T["face"])
if FACE_DARK:
    b_ = face_m.node_tree.nodes["Principled BSDF"]
    setin(b_, ("Coat Weight", "Clearcoat"), 0.0); setin(b_, ("Sheen Weight", "Sheen"), 0.0)
    setin(b_, ("Specular IOR Level", "Specular"), 0.18)
    b_.inputs["Roughness"].default_value = max(0.62, b_.inputs["Roughness"].default_value)
if T["frame_kind"] == "polished":
    frame_m = mat("frame", T["frame"], rough=0.16, metal=1.0)
elif T["frame_kind"] == "black":
    frame_m = brushed("frame", 0x1A1A1B, rough=0.4)
else:
    frame_m = brushed("frame", T["frame"])
M = {
    "face": face_m,
    "frame": frame_m,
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
    "gold": mat("gold", 0xD8B060, rough=0.2, metal=1.0),
    "silver": mat("silver", 0xD4D6DB, rough=0.18, metal=1.0),
    "glass": mat("glass", (0.95, 0.97, 1.0, 1), rough=0.02, transmission=1.0),
    "bone": mat("bone", 0xE4DCC6, rough=0.55, coat=0.1, noise=(400, 0.1)),
    "white": enamel("white", 0xF4F2EE, rough=0.35),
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
CR = CORNER[T["shape"]]
LIFT = 0.14 * FLASHLIFT[T["shape"]]
slab("frame", "plate", M["frame"], 0.5, BH / 2, 1.0, BH, CR, 0.22, front=0.0, edge=0.012)
slab("face", "plate", M["face"], 0.5, BH / 2, 1.0 - 0.048, BH - 0.048, CR - 0.019, 0.01, front=-0.003, edge=0.002)
# viewfinder recess shadow well (sits under the bezel layer)
slab("winwell", "plate", M["black"], WIN[0] + WIN[2] / 2, WIN[1] + WIN[3] / 2, WIN[2] - 0.01, WIN[3] - 0.01, 0.05, 0.004, front=-0.0045, edge=0.001)
# nameplate: black anodised, engraved name, ready-LED lens
slab("nameplate", "plate", M["anod"], 0.5, 0.055, 0.36, 0.056, 0.012, 0.006, front=-0.009, edge=0.0025)
text("lahza", "plate", M["engrave"], 0.52, 0.056, 0.034, front=-0.0096, font="DejaVuSans.ttf", spacing=1.15)
disc("ledring", "plate", M["chrome"], 0.355, 0.055, 0.016, 0.004, front=-0.0105, edge=0.001, verts=48)
disc("ledlens", "plate", M["black"], 0.355, 0.055, 0.011, 0.004, front=-0.0112, edge=0.002, verts=48)
# corner screws
SO = max(0.045, CR * 0.42)
for sx, sy in ((SO, SO), (1 - SO, SO), (SO, BH - SO), (1 - SO, BH - SO)):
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
text(T["label"], "plate", {"light": M["engrave"], "gold": M["gold"]}.get(T["ink"]) or mat("ink", 0x2A2620, rough=0.5), 0.155, 1.7025, 0.026, front=-0.0034, font="DejaVuSans.ttf", spacing=1.1)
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
FH = LIFT + 0.005
slab("flashbody", "flash", M["partb"], fx + fw / 2, 0.0025 - FH / 2, fw, FH, 0.035, 0.12, front=0.01, edge=0.008)
FWY = -LIFT + 0.048
slab("flashwin", "flash", M["fresnel"], fx + fw / 2 + 0.006, FWY, fw * 0.7, 0.055, 0.01, 0.004, front=0.007, edge=0.0015)
for i in range(9):
    slab("fl", "flash", M["fresnel"], fx + fw / 2 + 0.006 - fw * 0.3 + i * fw * 0.075, FWY, 0.0025, 0.05, 0.001, 0.002, front=0.006, edge=0.0004)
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

# ---------------------------------------------------------------- mood / occasion decorations, modelled (build 25/26)
import random
def prism(name, layer, m, pts, x, y, depth, front, edge=0.002, rot=0.0, scale=1.0):
    """extruded flat shape; pts in body widths around (0, 0) with +y UP (math coords); placed at app (x, y)."""
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "2D"; cu.fill_mode = "BOTH"
    sp = cu.splines.new("POLY"); sp.points.add(len(pts) - 1)
    ca, sa = math.cos(rot), math.sin(rot)
    for p_, (px, py) in zip(sp.points, pts):
        px, py = px * scale, py * scale
        p_.co = (px * ca - py * sa, px * sa + py * ca, 0, 1)
    sp.use_cyclic_u = True
    cu.extrude = max(0.0001, depth / 2 - edge); cu.bevel_depth = edge; cu.bevel_resolution = 3
    o = bpy.data.objects.new(name, cu); sc.collection.objects.link(o)
    o.rotation_euler = (math.pi / 2, 0, 0); o.location = (x, front + depth / 2, -y)
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.convert(target="MESH"); o = bpy.context.object; bpy.ops.object.shade_smooth()
    return put(o, layer, m)

def star_pts(r, n=5, inner=0.45, a0=math.pi / 2):
    return [((r if i % 2 == 0 else r * inner) * math.cos(a0 + math.pi * i / n), (r if i % 2 == 0 else r * inner) * math.sin(a0 + math.pi * i / n)) for i in range(2 * n)]

def heart_pts(s, n=48):
    out = []
    for i in range(n):
        t = 2 * math.pi * i / n
        out.append((s * 16 * math.sin(t) ** 3 / 34, s * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) / 34))
    return out

def crescent_pts(r, n=40):
    # outer arc then the inner arc back (offset circle)
    out = []
    for i in range(n + 1):
        a = math.radians(-125 + 250 * i / n); out.append((r * math.cos(a + math.pi), r * math.sin(a + math.pi)))
    rr, ox = r * 0.82, -r * 0.42
    for i in range(n, -1, -1):
        a = math.radians(-110 + 220 * i / n)
        out.append((ox + rr * math.cos(a + math.pi), rr * math.sin(a + math.pi)))
    return out

def leaf_pts(l, w, n=24):
    out = [(l / 2 * math.cos(math.pi * i / n), w / 2 * math.sin(math.pi * i / n) ** 0.8) for i in range(n + 1)]
    return out + [(l / 2 * math.cos(math.pi * i / n), -w / 2 * math.sin(math.pi * i / n) ** 0.8) for i in range(n - 1, 0, -1)]

def sphere(name, layer, m, x, y, r, front, flat=1.0, seg=48):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=(x, front + r * flat, -y), segments=seg, ring_count=seg // 2)
    o = bpy.context.object; o.scale = (1, flat, 1); bpy.ops.object.transform_apply(scale=True); bpy.ops.object.shade_smooth()
    return put(o, layer, m)

def tube(name, layer, m, pts, r):
    """round wire along app points (x, y, front)"""
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = 4; cu.use_fill_caps = True
    sp = cu.splines.new("POLY"); sp.points.add(len(pts) - 1)
    for p_, (px, py, pz) in zip(sp.points, pts): p_.co = (px, pz, -py, 1)
    o = bpy.data.objects.new(name, cu); sc.collection.objects.link(o)
    return put(o, layer, m)

def cone(name, layer, m, x, ybase, r, h, front, r2=0.0):
    # standing up on screen (tip towards the top)
    bpy.ops.mesh.primitive_cone_add(vertices=64, radius1=r, radius2=r2, depth=h, location=(x, front + r, -(ybase - h / 2)))
    o = bpy.context.object; bpy.ops.object.shade_smooth(); return put(o, layer, m)

FACE_Y = -0.003          # the face's front surface
SEAMS = (0.10, 1.25, 1.66)
def face_ok(x, y, pad=0.012):
    if any(abs(y - s_) < 0.03 for s_ in SEAMS): return False
    if 0.07 - pad < x < 0.93 + pad and 0.10 - pad < y < 1.21 + pad: return False      # under the viewfinder
    if not (0.04 < x < 0.96 and 0.035 < y < BH - 0.035): return False
    r = CR - 0.019 - pad
    cx, cy = min(max(x, 0.024 + r + pad), 0.976 - r - pad), min(max(y, 0.024 + r + pad), BH - 0.024 - r - pad)
    return math.hypot(x - cx, y - cy) <= r
def scatter(n, seed, pad=0.015):
    rnd = random.Random(seed); out = []; k = 0
    while len(out) < n and k < n * 60:
        k += 1
        x, y = rnd.uniform(0.04, 0.96), rnd.uniform(0.03, BH - 0.03)
        if face_ok(x, y, pad): out.append((x, y, rnd))
    return out

PAL = {"pink": 0xE0708F, "gold": 0xD9B45A, "mint": 0x8ED1B8, "sky": 0x6CB6E0, "white": 0xF2F0EC, "cyan": 0x3EC4DE,
       "lime": 0x9AD14E, "violet": 0x9B6BDE, "red": 0xC8302E, "blue": 0x2F62B8, "yellow": 0xE8C03A, "green": 0x3A9E5C}
EM = {k: enamel("e_" + k, v) for k, v in PAL.items()}
def em(c):
    if isinstance(c, str): return EM[c]
    key = "x%06x" % c
    if key not in EM: EM[key] = enamel("e_" + key, c)
    return EM[key]

def pattern(kind):
    L, F = "plate", FACE_Y - 0.0002
    if kind == "dots":
        for x, y, r in scatter(40, 1): disc("dot", L, em(tint(T["face"], 0.6)), x, y, r.uniform(0.007, 0.014), 0.0012, front=F - 0.0012, edge=0.0005, verts=32)
    elif kind == "hearts":
        for x, y, r in scatter(26, 2): prism("ht", L, em(tint(T["face"], 0.4)), heart_pts(r.uniform(0.014, 0.022)), x, y, 0.0012, F - 0.0012, edge=0.0004, rot=r.uniform(-0.4, 0.4))
    elif kind == "scratches":
        sm = mat("scr", 0x8A8A8E, rough=0.35, metal=0.8)
        for x, y, r in scatter(46, 3, pad=0.02):
            o = slab("scr", L, sm, x, y, r.uniform(0.04, 0.12), 0.0018, 0.0008, 0.0004, front=F - 0.0003, edge=0.0001)
            o.rotation_euler[1] = r.uniform(-0.6, 0.6)
    elif kind in ("pinstripe",):
        slab("pin", L, M["gold"], 0.5, BH / 2, 1 - 0.07, BH - 0.07, max(0.01, CR - 0.04), 0.0008, front=F - 0.0004, edge=0.0002)
        slab("pinin", L, M["face"], 0.5, BH / 2, 1 - 0.078, BH - 0.078, max(0.01, CR - 0.044), 0.0009, front=F - 0.00045, edge=0.0002)
    elif kind == "stars_gold":
        for x, y, r in scatter(18, 4): prism("st", L, M["gold"], star_pts(r.uniform(0.011, 0.018)), x, y, 0.0015, F - 0.0015, edge=0.0005, rot=r.uniform(-0.3, 0.3))
        if T["shape"] == "classic" and T["frame_kind"] != "brushed": pattern("pinstripe")
    elif kind == "confetti":
        cols = ["pink", "cyan", "yellow", "lime", "violet"]
        for x, y, r in scatter(60, 5):
            o = slab("cf", L, em(cols[r.randrange(5)]), x, y, r.uniform(0.014, 0.024), 0.006, 0.002, 0.001, front=F - 0.001, edge=0.0003)
            o.rotation_euler[1] = r.uniform(0, math.pi)
    elif kind == "rainbow_stripe":
        for k, c in enumerate((0xC94F38, 0xD98E3A, 0xD9B648, 0x5A955F)):
            slab("rb", L, em(c), 0.5, 0.032 + k * 0.016 + 0.008, 0.90, 0.016, 0.002, 0.001, front=F - 0.001, edge=0.0002)
    elif kind == "waves":
        wm = em(tint(T["face"], 0.45))
        for yy in (0.03, 0.075, 1.70, 1.74):
            pts = [(0.06 + i * 0.88 / 60, yy + 0.006 * math.sin(i * 0.9), F - 0.0008) for i in range(61)]
            pts = [p_ for p_ in pts if face_ok(p_[0], p_[1], 0.0) or yy < 0.1]
            if len(pts) > 2: tube("wave", L, wm, pts, 0.0016)
    elif kind == "night_stars":
        for x, y, r in scatter(40, 6, pad=0.01):
            if r.random() < 0.25: prism("ns", L, M["silver"], star_pts(r.uniform(0.008, 0.013), 4, 0.3), x, y, 0.001, F - 0.001, edge=0.0003)
            else: disc("nd", L, M["silver"], x, y, r.uniform(0.002, 0.004), 0.0008, front=F - 0.0008, edge=0.0002, verts=16)
    elif kind == "rain":
        dm = mat("raind", tint(T["face"], 0.5), rough=0.05, coat=1.0)
        for x, y, r in scatter(30, 7): prism("rd", L, dm, [(0.007 * math.cos(a), 0.007 * math.sin(a)) for a in [math.radians(-30 + 240 * i / 20) for i in range(21)]] + [(0, 0.02)], x, y, 0.0016, F - 0.0016, edge=0.0007)
    elif kind == "hazard":
        for x0 in (0.06, 0.70):
            for k in range(6):
                o = slab("hz", L, M["black"] if k % 2 == 0 else em(tint(T["face"], -0.1)), x0 + 0.02 + k * 0.04, 0.055, 0.016, 0.06, 0.001, 0.001, front=F - 0.001, edge=0.0002)
                o.rotation_euler[1] = math.radians(30)
    elif kind == "snowdots":
        for x, y, r in scatter(34, 8):
            if r.random() < 0.3:
                for a in range(3):
                    o = slab("sf", L, M["white"], x, y, 0.028, 0.0028, 0.001, 0.0012, front=F - 0.0012, edge=0.0003); o.rotation_euler[1] = a * math.pi / 3
            else: disc("sd", L, M["white"], x, y, r.uniform(0.003, 0.006), 0.0012, front=F - 0.0012, edge=0.0004, verts=20)
    elif kind == "ribs":
        rm = mat("rib", tint(T["face"], -0.22), rough=0.45, coat=0.2)
        for xx in (0.045, 0.965):
            slab("rib", L, rm, xx, BH / 2, 0.006, BH - 0.25, 0.003, 0.0012, front=F - 0.0008, edge=0.0005)
        for yy in (0.06,):
            for xx in (0.2, 0.8):
                pass
    elif kind == "lattice":
        for x, y, r in scatter(22, 9): prism("lt", L, M["gold"], star_pts(0.012, 8, 0.62), x, y, 0.0012, F - 0.0012, edge=0.0004)
        pattern("pinstripe")
    elif kind == "sprinkles":
        cols = ["pink", "yellow", "white", "mint"]
        for x, y, r in scatter(70, 10):
            o = slab("sp", L, em(cols[r.randrange(4)]), x, y, 0.016, 0.0045, 0.00225, 0.0022, front=F - 0.002, edge=0.001)
            o.rotation_euler[1] = r.uniform(0, math.pi)
    elif kind == "lace":
        lm = em(tint(T["face"], 0.55))
        for x, y, r in scatter(24, 11):
            for k in range(5):
                a = 2 * math.pi * k / 5
                disc("lp", L, lm, x + 0.007 * math.cos(a), y + 0.007 * math.sin(a), 0.0045, 0.001, front=F - 0.001, edge=0.0003, verts=20)
            disc("lc", L, M["gold"], x, y, 0.0028, 0.0012, front=F - 0.0012, edge=0.0003, verts=16)
    elif kind == "sparkle":
        for x, y, r in scatter(30, 12, pad=0.01):
            if r.random() < 0.4: prism("sk", L, M["gold"], star_pts(r.uniform(0.009, 0.015), 4, 0.25), x, y, 0.001, F - 0.001, edge=0.0003)
            else: disc("sk", L, M["gold"], x, y, r.uniform(0.002, 0.0035), 0.0008, front=F - 0.0008, edge=0.0002, verts=16)
    elif kind == "primary_dots":
        cols = [0x2F62B8, 0xE0B53A, 0x3A9E5C, 0xF2F0EC]
        for x, y, r in scatter(34, 13): disc("pd", L, em(cols[r.randrange(4)]), x, y, r.uniform(0.008, 0.013), 0.0012, front=F - 0.0012, edge=0.0005, verts=32)

# pins in the gutters beside the viewfinder (app coords, like MoodGrid.leftPin / rightPin)
PIN_L, PIN_R, PD = (0.036, 1.0493), (0.964, 1.1093), 0.056
def pin(kind, x, y, d, L="plate"):
    F = FACE_Y - 0.0004
    if kind is None: return
    if kind in ("star", "star_gold"):
        prism("pstar", L, em("gold") if kind == "star" else M["gold"], star_pts(d / 2), x, y, 0.008, F - 0.008, edge=0.0025)
    elif kind.startswith("heart"):
        c = {"heart": 0xB8405A, "heart_green": 0x3A9E5C, "heart_rose": 0xC98A80}[kind]
        prism("pheart", L, em(c), heart_pts(d / 2), x, y, 0.008, F - 0.008, edge=0.0028)
    elif kind == "skull":
        sphere("skull", L, M["bone"], x, y - d * 0.06, d * 0.4, F - d * 0.25, flat=0.55)
        slab("jaw", L, M["bone"], x, y + d * 0.28, d * 0.42, d * 0.22, d * 0.06, d * 0.12, front=F - d * 0.16, edge=0.002)
        for ex in (-1, 1): disc("eye", L, M["black"], x + ex * d * 0.15, y - d * 0.04, d * 0.1, 0.002, front=F - d * 0.25 - 0.0015, edge=0.0005, verts=24)
    elif kind == "disco":
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=d / 2, location=(x, F - d / 2, -y))
        o = bpy.context.object; put(o, L, mat("mirror", 0xDADCE2, rough=0.05, metal=1.0))
    elif kind == "qmark":
        text("?", L, M["silver"], x, y, d * 1.1, F - 0.004, extrude=0.003)
    elif kind == "leaf":
        prism("leaf", L, em(0x4E8F4A), leaf_pts(d, d * 0.5), x, y, 0.006, F - 0.006, edge=0.0022, rot=math.radians(50))
    elif kind == "drop":
        prism("drop", L, M["glass"], [(d * 0.3 * math.cos(a), d * 0.3 * math.sin(a) - d * 0.1) for a in [math.radians(-30 + 240 * i / 24) for i in range(25)]] + [(0, d * 0.42)], x, y, 0.01, F - 0.01, edge=0.004)
    elif kind == "bolt":
        pts = [(0.1, 0.5), (-0.28, -0.04), (-0.02, -0.04), (-0.12, -0.5), (0.28, 0.08), (0.02, 0.08)]
        prism("bolt", L, em(0xE8D23A), [(px * d * 1.2, py * d * 1.2) for px, py in pts], x, y, 0.007, F - 0.007, edge=0.002)
    elif kind == "holly":
        for a in (35, 145): prism("holly", L, em(0x2D6B3A), leaf_pts(d * 0.62, d * 0.3), x, y - d * 0.05, 0.005, F - 0.005, edge=0.0018, rot=math.radians(a))
        for k in range(3): sphere("berry", L, em(0xB3202A), x + (k - 1) * d * 0.13, y + d * 0.1 - (0.04 * d if k == 1 else 0), d * 0.1, F - 0.008)
    elif kind == "bat":
        pts = [(0, 0.12), (0.12, 0.2), (0.25, 0.32), (0.5, 0.12), (0.4, 0.0), (0.3, 0.06), (0.2, -0.06), (0.1, 0.0), (0, -0.12)]
        full = [(px * d * 1.3, py * d * 1.3) for px, py in pts] + [(-px * d * 1.3, py * d * 1.3) for px, py in reversed(pts[1:-1])]
        prism("bat", L, mat("batm", 0x1C1420, rough=0.5, coat=0.4), full, x, y, 0.005, F - 0.005, edge=0.0015)
    elif kind == "star8":
        prism("s8", L, M["gold"], star_pts(d / 2, 8, 0.62), x, y, 0.006, F - 0.006, edge=0.0018)
    elif kind.startswith("balloon"):
        c = 0xD45A82 if kind.endswith("pink") else 0xE0B53A
        sphere("bal", L, enamel("balm" + kind, c, rough=0.12), x, y - d * 0.1, d * 0.42, F - 0.01, flat=0.7)
        cone("knot", L, enamel("balk" + kind, c), x, y + d * 0.36, d * 0.06, d * 0.08, F - 0.01)
    elif kind == "moonstar_pin":
        prism("moon", L, M["gold"], crescent_pts(d / 2), x, y, 0.006, F - 0.006, edge=0.0018)
    elif kind == "blossom":
        for k in range(5):
            a = 2 * math.pi * k / 5 + math.pi / 2
            sphere("petal", L, M["white"], x + d * 0.22 * math.cos(a), y - d * 0.22 * math.sin(a), d * 0.17, F - 0.004, flat=0.35)
        sphere("bc", L, M["gold"], x, y, d * 0.1, F - 0.006, flat=0.5)
    elif kind == "spark":
        prism("spark", L, M["gold"], star_pts(d / 2, 4, 0.28), x, y, 0.005, F - 0.005, edge=0.0015)
    elif kind == "diploma":
        bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=d * 0.16, depth=d * 1.0, location=(x, F - d * 0.16, -y), rotation=(0, math.radians(90 - 35), 0))
        o = bpy.context.object; bpy.ops.object.shade_smooth(); put(o, L, mat("paper", 0xEFE8D8, rough=0.7))
        bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=d * 0.175, depth=d * 0.12, location=(x, F - d * 0.16, -y), rotation=(0, math.radians(90 - 35), 0))
        o = bpy.context.object; bpy.ops.object.shade_smooth(); put(o, L, em(0x9E1E2A))
    elif kind == "diamond_gem":
        bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=d / 2, depth=d * 0.6, location=(x, F - d * 0.2, -y), rotation=(math.pi / 2, 0, 0))
        put(bpy.context.object, L, M["gold"])

def top(kind):
    L = "top"
    F = FACE_Y - 0.006
    if kind == "googly":
        for gx, lx, ly in ((0.19, 0.35, 0.3), (0.285, -0.3, 0.35)):
            d = 0.085; gy = -0.018
            disc("gw", L, M["white"], gx, gy, d / 2, 0.012, front=F - 0.012, edge=0.003)
            disc("gp", L, M["black"], gx + lx * d * 0.22, gy + ly * d * 0.22, d * 0.2, 0.004, front=F - 0.015, edge=0.001)
            sphere("gd", L, M["glass"], gx, gy, d * 0.47, F - 0.03, flat=0.35)
    elif kind == "spikes":
        for k in range(7): cone("spike", L, M["chrome"], 0.08 + 0.0357 + k * 0.0714, 0.012, 0.03, 0.09, F - 0.03)
    elif kind == "diamonds":
        for gx in (0.06, 0.94): pin("diamond_gem", gx, 0.05, 0.045, L="plate")
    elif kind == "crown":
        cx_, base = FLASH[0] + FLASH[2] / 2 + 0.006, -LIFT + 0.012
        w, h = FLASH[2] * 0.9, 0.075
        pts = [(-w / 2, 0), (w / 2, 0), (w / 2, h), (w * 0.3, h * 0.45), (w * 0.15, h * 0.95), (0, h * 0.45 + 0.008), (-w * 0.15, h * 0.95), (-w * 0.3, h * 0.45), (-w / 2, h)]
        prism("crown", L, M["gold"], pts, cx_, base, 0.03, -0.03 - 0.008, edge=0.004)
        for k, (jx, c) in enumerate(((-w / 2, 0x8E1B2E), (0, 0x1E3F8E), (w / 2, 0x8E1B2E), (-w * 0.15, 0xC7A24E), (w * 0.15, 0xC7A24E))):
            sphere("jewel", L, mat("jw%d" % k, c, rough=0.05, coat=1.0, metal=0.2) if k < 3 else M["gold"], cx_ + jx, base - (h if k < 3 else h * 0.95) - 0.006, 0.011 if k < 3 else 0.008, -0.045)
        slab("band", L, M["gold"], cx_, base - 0.012, w, 0.022, 0.004, 0.034, front=-0.044, edge=0.003)
        for k in range(5): sphere("bj", L, mat("bj%d" % k, (0x8E1B2E, 0x1E6E4A)[k % 2], rough=0.05, coat=1.0), cx_ - w * 0.36 + k * w * 0.18, base - 0.012, 0.006, -0.05)
    elif kind == "drips":
        sm = mat("slime", 0x6E9A2E, rough=0.08, coat=1.0, transmission=0.25)
        for dx, dl in ((0.05, 0.16), (0.17, 0.085), (0.25, 0.08), (0.89, 0.09), (0.95, 0.22)):
            tube("drip", L, sm, [(dx, -0.004, F - 0.004), (dx, dl - 0.012, F - 0.004)], 0.008)
            sphere("dripend", L, sm, dx, dl - 0.012, 0.0125, F - 0.014)
        tube("lip", L, sm, [(0.02 + i * 0.008, 0.002 + 0.003 * math.sin(i), F - 0.004) for i in range(36)], 0.007)
        tube("lip2", L, sm, [(0.86 + i * 0.008, 0.002 + 0.003 * math.sin(i), F - 0.004) for i in range(15)], 0.007)
    elif kind == "party_stars":
        prism("ps", L, em("cyan"), star_pts(0.024), 0.2, -0.024, 0.008, F - 0.008, edge=0.002)
        prism("ps", L, em("pink"), star_pts(0.019), 0.12, -0.02, 0.008, F - 0.008, edge=0.002, rot=0.3)
    elif kind == "sun":
        cx_, cy_, d = 0.07, -0.024, 0.085
        disc("sun", L, em(0xE3A33A), cx_, cy_, d * 0.3, 0.008, front=F - 0.008, edge=0.003)
        for k in range(12):
            a = 2 * math.pi * k / 12
            prism("ray", L, em(0xE3A33A), [(-0.006, 0), (0.006, 0), (0, d * 0.16)], cx_ + d * 0.36 * math.sin(a), cy_ - d * 0.36 * math.cos(a), 0.005, F - 0.005, edge=0.0012, rot=-a)
    elif kind == "cloud":
        for (ox, oy, r_) in ((-0.045, 0.005, 0.03), (0, -0.012, 0.04), (0.045, 0.004, 0.032), (0.02, 0.01, 0.03), (-0.02, 0.012, 0.03)):
            sphere("cl", L, mat("cloud", 0xEEF1F4, rough=0.6), 0.12 + ox, -0.02 + oy, r_, F - 0.012, flat=0.5)
    elif kind == "bolt_top":
        pts = [(0.1, 0.5), (-0.28, -0.04), (-0.02, -0.04), (-0.12, -0.5), (0.28, 0.08), (0.02, 0.08)]
        prism("bolt", L, em(0xE8D23A), [(px * 0.08, py * 0.08) for px, py in pts], 0.16, -0.035, 0.01, F - 0.01, edge=0.003, rot=math.radians(14))
    elif kind == "snowcap":
        sn = mat("snow", 0xF6F8FA, rough=0.7)
        try:
            b_ = sn.node_tree.nodes["Principled BSDF"]; setin(b_, ("Subsurface Weight", "Subsurface"), 0.3)
        except Exception: pass
        rnd = random.Random(21)
        for k in range(16):
            x_ = 0.06 + k * 0.034
            sphere("snow", L, sn, x_, 0.004 + rnd.uniform(-0.004, 0.004), 0.024 + rnd.uniform(-0.004, 0.006), F - 0.02, flat=0.6)
    elif kind == "bauble":
        sphere("bauble", L, mat("baum", T["part"] if THEME != "christmas" else 0xC7A24E, rough=0.06, metal=0.9), 0.08, -0.03, 0.03, F - 0.03)
        disc("bcap", L, M["gold"], 0.08, -0.062, 0.008, 0.01, front=F - 0.025, edge=0.002)
    elif kind == "stem":
        tube("stem", L, mat("stemm", 0x4A5E24, rough=0.6, noise=(300, 0.3)), [(0.2, 0.004, F - 0.01), (0.198, -0.03, F - 0.01), (0.212, -0.058, F - 0.01), (0.232, -0.066, F - 0.01)], 0.012)
    elif kind == "spider":
        tube("thread", L, M["silver"], [(0.33, -0.002, F - 0.012), (0.33, 0.085, F - 0.012)], 0.0007)
        sm = mat("spid", 0x141018, rough=0.3, coat=0.6)
        sphere("sbody", L, sm, 0.33, 0.1, 0.016, F - 0.02); sphere("shead", L, sm, 0.33, 0.083, 0.009, F - 0.02)
        for s_ in (-1, 1):
            for k in range(4):
                a = math.radians(-40 + k * 27)
                tube("leg", L, sm, [(0.33, 0.1, F - 0.02), (0.33 + s_ * 0.022 * math.cos(a), 0.1 + 0.022 * math.sin(a) - 0.008, F - 0.022), (0.33 + s_ * 0.032 * math.cos(a), 0.1 + 0.03 * math.sin(a) + 0.01, F - 0.02)], 0.0015)
    elif kind == "crescent":
        prism("cres", L, M["gold"], crescent_pts(0.04), 0.1, -0.032, 0.012, F - 0.012, edge=0.003, rot=math.radians(-20))
    elif kind == "lantern":
        tube("chain", L, M["gold"], [(0.3, -0.002, F - 0.02), (0.3, 0.048, F - 0.02)], 0.0012)
        cone("ltop", L, M["gold"], 0.3, 0.058, 0.02, 0.014, F - 0.03)
        bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.018, depth=0.04, location=(0.3, F - 0.03 + 0.018, -0.079))
        o = bpy.context.object; put(o, L, mat("lglass", 0xF2B04A, rough=0.2, emission=(srgb(0xFFB24A), 2.5), transmission=0.3))
        bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.0195, depth=0.006, location=(0.3, F - 0.03 + 0.018, -0.1))
        put(bpy.context.object, L, M["gold"])
        for k in range(4):
            bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.0015, depth=0.04, location=(0.3 + (k - 1.5) * 0.011, F - 0.035, -0.079))
            put(bpy.context.object, L, M["gold"])
    elif kind == "cone":
        cx_, base = 0.09, 0.0
        cone("hat", L, enamel("hatm", 0xC9476F, rough=0.3), cx_, base, 0.032, 0.085, F - 0.032)
        for k in range(3):
            bpy.ops.mesh.primitive_torus_add(major_radius=0.032 * (1 - (k + 0.5) / 3.3), minor_radius=0.0028, location=(cx_, F - 0.032, -(base - (k + 0.5) * 0.085 / 3.3)))
            put(bpy.context.object, L, em("white"))
        sphere("pom", L, mat("pomm", 0xF4F0E8, rough=0.9), cx_, base - 0.088, 0.011, F - 0.03)
    elif kind in ("bunting", "garland", "pearls"):
        x0, x1 = 0.09, 0.31
        string = [(x0 + (x1 - x0) * i / 30, 0.006 + 0.018 * math.sin(math.pi * i / 30), F - 0.008) for i in range(31)]
        if kind == "pearls":
            for i in range(0, 31):
                px, py, _ = string[i]; sphere("pearl", L, mat("pearl", 0xF3EEE6, rough=0.15, coat=1.0), px, py, 0.0058, F - 0.012)
        else:
            tube("str", L, M["gold"] if kind == "garland" else mat("cord", 0xE8E2D6, rough=0.7), string, 0.0012)
            cols = [0xD45A82, 0xE0B53A, 0x5AB0D8, 0xF2F0EC] if kind == "bunting" else None
            for k, i in enumerate(range(3, 30, 5)):
                px, py, _ = string[i]
                if kind == "bunting":
                    prism("flag", L, em(cols[k % 4]), [(-0.014, 0), (0.014, 0), (0, -0.032)], px, py, 0.003, F - 0.01, edge=0.0008)
                else:
                    tube("hang", L, M["gold"], [(px, py, F - 0.01), (px, py + 0.012, F - 0.01)], 0.0007)
                    if k % 2 == 0: prism("gs", L, M["gold"], star_pts(0.011, 8, 0.6), px, py + 0.022, 0.004, F - 0.012, edge=0.001)
                    else: prism("gc", L, M["gold"], crescent_pts(0.011), px, py + 0.022, 0.004, F - 0.012, edge=0.001)
    elif kind == "moonstar":
        prism("ms", L, M["gold"], crescent_pts(0.04), 0.09, -0.035, 0.012, F - 0.012, edge=0.003, rot=math.radians(-25))
        prism("mss", L, M["gold"], star_pts(0.014), 0.125, -0.05, 0.008, F - 0.01, edge=0.002)
    elif kind == "rings":
        for k, (ox, rx) in enumerate(((-0.018, 0.35), (0.018, -0.35))):
            bpy.ops.mesh.primitive_torus_add(major_radius=0.03, minor_radius=0.0065, major_segments=96, minor_segments=24,
                                             location=(0.1 + ox, F - 0.04, 0.035), rotation=(math.pi / 2 + rx * 0.5, rx, 0))
            o = bpy.context.object; bpy.ops.object.shade_smooth(); put(o, L, M["gold"])
    elif kind == "firework":
        for (cx_, cy_, d, m_) in ((0.1, -0.05, 0.13, M["gold"]), (0.23, -0.065, 0.075, M["silver"])):
            for k in range(16):
                a = 2 * math.pi * k / 16
                r0, r1 = d * 0.12, d * 0.5 * (0.85 if k % 2 else 1)
                tube("fw", L, m_, [(cx_ + r0 * math.cos(a), cy_ + r0 * math.sin(a), F - 0.02), (cx_ + r1 * math.cos(a), cy_ + r1 * math.sin(a), F - 0.02)], 0.0014)
                sphere("fwt", L, mat("fwg", 0xFFE6A0, rough=0.2, emission=(srgb(0xFFD27A), 1.5)), cx_ + r1 * math.cos(a), cy_ + r1 * math.sin(a), 0.0032, F - 0.022)
            sphere("fwc", L, m_, cx_, cy_, d * 0.07, F - 0.022)
    elif kind == "pinwheel":
        cx_, cy_ = 0.09, -0.05
        tube("stick", L, mat("wood", 0xC9A27A, rough=0.6), [(cx_, cy_, F - 0.012), (cx_ + 0.004, 0.006, F - 0.012)], 0.0028)
        for k, c in enumerate((0xC8302E, 0x2F62B8, 0xE0B53A, 0x3A9E5C)):
            prism("blade", L, em(c), [(0, 0), (0.042, 0), (0.0, 0.042)], cx_, cy_, 0.003, F - 0.02, edge=0.0008, rot=k * math.pi / 2 + 0.3)
        sphere("pc", L, em("white"), cx_, cy_, 0.006, F - 0.024)
    elif kind == "rainbow":
        for k, c in enumerate((0xC8302E, 0xE08A2E, 0xE0B53A, 0x3A9E5C, 0x2F62B8)):
            r_ = 0.075 - k * 0.011
            tube("arc", L, em(c), [(0.2 + r_ * math.cos(math.pi * i / 40), 0.01 - r_ * math.sin(math.pi * i / 40), F - 0.006) for i in range(41)], 0.0052)
    elif kind == "mortarboard":
        # build 26: a bigger cap (owner said it was too small): black board seen from slightly above, gold tassel
        cx_, cy_ = 0.16, -0.075
        bm = mat("board", 0x0C0D12, rough=0.6, noise=(800, 0.1))
        bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=0.062, depth=0.07, location=(cx_, F - 0.07, -(cy_ + 0.045)))
        o = bpy.context.object; bpy.ops.object.shade_smooth(); put(o, L, bm)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(cx_, F - 0.07, -cy_))
        o = bpy.context.object; o.rotation_mode = "ZXY"; o.rotation_euler = (math.radians(62), 0, math.radians(45))
        o.scale = (0.17, 0.17, 0.011); bpy.ops.object.transform_apply(scale=True, rotation=True)
        mod = o.modifiers.new("bev", "BEVEL"); mod.width = 0.003; mod.segments = 2
        put(o, L, bm)
        sphere("button", L, M["gold"], cx_, cy_ - 0.004, 0.009, F - 0.16)
        tube("tassel", L, M["gold"], [(cx_, cy_ - 0.004, F - 0.16), (cx_ + 0.07, cy_ + 0.012, F - 0.17), (cx_ + 0.105, cy_ + 0.03, F - 0.17), (cx_ + 0.11, cy_ + 0.075, F - 0.17)], 0.003)
        cone("tend", L, M["gold"], cx_ + 0.11, cy_ + 0.115, 0.011, 0.042, F - 0.18)
    elif kind == "solitaire":
        cx_, cy_ = 0.1, -0.03
        bpy.ops.mesh.primitive_torus_add(major_radius=0.034, minor_radius=0.0055, major_segments=96, minor_segments=24, location=(cx_, F - 0.04, -cy_), rotation=(math.pi / 2 + 0.25, 0, 0))
        o = bpy.context.object; bpy.ops.object.shade_smooth(); put(o, L, mat("rg", 0xD9A592, rough=0.15, metal=1.0))
        bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.016, depth=0.016, location=(cx_, F - 0.04, -(cy_ - 0.034 - 0.012)), rotation=(math.pi, 0, 0))
        put(bpy.context.object, L, M["glass"])
        bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.016, radius2=0.009, depth=0.006, location=(cx_, F - 0.04, -(cy_ - 0.034 - 0.023)))
        put(bpy.context.object, L, M["glass"])
        for (sx, sy, d) in ((0.2, -0.05, 0.034), (0.25, -0.026, 0.022)):
            prism("sp", L, M["silver"], star_pts(d / 2, 4, 0.25), sx, sy, 0.003, F - 0.01, edge=0.0008)

if T["pattern"]: pattern(T["pattern"])
GROW = {"googly", "sun", "cloud", "bolt_top", "bauble", "stem", "crescent", "lantern", "cone", "moonstar", "rings", "firework",
        "pinwheel", "solitaire", "party_stars", "spider"}
for kind in T["top"]:
    before = set(o.name for o in bpy.data.objects)
    top(kind)
    if kind in GROW:
        new = [o for o in bpy.data.objects if o.name not in before and o.type in ("MESH", "CURVE")]
        if new:
            xs = [v[0] for o in new for v in [o.matrix_world @ __import__("mathutils").Vector(c) for c in o.bound_box]]
            px_ = (min(xs) + max(xs)) / 2
            for o in new:
                o.location = (px_ + (o.location[0] - px_) * 1.4, FACE_Y + (o.location[1] - FACE_Y) * 1.4, o.location[2] * 1.4)
                o.scale = tuple(v * 1.4 for v in o.scale)
for kind, (px, py), sc_ in zip(T["pins"], (PIN_L, PIN_R), (1.0, 0.85)): pin(kind, px, py, PD * sc_)
if T["bezel"] == "hearts":
    for hx in (WIN[0] + 0.012, WIN[0] + WIN[2] - 0.012):
        prism("bh", "bezel", em(tint(T["part"], 0.15)), heart_pts(0.045), hx, WIN[1] + 0.008, 0.012, -0.045, edge=0.004)
elif T["bezel"] == "studs":
    for k in range(6):
        sx = WIN[0] + 0.2 + k * (WIN[2] - 0.4) / 5
        for sy in (WIN[1] + RING * 0.45, WIN[1] + WIN[3] - RING * 0.45):
            sphere("stud", "bezel", M["chrome"], sx, sy, 0.011, -0.042, flat=0.6)
# a shadow catcher just over the top of the face for the toppers that hang onto the body
bpy.ops.mesh.primitive_plane_add(size=1, location=(0.5, FACE_Y - 0.0005, -0.14), rotation=(math.pi / 2, 0, 0))
tcp = bpy.context.object; tcp.scale = (0.98, 0.28, 1); put(tcp, "topcatch", mat("tcm", (1, 1, 1, 1))); tcp.is_shadow_catcher = True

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
    "flash": (["flash"], ["plate"], [], (FLASH[0] - 0.04, -(LIFT + 0.045), FLASH[0] + FLASH[2] + 0.04, 0.02), PX),
    "top": (["top"], ["plate", "flash"], ["topcatch", "wall"], (-0.12, -(LIFT + 0.13), 1.12, 0.25), PX),
    "strap": (["strap"], ["plate"], ["wall"], (-0.10, LUG[1] - 0.05, 0.03, BH - 0.1), PX),
}
ONLY = os.environ.get("RB_ONLY", "")
lc = bpy.context.view_layer.layer_collection
for name, (show, hold, catch, rect, px) in PASSES.items():
    if ONLY and name not in ONLY.split(","): continue
    if any(c not in COLL for c in show): continue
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
