# Lahza app icon options, rendered from the same Blender camera / materials / studio as the 3D self-assembly intro.
# Usage: blender -b -P tools/icon3d.py -- <option 1|2|3> <theme> <outdir> <size> <samples> <views comma list>
# option 1: hero 3/4 view of the finished camera (transparent RGBA, background composited later)
# option 2: macro of the lens: glass elements, iris + shutter leaves half closed (opaque, in-scene glowing backdrop)
# option 3: the camera with a developed print sliding out of the slot (transparent RGBA)
import bpy, sys, os, math
from mathutils import Vector, Euler, Quaternion

A = sys.argv[sys.argv.index("--") + 1:]
OPT, THEME_, OUTD, SIZE, SPP = int(A[0]), A[1], A[2], int(A[3]), int(A[4])
VIEWS = A[5].split(",")
os.makedirs(OUTD, exist_ok=True)
HERE_ = os.path.dirname(os.path.abspath(__file__))

src = open(os.path.join(HERE_, "intro4k.py")).read()
src = src[:src.index("# ---------------------------------------------------------------- bake keyframes")]
sys.argv = [sys.argv[0], "--", THEME_, "/tmp/icon_unused", str(SIZE), str(SIZE), str(SPP), "1", "1", "1", "0.01"]
NS = {"__name__": "intro4k", "__file__": os.path.join(HERE_, "intro4k.py")}
exec(compile(src, "intro4k.py", "exec"), NS)
_env = [n for n in NS["wn"].nodes if n.type == "TEX_ENVIRONMENT"][0]
if _env.image is None and os.environ.get("ICON_HDR"): _env.image = bpy.data.images.load(os.environ["ICON_HDR"])
bpy_sc = NS["sc"]; GROUPS = NS["GROUPS"]; cam = NS["cam"]; cd = NS["cd"]
r = bpy_sc.render
r.use_motion_blur = False
r.resolution_x = r.resolution_y = SIZE
bpy_sc.cycles.samples = SPP
bpy_sc.cycles.adaptive_threshold = 0.01
if os.environ.get("ICON_NODENOISE"): bpy_sc.cycles.use_denoising = False
bpy_sc.cycles.max_bounces = 8; bpy_sc.cycles.transmission_bounces = 10; bpy_sc.cycles.glossy_bounces = 4

# no text anywhere (model label, wordmark, focus scale, film pack label)
for o in bpy.data.objects:
    if o.type == "FONT": o.hide_render = True

for o in bpy.data.objects:
    if o.name.split(".")[0] == "pane" and os.environ.get("ICON_PANE") != "1": o.hide_render = True

def pose_all(t):
    for g in GROUPS:
        loc, rot, scl = g.pose(t)
        g.e.location = loc; g.e.rotation_euler = Euler(rot, "XYZ"); g.e.scale = (scl, scl, scl)
    scr, b, flp, thr, d = NS["values"](t)
    NS["SCREEN_STRENGTH"].default_value = scr; NS["BURST"].default_value = b; NS["fl_light"].energy = flp
    for th_ in NS["THR"]: th_.default_value = thr
    NS["DEVELOP"].default_value = d

def grp(name): return [g for g in GROUPS if g.e.name == name or g.e.name.startswith(name)]

def place(target, size, lens, az, el, roll=0.0, fstop=8.0, shift=(0, 0)):
    """camera looking at target from azimuth az (deg, 0 = straight in front, + = from the right) and elevation el (deg),
    at the distance where `size` world units fill the frame width"""
    target = Vector(target)
    dist = size * lens / 36.0
    a, e = math.radians(az), math.radians(el)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    cam.location = target + d * dist
    q = (target - cam.location).to_track_quat("-Z", "Y")
    cam.rotation_quaternion = q @ Quaternion((0, 0, 1), math.radians(roll))
    cd.lens = lens; cd.sensor_width = 36; cd.sensor_fit = "HORIZONTAL"
    cd.dof.use_dof = True; cd.dof.aperture_fstop = fstop; cd.dof.focus_distance = dist
    cd.shift_x, cd.shift_y = shift

