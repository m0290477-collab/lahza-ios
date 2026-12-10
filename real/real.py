# Lahza photoreal concept render (original model, built in code). Blender 4.x, Cycles.
# Usage: blender -b -P real.py -- <theme> <shot> <out.png> [samples] [res_x res_y]
import bpy, bmesh, math, sys, os, glob
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
THEME = argv[0] if len(argv) > 0 else "sunny"
SHOT = argv[1] if len(argv) > 1 else "screen"
OUT = argv[2] if len(argv) > 2 else "/tmp/out.png"
SAMPLES = int(argv[3]) if len(argv) > 3 else 160
RX = int(argv[4]) if len(argv) > 4 else 1080
RY = int(argv[5]) if len(argv) > 5 else 1440
HERE = os.path.dirname(os.path.abspath(__file__))

def hexc(h, a=1.0):
    r, g, b = ((h >> 16) & 255) / 255, ((h >> 8) & 255) / 255, (h & 255) / 255
    lin = lambda c: c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (lin(r), lin(g), lin(b), a)

THEMES = {
    # the app's Sunny colourway: yellow body, teal parts, cream trim
    "sunny": dict(body=0xFCC94A, trim=0xF8EEDC, bezel=0x2EA3A3, buttons=0x2EA3A3, dial=0xF8EEDC, shutter=0xFCF7EB, back=0xF8EEDC, bg=0x121212),
    # orange: tangerine body, cream trim, charcoal parts
    "orange": dict(body=0xF2791F, trim=0xF6EEDF, bezel=0x2B2B30, buttons=0x2B2B30, dial=0xF6EEDF, shutter=0xFCF7EB, back=0xF6EEDF, bg=0x101010),
}
T = THEMES.get(THEME, THEMES["sunny"])

# ---------------------------------------------------------------- scene
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = SAMPLES
sc.cycles.use_adaptive_sampling = True
sc.cycles.adaptive_threshold = 0.015
sc.cycles.use_denoising = True
try:
    sc.cycles.denoiser = "OPENIMAGEDENOISE"
except Exception:
    pass
sc.cycles.max_bounces = 10
sc.cycles.transmission_bounces = 8
sc.cycles.glossy_bounces = 6
sc.render.resolution_x = RX
sc.render.resolution_y = RY
sc.render.film_transparent = False
sc.view_settings.view_transform = "Standard"
try:
    sc.view_settings.look = "Medium High Contrast"
except Exception:
    pass
sc.view_settings.exposure = -0.5
sc.render.image_settings.file_format = "PNG"

