"""The other sides of the translucent egg for the iPhone app: turned round on the table, and worn on a cord over a knitted jumper.

    blender -b --factory-startup -P app_views.py -- --out DIR --board board.glb [--samples 64] [--scale 100] [--views back,neck,turn] [--step 6]

Uses the same egg, light and picture size as app_shell.py (it runs that file up to its shots). Layers per view: day, night, led, and the
pressed pieces. views.json says for every view where the screen and the buttons are, in units of 22 px from the middle of the picture
(on the table a unit is a millimetre). The turned pictures are ortho like the front; the neck is seen in perspective by the wearer.
"""
import os, sys, json, math
HERE = os.path.dirname(os.path.abspath(__file__))
src_ = open(os.path.join(HERE, "app_shell.py")).read().split('for k in ("day", "night", "led"): light(k); shot(k)')[0]
exec(compile(src_, os.path.join(HERE, "app_shell.py"), "exec"))
from bpy_extras.object_utils import world_to_camera_view
VIEWS, STEP = opt("--views", "back,neck,turn").split(","), int(opt("--step", "6"))
info = json.load(open(os.path.join(OUT, "views.json"))) if os.path.exists(os.path.join(OUT, "views.json")) else {}
knob.location.x = -1.0

# lamps go with the egg
bpy.context.view_layer.update()
for o in list(bpy.data.objects):
    if o.type == "LIGHT" and o.name[:3] == "LED": m = o.matrix_world.copy(); o.parent = root; o.matrix_parent_inverse = root.matrix_world.inverted(); o.matrix_world = m
rb, nb = egg_rim_point(37.0); rc, nc = egg_rim_point(-34.0)
PLACES = {"a": (0, -18, 4.6), "b": (rb[0] + nb[0] * 1.2, rb[1] + nb[1] * 1.2, -0.85), "c": (rc[0] + nc[0] * 1.2, rc[1] + nc[1] * 1.2, -0.85), "s": (sp[0], sp[1], -0.75)}
MOVES = {"a": (a, (0, 0, -0.55)), "b": (b, (-nb[0] * 0.9, -nb[1] * 0.9, 0)), "c": (c, (-nc[0] * 0.9, -nc[1] * 0.9, 0)), "s": (knob, (2.0, 0, 0))}
ACTIVE, FACE = 18.175, 4.32
W_, H_ = REGION


def seen(p):
    """Where a point of the egg (mm) is in the picture, in units from its middle, y up."""
    bpy.context.view_layer.update(); v = world_to_camera_view(sc, sc.camera, root.matrix_world @ Vector(p)); return [round((v.x - 0.5) * W_, 3), round((v.y - 0.5) * H_, 3)]


def note(name, screen=True, keys="abcs"):
    info[name] = {"screen": [seen((x * ACTIVE, 6 + y * ACTIVE, FACE)) for x, y in ((-1, 1), (1, 1), (1, -1), (-1, -1))] if screen else None, "keys": {k: seen(PLACES[k]) for k in keys}, "boxes": {}}
    json.dump(info, open(os.path.join(OUT, "views.json"), "w"))


def layers(name, pressed="", r=5):
    for k in ("day", "night", "led"): light(k); shot("%s-%s" % (name, k))
    for n in pressed:
        o, d = MOVES[n]; x, y = info[name]["keys"][n]; bx = [round(v * PX) / PX for v in (x - r, y - r, x + r, y + r)]; info[name]["boxes"][n] = bx
        was = o.location.copy(); o.location = was + Vector(d)
        for k in ("day", "night"): light(k); shot("%s-%s_%s" % (name, k, n), bx)
        o.location = was
    json.dump(info, open(os.path.join(OUT, "views.json"), "w"))


# ---- on the table, turned about its long axis; always just clear of the table
CORNERS = [root.matrix_world.inverted() @ (o.matrix_world @ Vector(q)) for o in (front, back, screen, a, b, c) for q in o.bound_box]
HULL = [Vector((x, y, z)) for (x, y) in EGG_OUT for z in (-3.0, 1.0)] if "EGG_OUT" in globals() else CORNERS
import numpy as np
VERTS = np.array([list(root.matrix_world.inverted() @ (o.matrix_world @ v.co)) for o in (front, back, screen, a) for v in o.data.vertices])


def turn(deg):
    t = math.radians(deg); root.rotation_euler = (0, t, 0); z = -VERTS[:, 0] * math.sin(t) + VERTS[:, 2] * math.cos(t)
    root.location = (0, 0, -0.0112 + (0.2 - z.min()) * MM); bpy.context.view_layer.update()