def hide_studio(transparent=True):
    for o in bpy.data.objects:
        if o.users_collection and o.users_collection[0].name == "studio": o.hide_render = True
    r.film_transparent = transparent
    r.image_settings.color_mode = "RGBA" if transparent else "RGB"

def light(name, loc, size, power, color=(1, 1, 1), tgt=(0.5, 0, -0.95)):
    NS["area"](name, loc, size, power, color, tgt)

BODYC = (0.5, 0.05, -0.92)
# views: name -> callable that sets pose + camera
def opt1(v):
    hide_studio(True)
    pose_all(16.2)                                     # assembled, screen on, before the test shot
    for o in NS["objs"]("strap"): o.hide_render = True  # the thin strap reads as a stray line at icon sizes
    NS["SCREEN_STRENGTH"].default_value = 1.6
    P = {"a": dict(size=2.68, lens=85, az=26, el=10, roll=10),
         "b": dict(size=2.4, lens=85, az=22, el=8, roll=0),
         "c": dict(size=2.55, lens=85, az=-26, el=10, roll=-10),
         "d": dict(size=2.45, lens=85, az=34, el=14, roll=14),
         "e": dict(size=2.5, lens=85, az=-22, el=8, roll=0)}[v]
    place(BODYC, fstop=11, **P)

def opt3(v):
    hide_studio(True)
    u = {"a": 1.0, "b": 0.85, "c": 1.0, "d": 0.92, "e": 1.0, "f": 1.0, "g": 1.0, "h": 0.8}[v]
    gp = NS["gp"]; P_Y0, P_Y1, P_FRONT = NS["P_Y0"], NS["P_Y1"], NS["P_FRONT"]
    pose_all(17.5)
    gp.e.location = NS["app"](0.5, P_Y0 + (P_Y1 - P_Y0) * u, P_FRONT); gp.e.scale = (1, 1, 1)
    gp.e.rotation_euler = (math.radians({"a": 6, "b": 4, "c": 10, "d": 6, "e": 0}.get(v, 6)), 0, 0)   # print curls toward us a touch
    NS["DEVELOP"].default_value = 1.0
    NS["SCREEN_STRENGTH"].default_value = 1.6
    P = {"a": dict(size=1.75, lens=70, az=-22, el=-6, roll=-12, tgt=(0.5, 0.0, -1.9)),
         "b": dict(size=1.7, lens=70, az=20, el=-4, roll=10, tgt=(0.5, 0.0, -1.85)),
         "c": dict(size=1.9, lens=50, az=-28, el=-14, roll=-18, tgt=(0.5, 0.0, -1.85)),
         "d": dict(size=2.2, lens=70, az=-18, el=2, roll=-14, tgt=(0.5, 0.0, -1.62)),
         "e": dict(size=1.8, lens=70, az=0, el=-4, roll=0, tgt=(0.5, 0.0, -1.95)),
         "f": dict(size=2.78, lens=85, az=-20, el=6, roll=-36, tgt=(0.5, 0.0, -1.24)),
         "g": dict(size=2.45, lens=85, az=22, el=6, roll=36, tgt=(0.5, 0.0, -1.2)),
         "h": dict(size=2.35, lens=85, az=-20, el=6, roll=-34, tgt=(0.5, 0.0, -1.1))}[v]
    t_ = P.pop("tgt")
    place(t_, fstop=11, **P)

IRIS = []
def build_iris(ra):
    """a real seven-blade iris: thin curved-cornered blades whose inner edges make a heptagon of inradius ra,
    overlapping in a pinwheel, on a dark backing ring (original model, replaces the film's simple blades)"""
    for o in IRIS: bpy.data.objects.remove(o, do_unlink=True)
    IRIS.clear()
    LC = NS["LC"]; cx, cz = LC[0], -LC[1]
    w_, h_ = 0.17, 0.075
    bm_ = bpy.data.materials.get("iconblade") or NS["mat"]("iconblade", 0x5C6068, rough=0.3, metal=0.75)
    for i in range(7):
        ph = 2 * math.pi * i / 7 + 0.2
        n = (math.cos(ph), math.sin(ph)); t = (-math.sin(ph), math.cos(ph))
        off = 0.022
        px = cx + n[0] * (ra + h_ / 2) + t[0] * off; pz = cz + n[1] * (ra + h_ / 2) + t[1] * off
        o = NS["slab"]("irisblade", "internals", bm_, px, -pz, w_, h_, 0.004, 0.0012, front=0.098 + i * 0.0017, edge=0.0004)
        _e = o.rotation_euler.copy()
        o.rotation_mode = "QUATERNION"           # long axis on the tangent, tilted a touch so each blade catches the light
        o.rotation_quaternion = Quaternion(Vector((t[0], 0, t[1])), 0.16) @ Euler((_e[0], -(ph + math.pi / 2), _e[2])).to_quaternion()
        IRIS.append(o)
    IRIS.append(NS["ring"]("irisback", NS["MI"]["blade"], LC[0], LC[1], 0.145, ra + 0.03, 0.004, 0.114))