def mat(name, color, rough=0.35, metal=0.0, coat=0.0, spec=0.5, emission=None, transmission=0.0, ior=1.45, bump=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = color
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    for k in ("Coat Weight", "Clearcoat"):
        if k in b.inputs: b.inputs[k].default_value = coat
    for k in ("Coat Roughness", "Clearcoat Roughness"):
        if k in b.inputs: b.inputs[k].default_value = 0.06
    for k in ("Transmission Weight", "Transmission"):
        if k in b.inputs: b.inputs[k].default_value = transmission
    b.inputs["IOR"].default_value = ior
    if emission is not None:
        for k in ("Emission Color", "Emission"):
            if k in b.inputs: b.inputs[k].default_value = emission[0]
        if "Emission Strength" in b.inputs: b.inputs["Emission Strength"].default_value = emission[1]
    if bump:
        # fine moulded-plastic micro texture (noise -> bump)
        n = nt.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = bump[0]
        if "Detail" in n.inputs: n.inputs["Detail"].default_value = 8
        bp = nt.nodes.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = bump[1]; bp.inputs["Distance"].default_value = 0.0005
        nt.links.new(n.outputs["Fac"], bp.inputs["Height"]); nt.links.new(bp.outputs["Normal"], b.inputs["Normal"])
    return m

M = {
    "body": mat("body", hexc(T["body"]), rough=0.3, coat=0.55, bump=(900, 0.06)),
    "back": mat("back", hexc(T["back"]), rough=0.42, bump=(1200, 0.08)),
    "bezel": mat("bezel", hexc(T["bezel"]), rough=0.28, coat=0.5, bump=(900, 0.05)),
    "buttons": mat("buttons", hexc(T["buttons"]), rough=0.3, coat=0.4),
    "trim": mat("trim", hexc(T["trim"]), rough=0.4, bump=(1100, 0.06)),
    "shutter": mat("shutter", hexc(T["shutter"]), rough=0.22, coat=0.8),
    "dial": mat("dial", hexc(T["dial"]), rough=0.3, coat=0.5, bump=(1500, 0.05)),
    "chrome": mat("chrome", (0.86, 0.86, 0.88, 1), rough=0.12, metal=1.0),
    "steel": mat("steel", (0.6, 0.6, 0.62, 1), rough=0.3, metal=1.0),
    "black": mat("black", (0.012, 0.012, 0.014, 1), rough=0.45),
    "rubber": mat("rubber", (0.02, 0.02, 0.022, 1), rough=0.75, bump=(400, 0.25)),
    "glass": mat("glass", (1, 1, 1, 1), rough=0.0, transmission=1.0, ior=1.52),
    "coated": mat("coated", (0.02, 0.03, 0.05, 1), rough=0.05, metal=0.6),
    "flash": mat("flash", (0.95, 0.95, 0.96, 1), rough=0.25, transmission=0.6, ior=1.49),
    "ink": mat("ink", (0.03, 0.03, 0.035, 1), rough=0.5),
    "led": mat("led", (0.2, 1, 0.3, 1), rough=0.3, emission=((0.2, 1, 0.35, 1), 6)),
    "red": mat("red", hexc(0xD83A2E), rough=0.35),
}

# screen: the viewfinder shows a photo (emission, like the live preview)
scr = bpy.data.materials.new("screen"); scr.use_nodes = True
nt = scr.node_tree; nt.nodes.clear()
tex = nt.nodes.new("ShaderNodeTexImage")
img_path = os.path.join(HERE, "scene.jpg")
if os.path.exists(img_path):
    tex.image = bpy.data.images.load(img_path)
    print("SCREEN IMAGE", tex.image.size[:])
else:
    print("NO SCREEN IMAGE", img_path)
em = nt.nodes.new("ShaderNodeEmission"); em.inputs["Strength"].default_value = 0.55
out = nt.nodes.new("ShaderNodeOutputMaterial")
nt.links.new(tex.outputs["Color"], em.inputs["Color"]); nt.links.new(em.outputs["Emission"], out.inputs["Surface"])

def add_obj(obj, m, coll=None):
    obj.data.materials.clear()
    obj.data.materials.append(m)
    return obj

def rbox(name, size, loc, m, bevel=0.01, seg=6, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object; o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0:
        mod = o.modifiers.new("bev", "BEVEL"); mod.width = bevel; mod.segments = seg; mod.limit_method = "NONE"
        mod.harden_normals = False
    bpy.ops.object.shade_smooth()
    return add_obj(o, m)

def cyl(name, r, depth, loc, m, rot=(math.pi / 2, 0, 0), verts=96, bevel=0.0015, seg=3):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    o = bpy.context.object; o.name = name
    if bevel > 0:
        mod = o.modifiers.new("bev", "BEVEL"); mod.width = bevel; mod.segments = seg; mod.limit_method = "ANGLE"
    bpy.ops.object.shade_smooth()
    try:
        o.data.use_auto_smooth = True
    except Exception:
        bpy.ops.object.shade_auto_smooth() if hasattr(bpy.ops.object, "shade_auto_smooth") else None
    return add_obj(o, m)

def knurl(name, r, depth, loc, m, n=72, h=0.0012):
    # ridges around a ring (real knurling, one small box per ridge)
    objs = []
    for i in range(n):
        a = 2 * math.pi * i / n
        x, z = loc[0] + r * math.cos(a), loc[2] + r * math.sin(a)
        bpy.ops.mesh.primitive_cube_add(size=1, location=(x, loc[1], z), rotation=(0, -a, 0))
        o = bpy.context.object
        o.scale = (h * 2, depth, 2 * math.pi * r / n * 0.5)
        objs.append(o)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.object; o.name = name
    bpy.ops.object.transform_apply(scale=True, rotation=True)
    mod = o.modifiers.new("bev", "BEVEL"); mod.width = h * 0.4; mod.segments = 2
    bpy.ops.object.shade_smooth()
    return add_obj(o, m)

def screw(loc, r=0.0042):
    s = cyl("screw", r, 0.002, loc, M["steel"], verts=32, bevel=0.0008, seg=3)
    rbox("slot1", (r * 1.6, 0.0012, r * 0.28), (loc[0], loc[1] - 0.0012, loc[2]), M["black"], bevel=0.0002, seg=1, rot=(0, math.radians(30), 0))
    rbox("slot2", (r * 1.6, 0.0012, r * 0.28), (loc[0], loc[1] - 0.0012, loc[2]), M["black"], bevel=0.0002, seg=1, rot=(0, math.radians(120), 0))

def text(s, size, loc, m, extrude=0.0006, align="CENTER", rot=(math.pi / 2, 0, 0)):
    bpy.ops.object.text_add(location=loc, rotation=rot)
    o = bpy.context.object
    o.data.body = s; o.data.size = size; o.data.extrude = extrude
    o.data.align_x = align; o.data.align_y = "CENTER"
    try:
        o.data.font = bpy.data.fonts.load("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
    except Exception:
        pass
    o.data.materials.append(m)
    return o

# ---------------------------------------------------------------- model (metres; front faces -Y)
W, H, D = 0.088, 0.138, 0.034
Y0 = -D / 2  # front face plane
# body: front shell in the body colour, back shell in trim, a seam between
rbox("front_shell", (W, D * 0.62, H), (0, -D * 0.19, 0), M["body"], bevel=0.008, seg=10)
rbox("back_shell", (W - 0.001, D * 0.42, H - 0.001), (0, D * 0.29, 0), M["back"], bevel=0.008, seg=10)
rbox("seam", (W - 0.0025, 0.0016, H - 0.0025), (0, D * 0.115, 0), M["black"], bevel=0.0065, seg=6)

# viewfinder: a thick bezel frame (a real hole cut by a boolean), the screen recessed behind glass
VW, VH, VZ = 0.068, 0.066, 0.010
bez = rbox("bezel", (VW, 0.006, VH), (0, Y0 - 0.0015, VZ), M["bezel"], bevel=0.0085, seg=10)
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, Y0 - 0.0015, VZ))
cut = bpy.context.object; cut.scale = (VW - 0.012, 0.02, VH - 0.012); bpy.ops.object.transform_apply(scale=True)
cb = cut.modifiers.new("bev", "BEVEL"); cb.width = 0.005; cb.segments = 8
bm_ = bez.modifiers.new("hole", "BOOLEAN"); bm_.operation = "DIFFERENCE"; bm_.object = cut
try:
    bm_.solver = "EXACT"
except Exception:
    pass
bez.modifiers.move(len(bez.modifiers) - 1, 0)
cut.hide_render = True; cut.hide_viewport = True
rbox("screen_well", (VW - 0.010, 0.002, VH - 0.010), (0, Y0 + 0.0005, VZ), M["black"], bevel=0.005, seg=6)
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, Y0 - 0.0007, VZ), rotation=(math.pi / 2, 0, 0))
p = bpy.context.object; p.scale = (VW - 0.013, VH - 0.013, 1); bpy.ops.object.transform_apply(scale=True)
add_obj(p, scr)
rbox("glass", (VW - 0.0125, 0.001, VH - 0.0125), (0, Y0 - 0.0016, VZ), M["glass"], bevel=0.0045, seg=6)
# a slim chrome lip inside the bezel opening
rbox("lip", (VW - 0.0115, 0.0008, VH - 0.0115), (0, Y0 - 0.0004, VZ), M["chrome"], bevel=0.0052, seg=6)

