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
bpy_sc = NS["sc"]; GROUPS = NS["GROUPS"]; cam = NS["cam"]; cd = NS["cd"]
r = bpy_sc.render
r.use_motion_blur = False
r.resolution_x = r.resolution_y = SIZE
bpy_sc.cycles.samples = SPP
bpy_sc.cycles.adaptive_threshold = 0.01
bpy_sc.cycles.max_bounces = 8; bpy_sc.cycles.transmission_bounces = 10; bpy_sc.cycles.glossy_bounces = 4

# no text anywhere (model label, wordmark, focus scale, film pack label)
for o in bpy.data.objects:
    if o.type == "FONT": o.hide_render = True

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

BODYC = (0.5, 0.05, -0.85)
# views: name -> callable that sets pose + camera
def opt1(v):
    hide_studio(True)
    pose_all(16.2)                                     # assembled, screen on, before the test shot
    NS["SCREEN_STRENGTH"].default_value = 1.6
    P = {"a": dict(size=2.75, lens=85, az=-32, el=12, roll=-8),
         "b": dict(size=2.7, lens=85, az=28, el=10, roll=9),
         "c": dict(size=2.6, lens=60, az=-38, el=22, roll=-14),
         "d": dict(size=2.55, lens=85, az=-24, el=8, roll=0)}[v]
    place(BODYC, fstop=11, **P)

def opt3(v):
    hide_studio(True)
    u = {"a": 0.55, "b": 0.72, "c": 0.6, "d": 0.5}[v]
    gp = NS["gp"]; P_Y0, P_Y1, P_FRONT = NS["P_Y0"], NS["P_Y1"], NS["P_FRONT"]
    pose_all(17.5)
    gp.e.location = NS["app"](0.5, P_Y0 + (P_Y1 - P_Y0) * u, P_FRONT); gp.e.scale = (1, 1, 1); gp.e.rotation_euler = (0, 0, 0)
    NS["DEVELOP"].default_value = 1.0
    NS["SCREEN_STRENGTH"].default_value = 1.6
    cy = -0.85 - 0.45 * u
    P = {"a": dict(size=3.0, lens=70, az=-28, el=10, roll=-14),
         "b": dict(size=3.2, lens=70, az=24, el=6, roll=12),
         "c": dict(size=2.9, lens=50, az=-34, el=-8, roll=-22),
         "d": dict(size=3.05, lens=85, az=-18, el=4, roll=-28)}[v]
    place((0.5, 0.05, cy), fstop=11, **P)

LENS_KEEP = ("g_barrel", "g_focus", "g_glass", "g_blade", "g_shut", "g_leaf")
def opt2(v):
    pose_all(8.0)                                      # lens fully assembled
    for g in GROUPS:
        if not (g.e.name == "g_shut" or g.e.name.startswith(LENS_KEEP[:4]) or g.e.name.startswith("g_leaf")): g.e.scale = (0, 0, 0)
    for o in bpy.data.objects:
        if o.name.split(".")[0] in ("flex",): o.hide_render = True
    hide_studio(False)
    close = {"a": 0.42, "b": 0.3, "c": 0.5, "d": 0.38}[v]
    for g in grp("g_leaf"): g.e.rotation_euler[1] += close * 0.9
    for g in grp("g_blade"): g.e.rotation_euler[1] += close
    if "bgglow" in bpy.data.materials:
        m = bpy.data.materials["bgglow"]; setbg(m, v)
    else: setup2(v)
    P = {"a": dict(size=0.56, lens=100, az=-16, el=10, roll=0),
         "b": dict(size=0.52, lens=100, az=-10, el=6, roll=0),
         "c": dict(size=0.62, lens=100, az=-24, el=14, roll=0),
         "d": dict(size=0.5, lens=100, az=0, el=0, roll=0)}[v]
    place((NS["LC"][0], 0.03, -NS["LC"][1]), fstop=5.6, **P)

def setbg(m, v):
    BGC = {"a": ((0.006, 0.008, 0.02, 1), (0.55, 0.16, 0.04, 1)), "b": ((0.004, 0.012, 0.016, 1), (0.05, 0.32, 0.36, 1)),
           "c": ((0.006, 0.008, 0.02, 1), (0.55, 0.16, 0.04, 1)), "d": ((0.01, 0.004, 0.016, 1), (0.42, 0.08, 0.22, 1))}[v]
    el_ = [n for n in m.node_tree.nodes if n.type == "VALTORGB"][0].color_ramp.elements
    el_[0].color = BGC[0]; el_[1].color = BGC[1]

def setup2(v):
    # glowing backdrop behind the lens: warm centre -> deep night edges (seen through the glass and around it)
    LC = NS["LC"]
    bpy.ops.mesh.primitive_plane_add(size=1, location=(LC[0], 0.9, -LC[1]), rotation=(math.pi / 2, 0, 0))
    bd = bpy.context.object; bd.scale = (6, 6, 1)
    m = bpy.data.materials.new("bgglow"); m.use_nodes = True; nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial"); em = nt.nodes.new("ShaderNodeEmission")
    tc = nt.nodes.new("ShaderNodeTexCoord"); mp = nt.nodes.new("ShaderNodeMapping"); gr = nt.nodes.new("ShaderNodeTexGradient")
    gr.gradient_type = "SPHERICAL"; mp.inputs["Scale"].default_value = (8.0, 8.0, 8.0)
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
    light("ringkey", (LC[0] - 0.4, -0.6, -LC[1] + 0.9), 0.5, 60, (1.0, 0.92, 0.82), tgt)

FN = {1: opt1, 2: opt2, 3: opt3}[OPT]
for v in VIEWS:
    FN(v)
    bpy_sc.frame_set(1)
    r.filepath = os.path.join(OUTD, "opt%d_%s_%s.png" % (OPT, THEME_, v))
    bpy.ops.render.render(write_still=True)
    print("ICON", OPT, THEME_, v, r.filepath, flush=True)