def opt2(v):
    pose_all(8.0)                                      # lens fully assembled
    for g in GROUPS:
        if not (g.e.name.startswith(("g_barrel", "g_focus", "g_glass"))): g.e.scale = (0, 0, 0)
    for o in bpy.data.objects:
        if o.name.split(".")[0] in ("flex",): o.hide_render = True
    hide_studio(False)
    for g in GROUPS:                                   # one front element only, so the iris reads through it
        if g.e.name in ("g_glass1", "g_glass2"): g.e.scale = (0, 0, 0)
    for o in bpy.data.objects:
        if o.name.split(".")[0] == "barrelcollar": o.data.materials[0] = NS["MI"]["alu"]
        if o.type == "LIGHT" and o.name in ("fill", "top", "kick", "glow"): o.data.energy = 0
    NS["wn"].nodes["Background"].inputs["Strength"].default_value = 0.08
    for o in bpy.data.objects:                          # lights reach the iris through the front glass (no caustics)
        if o.name.split(".")[0] == "element": o.visible_shadow = False
    build_iris({"a": 0.052, "b": 0.042, "c": 0.06, "d": 0.048, "e": 0.046, "f": 0.05}[v])
    if "bgglow" in bpy.data.materials:
        m = bpy.data.materials["bgglow"]; setbg(m, v)
    else: setup2(v)
    P = {"a": dict(size=0.47, lens=100, az=-14, el=10, roll=0),
         "b": dict(size=0.45, lens=100, az=-8, el=6, roll=0),
         "c": dict(size=0.5, lens=100, az=-22, el=12, roll=0),
         "d": dict(size=0.44, lens=100, az=0, el=0, roll=0),
         "e": dict(size=0.47, lens=100, az=-14, el=10, roll=0),
         "f": dict(size=0.46, lens=100, az=-12, el=9, roll=0)}[v]
    place((NS["LC"][0], 0.03, -NS["LC"][1]), fstop=4.0, **P)
    tg = Vector((NS["LC"][0], 0.03, -NS["LC"][1])); d = (tg - cam.location).normalized()
    if "bladefront" not in bpy.data.objects:         # soft light from just above the lens axis so the blade metal reads
        light("bladefront", tuple(cam.location + Vector((0.05, 0.0, 0.22))), 0.35, 30.0, (1.0, 0.93, 0.85), tuple(tg + Vector((0, 0.08, 0))))
    bd = bpy.data.objects["bgglowplane"]; bd.location = tg + d * 0.9
    bd.rotation_mode = "QUATERNION"; bd.rotation_quaternion = (-d).to_track_quat("Z", "Y")

def setbg(m, v):
    BGC = {"a": ((0.006, 0.008, 0.02, 1), (0.55, 0.16, 0.04, 1)), "b": ((0.004, 0.012, 0.016, 1), (0.05, 0.32, 0.36, 1)),
           "c": ((0.006, 0.008, 0.02, 1), (0.55, 0.16, 0.04, 1)), "d": ((0.01, 0.004, 0.016, 1), (0.42, 0.08, 0.22, 1)),
           "e": ((0.005, 0.01, 0.03, 1), (0.9, 0.42, 0.08, 1)), "f": ((0.012, 0.009, 0.008, 1), (0.85, 0.36, 0.07, 1))}[v]
    el_ = [n for n in m.node_tree.nodes if n.type == "VALTORGB"][0].color_ramp.elements
    el_[0].color = BGC[0]; el_[1].color = BGC[1]