# taking lens (top-left of the face): knurled bezel ring, black barrel, multi-coated glass
LX, LZ = -0.023, 0.0565
cyl("lens_ring", 0.0095, 0.006, (LX, Y0 - 0.003, LZ), M["buttons"], bevel=0.001)
knurl("lens_knurl", 0.0095, 0.0045, (LX, Y0 - 0.0032, LZ), M["buttons"], n=64, h=0.0007)
cyl("lens_barrel", 0.007, 0.009, (LX, Y0 - 0.0055, LZ), M["black"], bevel=0.0008)
cyl("lens_chrome", 0.0073, 0.0012, (LX, Y0 - 0.0098, LZ), M["chrome"], bevel=0.0004)
cyl("lens_inner", 0.0052, 0.002, (LX, Y0 - 0.0075, LZ), M["coated"], bevel=0.0003)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.006, location=(LX, Y0 - 0.0045, LZ), segments=64, ring_count=32)
g = bpy.context.object; g.scale = (1, 0.42, 1); bpy.ops.object.transform_apply(scale=True); bpy.ops.object.shade_smooth(); add_obj(g, M["glass"])

# flash block on top right, frosted diffuser with fresnel lines
FX = 0.022
rbox("flash_body", (0.034, 0.022, 0.016), (FX, -0.002, H / 2 + 0.0055), M["bezel"], bevel=0.005, seg=8)
rbox("flash_lens", (0.026, 0.002, 0.0095), (FX, -0.0132, H / 2 + 0.0058), M["flash"], bevel=0.0018, seg=4)
for i in range(7):
    rbox("fresnel", (0.0004, 0.0006, 0.0085), (FX - 0.011 + i * 0.0037, -0.0144, H / 2 + 0.0058), M["flash"], bevel=0.0001, seg=1)