if "turn" in VIEWS:
    full = sc.render.resolution_percentage; sc.render.resolution_percentage = full // 2
    for d in range(0, 360, STEP):
        turn(d); n = "turn%03d" % d; note(n, math.cos(math.radians(d)) > 0.12, ""); layers(n)
    sc.render.resolution_percentage = full
if "back" in VIEWS: turn(180); note("back", False, "bcs"); layers("back", "bcs")

# ---- worn: the egg on a jumper, seen by the wearer looking down
if "neck" in VIEWS:
    table.name = "gone"; bpy.data.objects.remove(t)
    for o in list(bpy.data.objects):
        if o.name in ("window", "fill", "strip"): bpy.data.objects.remove(o)
    TILT = 24.0
    # the egg's own frame is the scene: its front looks up at +z, the eyelet to +y; everything else is put around it
    root.rotation_euler = (0, 0, 0); root.location = (0, 0, 0)

    def cloth(x, y):
        """Height (m) of the jumper under the egg at x, y (m): a chest that curves away to both sides, the neck behind the eyelet, soft folds."""
        z = -0.0116 - x * x / (2 * 0.17)
        z -= np.where(y < -0.05, (y + 0.05) ** 2 * 0.9, 0) + np.where(y > 0.10, (y - 0.10) ** 2 * -0.8, 0)
        z += 0.0022 * np.sin(x * 38 + y * 21 + 0.6) * np.clip((np.hypot(x, y * 0.8) - 0.03) / 0.05, 0, 1) + 0.0016 * np.sin(x * 71 - y * 33) * np.clip((np.hypot(x, y) - 0.04) / 0.05, 0, 1)
        z -= 0.0018 * np.exp(-((x / 0.020) ** 2 + (y / 0.026) ** 2) ** 2)        # the egg presses into the wool
        return z

    SW, SH, YR = 0.0050, 0.0030, 0.00090        # one stitch: width, height, radius of the yarn

    def knit(x,y):
        """Height of the yarn in stocking stitch: every stitch is a V of two twisted, slightly bowed legs; its head dives under the next one."""
        u=x/SW; u=(u-np.floor(u)-0.5)*SW; vf=(y/SH-np.floor(y/SH))*SH; h=np.full(x.shape,-1.2)
        p0=np.array([0.0002,-0.35*SH]); p1=np.array([0.0023,1.15*SH]); L=np.hypot(*(p1-p0)); d=(p1-p0)/L; n=np.array([-d[1],d[0]])
        for side in (-1,1):
            for k in (-1,0,1):
                X=u*side-p0[0]; Y=vf-k*SH-p0[1]; a=(X*d[0]+Y*d[1])/L; c=(X*n[0]+Y*n[1])/YR
                c=c+0.30*np.sin(np.clip(a,0,1)*math.pi)-0.12                         # slightly bowed
                r=np.clip(1-np.abs(2*a-1)**5,0,1)**0.5; body=r*r-c*c
                q=np.sqrt(np.maximum(body,0))+0.42*(0.5-a)                            # the foot lies on top, the head dives under the next stitch
                q=q+0.09*np.sin((a*3.2+c*0.42)*2*math.pi)*r
                h=np.maximum(h,np.where(body>0,q,-1.2))
        return np.maximum(h,-0.6)*YR*0.9

    def sheet(name, x0, x1, y0, y1, d, mat):
        nx, ny = int((x1 - x0) / d) + 1, int((y1 - y0) / d) + 1; X, Y = np.meshgrid(np.linspace(x0, x1, nx), np.linspace(y0, y1, ny)); Z = cloth(X, Y) + knit(X, Y) - YR * 0.75
        me = bpy.data.meshes.new(name); n = nx * ny; me.vertices.add(n); me.vertices.foreach_set("co", np.stack([X, Y, Z], -1).astype(np.float32).ravel())
        i = np.arange(n).reshape(ny, nx); f = np.stack([i[:-1, :-1], i[:-1, 1:], i[1:, 1:], i[1:, :-1]], -1).reshape(-1, 4); me.loops.add(f.size); me.loops.foreach_set("vertex_index", f.astype(np.int32).ravel())
        me.polygons.add(len(f)); me.polygons.foreach_set("loop_start", np.arange(0, f.size, 4, dtype=np.int32)); me.polygons.foreach_set("loop_total", np.full(len(f), 4, np.int32)); me.update(); me.validate(); me.shade_smooth()
        o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o); me.materials.append(mat); return o

    wool = principled("wool", srgb(opt("--wool", "#8d8273")), rough=0.95); wn = wool.node_tree; wb = wn.nodes["Principled BSDF"]
    wb.inputs["Sheen Weight"].default_value = 0.6; wb.inputs["Sheen Roughness"].default_value = 0.5
    mel = wn.nodes.new("ShaderNodeTexNoise"); mel.inputs["Scale"].default_value = 420; mel.inputs["Detail"].default_value = 6; co_ = wn.nodes.new("ShaderNodeTexCoord"); st = wn.nodes.new("ShaderNodeMapping"); st.inputs["Scale"].default_value = (1.8, 0.8, 1); wn.links.new(co_.outputs["Object"], st.inputs[0]); wn.links.new(st.outputs[0], mel.inputs["Vector"])
    ramp = wn.nodes.new("ShaderNodeValToRGB"); base = srgb(opt("--wool", "#8d8273")); ramp.color_ramp.elements[0].position = 0.3; ramp.color_ramp.elements[1].position = 0.7
    ramp.color_ramp.elements[0].color = (*[v * 0.72 for v in base], 1); ramp.color_ramp.elements[1].color = (*[min(1, v * 1.18) for v in base], 1); wn.links.new(mel.outputs["Fac"], ramp.inputs[0]); wn.links.new(ramp.outputs[0], wb.inputs["Base Color"])
    fuzz = wn.nodes.new("ShaderNodeTexNoise"); fuzz.inputs["Scale"].default_value = 5200; fb = wn.nodes.new("ShaderNodeBump"); fb.inputs["Strength"].default_value = 0.35; fb.inputs["Distance"].default_value = 0.0002; wn.links.new(fuzz.outputs["Fac"], fb.inputs["Height"]); wn.links.new(fb.outputs[0], wb.inputs["Normal"])
    sheet("jumper", -0.15, 0.15, -0.36, 0.17, 0.00028, wool)

    # the cord: through the eyelet, then up both sides of the neck, lying on the wool
    cd = bpy.data.curves.new("cord", "CURVE"); cd.dimensions = "3D"; cd.bevel_depth = 0.00115; cd.bevel_resolution = 6; cd.resolution_u = 24
    path = [(-0.062, 0.165), (-0.047, 0.125), (-0.030, 0.085), (-0.0125, 0.0505)]; spn = cd.splines.new("BEZIER"); pts = []
    for x, y in path: pts.append((x, y, float(cloth(np.array(x), np.array(y))) + 0.0019))
    pts += [(-0.0032, 0.0352, -0.0050), (0.0, 0.0330, -0.0034), (0.0032, 0.0352, -0.0050)]
    for x, y in reversed(path): pts.append((-x, y, float(cloth(np.array(-x), np.array(y))) + 0.0019))
    spn.bezier_points.add(len(pts) - 1)
    for bp_, p in zip(spn.bezier_points, pts): bp_.co = p; bp_.handle_left_type = bp_.handle_right_type = "AUTO"
    cordm = principled("cord", srgb("#23262c"), rough=0.75); wv = cordm.node_tree.nodes.new("ShaderNodeTexNoise"); wv.inputs["Scale"].default_value = 2600; cb_ = cordm.node_tree.nodes.new("ShaderNodeBump"); cb_.inputs["Strength"].default_value = 0.5; cb_.inputs["Distance"].default_value = 0.0002; cordm.node_tree.links.new(wv.outputs["Fac"], cb_.inputs["Height"]); cordm.node_tree.links.new(cb_.outputs[0], cordm.node_tree.nodes["Principled BSDF"].inputs["Normal"])
    cob = bpy.data.objects.new("cord", cd); bpy.context.collection.objects.link(cob); cd.materials.append(cordm)

    # light of a room: a window ahead of the wearer, a soft ceiling
    LIT[:] = [soft("w1", (-0.45, -0.55, 0.45), (0.5, 0.6), 7.5, (1.0, 0.97, 0.93)), soft("w2", (0.55, 0.1, 0.5), (0.6, 0.6), 2.6, (0.9, 0.95, 1.0)), soft("w3", (0.0, 0.2, 0.7), (0.5, 0.3), 1.2)]; E[:] = [l.energy for l in LIT]
    # the wearer's eye: 24 cm above the eyelet side, so the egg stands on its head for them
    eye, aim = Vector((0.0, 0.200, 0.235)), Vector((0.0, 0.004, 0.0))
    cam.type = "PERSP"; cam.sensor_fit = "VERTICAL"; cam.clip_start = 0.01; dist = (eye - aim).length; ZOOM = float(opt("--zoom", "0.92")); cam.angle = 2 * math.atan(H_ * MM / ZOOM / 2 / dist); cam.dof.use_dof = False
    co.location = eye; co.rotation_mode = "QUATERNION"; look_ = (aim - eye).normalized(); right = look_.cross(Vector((0, -1, 0))).normalized(); upv = right.cross(look_)
    from mathutils import Matrix
    co.rotation_quaternion = Matrix((right, upv, -look_)).transposed().to_quaternion()
    note("neck"); layers("neck", "abcs", 6)