def setup2(v):
    # glowing backdrop behind the lens: warm centre -> deep night edges (seen through the glass and around it)
    LC = NS["LC"]
    bpy.ops.mesh.primitive_plane_add(size=4, location=(LC[0], 0.9, -LC[1]), rotation=(math.pi / 2, 0, 0))
    bd = bpy.context.object; bd.name = "bgglowplane"
    m = bpy.data.materials.new("bgglow"); m.use_nodes = True; nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial"); em = nt.nodes.new("ShaderNodeEmission")
    tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); gr = nt.nodes.new("ShaderNodeTexGradient")
    gr.gradient_type = "SPHERICAL"; mp.inputs["Scale"].default_value = (2.0, 2.0, 2.0)
    cr = nt.nodes.new("ShaderNodeValToRGB"); el_ = cr.color_ramp.elements
    el_[0].position = 0.0; el_[1].position = 1.0
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"]); nt.links.new(mp.outputs["Vector"], gr.inputs["Vector"])
    nt.links.new(gr.outputs["Fac"], cr.inputs["Fac"]); nt.links.new(cr.outputs["Color"], em.inputs["Color"])
    em.inputs["Strength"].default_value = 1.0; nt.links.new(em.outputs[0], out.inputs["Surface"])
    bd.data.materials.append(m); setbg(m, v)
    for o in bpy.data.objects:   # the studio fill lights were set for the whole camera; dim them, add coating glints
        if o.type == "LIGHT" and o.name in ("glow",): o.data.energy = 0
    tgt = (LC[0], 0.04, -LC[1])
    light("coatA", (LC[0] - 0.7, -0.9, -LC[1] + 0.55), 0.25, 30, (0.55, 0.35, 1.0), tgt)
    light("coatB", (LC[0] + 0.75, -0.8, -LC[1] - 0.4), 0.25, 26, (0.3, 1.0, 0.55), tgt)
    acc = NS["ring"]("accent", NS["mat"]("accentm", 0xD8582A, rough=0.3, coat=0.5), LC[0], LC[1], 0.186, 0.176, 0.004, 0.031)
    light("ringkey", (LC[0] - 0.4, -0.6, -LC[1] + 0.9), 0.5, 60, (1.0, 0.92, 0.82), tgt)

PASSES = os.environ.get("ICON_PASSES") == "1"     # write albedo + normal EXRs for an external OIDN pass
if PASSES:
    bpy.context.view_layer.cycles.denoising_store_passes = True
    r.image_settings.color_depth = "16"
    bpy_sc.use_nodes = True; tree = bpy_sc.node_tree
    for n in list(tree.nodes): tree.nodes.remove(n)
    rl = tree.nodes.new("CompositorNodeRLayers"); comp = tree.nodes.new("CompositorNodeComposite")
    tree.links.new(rl.outputs["Image"], comp.inputs["Image"])
    if "Alpha" in rl.outputs and "Alpha" in comp.inputs: tree.links.new(rl.outputs["Alpha"], comp.inputs["Alpha"])
    fo = tree.nodes.new("CompositorNodeOutputFile"); fo.format.file_format = "OPEN_EXR"; fo.format.color_depth = "32"
    fo.format.color_mode = "RGB"
    fo.file_slots.clear(); fo.file_slots.new("albedo_"); fo.file_slots.new("normal_")
    tree.links.new(rl.outputs["Denoising Albedo"], fo.inputs[0]); tree.links.new(rl.outputs["Denoising Normal"], fo.inputs[1])

FN = {1: opt1, 2: opt2, 3: opt3}[OPT]
for v in VIEWS:
    FN(v)
    bpy_sc.frame_set(1)
    r.filepath = os.path.join(OUTD, "opt%d_%s_%s.png" % (OPT, THEME_, v))
    if PASSES: fo.base_path = os.path.join(OUTD, "opt%d_%s_%s_aux" % (OPT, THEME_, v))
    bpy.ops.render.render(write_still=True)
    print("ICON", OPT, THEME_, v, r.filepath, flush=True)