# nameplate (top centre) with ready LED
rbox("nameplate", (0.03, 0.0016, 0.0082), (0.006, Y0 - 0.0006, 0.0565), M["trim"], bevel=0.0028, seg=6)
t = text("lahza", 0.0058, (0.008, Y0 - 0.0016, 0.0563), M["ink"], extrude=0.0002)
cyl("led", 0.0011, 0.0012, (-0.0065, Y0 - 0.0016, 0.0565), M["led"], verts=24, bevel=0.0002)

# controls row
CZ = -0.0385
# frame counter
rbox("counter", (0.017, 0.003, 0.008), (-0.03, Y0 - 0.0012, CZ + 0.006), M["trim"], bevel=0.0018, seg=4)
rbox("counter_win", (0.013, 0.001, 0.005), (-0.03, Y0 - 0.0028, CZ + 0.006), M["black"], bevel=0.0008, seg=3)
text("012", 0.0042, (-0.03, Y0 - 0.0034, CZ + 0.0058), mat("digits", (0.95, 0.93, 0.85, 1), emission=((1, 0.95, 0.8, 1), 0.6)), extrude=0.0001)
# self-timer mini button
cyl("timer", 0.0042, 0.003, (-0.03, Y0 - 0.0015, CZ - 0.008), M["buttons"], bevel=0.0008)
# shutter: chrome collar + glossy cap
cyl("shutter_collar", 0.0128, 0.0032, (0, Y0 - 0.0016, CZ), M["chrome"], bevel=0.0008)
cyl("shutter_ring", 0.0118, 0.0044, (0, Y0 - 0.0028, CZ), M["buttons"], bevel=0.0012)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.0098, location=(0, Y0 - 0.0036, CZ), segments=64, ring_count=32)
cap = bpy.context.object; cap.scale = (1, 0.42, 1); bpy.ops.object.transform_apply(scale=True); bpy.ops.object.shade_smooth(); add_obj(cap, M["shutter"])
# look dial: knurled disc with printed marks
DX = 0.028
cyl("dial", 0.0108, 0.0052, (DX, Y0 - 0.0026, CZ), M["dial"], bevel=0.001)
knurl("dial_knurl", 0.0108, 0.0044, (DX, Y0 - 0.0026, CZ), M["dial"], n=60, h=0.0008)
for i in range(10):
    a = 2 * math.pi * i / 10
    rbox("mark", (0.0006, 0.0004, 0.0022), (DX + 0.0074 * math.sin(a), Y0 - 0.0054, CZ + 0.0074 * math.cos(a)), M["ink"], bevel=0.0001, seg=1, rot=(0, a, 0))
cyl("dial_hub", 0.0036, 0.0014, (DX, Y0 - 0.0056, CZ), M["dial"], bevel=0.0005)
cyl("dial_cap", 0.0016, 0.0008, (DX, Y0 - 0.0064, CZ), M["chrome"], bevel=0.0003)
rbox("dial_pointer", (0.0014, 0.001, 0.0024), (DX, Y0 - 0.0005, CZ + 0.0132), M["red"], bevel=0.0003, seg=2)

# print slot along the bottom
rbox("slot_frame", (0.06, 0.004, 0.0105), (0, Y0 - 0.0012, -0.0595), M["bezel"], bevel=0.0045, seg=8)
rbox("slot", (0.05, 0.004, 0.0024), (0, Y0 - 0.0022, -0.0595), M["black"], bevel=0.0009, seg=3)

# screws in the corners
for sx, sz in ((-0.0355, 0.0605), (0.0355, 0.0605), (-0.0355, -0.0605), (0.0355, -0.0605)):
    screw((sx, Y0 - 0.0004, sz), r=0.0031)

# side strap lug + braided strap
bpy.ops.mesh.primitive_torus_add(major_radius=0.0045, minor_radius=0.0012, location=(-W / 2 - 0.0012, 0, 0.04), rotation=(0, math.pi / 2, 0))
lug = bpy.context.object; bpy.ops.object.shade_smooth(); add_obj(lug, M["chrome"])
cu = bpy.data.curves.new("strap", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.0019; cu.bevel_resolution = 4
sp = cu.splines.new("BEZIER"); pts = [(-W / 2 - 0.003, 0, 0.04), (-W / 2 - 0.008, 0.006, -0.01), (-W / 2 - 0.012, 0.02, -0.055), (-W / 2 + 0.01, 0.05, -H / 2 + 0.002), (0.02, 0.07, -H / 2 + 0.002)]
sp.bezier_points.add(len(pts) - 1)
for bp_, pt in zip(sp.bezier_points, pts):
    bp_.co = pt; bp_.handle_left_type = bp_.handle_right_type = "AUTO"
so = bpy.data.objects.new("strap", cu); sc.collection.objects.link(so)
rope = mat("rope", hexc(T["bezel"]), rough=0.75)
w = rope.node_tree.nodes.new("ShaderNodeTexWave"); w.inputs["Scale"].default_value = 260
if "Distortion" in w.inputs: w.inputs["Distortion"].default_value = 2
bp2 = rope.node_tree.nodes.new("ShaderNodeBump"); bp2.inputs["Strength"].default_value = 0.6
rope.node_tree.links.new(w.outputs["Fac"], bp2.inputs["Height"]); rope.node_tree.links.new(bp2.outputs["Normal"], rope.node_tree.nodes["Principled BSDF"].inputs["Normal"])
cu.materials.append(rope)

# ---------------------------------------------------------------- stage
bg = hexc(T["bg"])
bpy.ops.mesh.primitive_plane_add(size=3, location=(0, 0.2, -H / 2 - 0.0005))
floor = bpy.context.object
add_obj(floor, mat("floor", (bg[0] * 1.2, bg[1] * 1.2, bg[2] * 1.2, 1), rough=0.5))
bpy.ops.mesh.primitive_plane_add(size=3, location=(0, 0.25, 0.5), rotation=(math.pi / 2, 0, 0))
add_obj(bpy.context.object, mat("wall", (bg[0] * 0.6, bg[1] * 0.6, bg[2] * 0.6, 1), rough=0.8))

world = bpy.data.worlds.new("w"); sc.world = world; world.use_nodes = True
wn = world.node_tree
env = wn.nodes.new("ShaderNodeTexEnvironment")
hdr = sorted(glob.glob(os.path.join(os.path.dirname(bpy.app.binary_path), "*", "datafiles", "studiolights", "world", "*.exr")))
pick = [h for h in hdr if "studio" in os.path.basename(h)] or [h for h in hdr if "interior" in os.path.basename(h)] or hdr
if pick:
    env.image = bpy.data.images.load(pick[0])
    print("HDRI", pick[0])
bgn = wn.nodes["Background"]; bgn.inputs["Strength"].default_value = 0.22
wn.links.new(env.outputs["Color"], bgn.inputs["Color"])

def area(name, loc, size, power, color=(1, 1, 1), target=(0, 0, 0)):
    ld = bpy.data.lights.new(name, "AREA"); ld.size = size; ld.energy = power; ld.color = color
    lo = bpy.data.objects.new(name, ld); sc.collection.objects.link(lo); lo.location = loc
    tc = lo.constraints.new("TRACK_TO"); e = bpy.data.objects.new(name + "_t", None); sc.collection.objects.link(e); e.location = target
    tc.target = e; tc.track_axis = "TRACK_NEGATIVE_Z"; tc.up_axis = "UP_Y"
area("key", (-0.35, -0.45, 0.35), 0.45, 22, (1, 0.96, 0.9))
area("fill", (0.45, -0.35, 0.05), 0.6, 6, (0.9, 0.95, 1))
area("rim", (0.25, 0.3, 0.35), 0.25, 16)
area("top", (0, -0.1, 0.5), 0.3, 5)

# ---------------------------------------------------------------- camera
cd = bpy.data.cameras.new("cam"); co = bpy.data.objects.new("cam", cd); sc.collection.objects.link(co); sc.camera = co
tgt = bpy.data.objects.new("tgt", None); sc.collection.objects.link(tgt)
cd.dof.use_dof = True
if SHOT == "screen":
    # the in-app view: straight on, whole camera, dark stage
    cd.lens = 85; co.location = (0, -0.62, 0.004); tgt.location = (0, 0, 0.002); cd.dof.aperture_fstop = 11
elif SHOT == "hero":
    cd.lens = 70; co.location = (-0.33, -0.46, 0.16); tgt.location = (0.004, 0, -0.004); cd.dof.aperture_fstop = 5.6
else:  # macro on shutter + dial
    cd.lens = 100; co.location = (0.09, -0.22, -0.02); tgt.location = (0.014, Y0, CZ); cd.dof.aperture_fstop = 3.2
cd.dof.focus_object = tgt
tc = co.constraints.new("TRACK_TO"); tc.target = tgt; tc.track_axis = "TRACK_NEGATIVE_Z"; tc.up_axis = "UP_Y"

bpy.context.view_layer.update()
sc.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print("WROTE", OUT)
