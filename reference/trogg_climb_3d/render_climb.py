# blender -b -P render_climb.py -- <dir with pose .npz> <out dir> <px per unit> <samples> [name prefix]
import bpy, bmesh, sys, math, glob, os, random
import numpy as np
from mathutils import Vector, Matrix
D, OUT, PPU, SPP = sys.argv[sys.argv.index("--") + 1:][:4]; PPU, SPP = float(PPU), int(SPP)
ONLY = (sys.argv[sys.argv.index("--") + 5:] or [""])[0]
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
def lin(c): c /= 255; return c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4
def mat(name, rgb, rough, sss=0, coat=0, sheen=0, streak=False):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"); I = b.inputs; col = (*[lin(c) for c in rgb], 1)
    I["Base Color"].default_value = col; I["Roughness"].default_value = rough; I["Coat Weight"].default_value = coat; I["Coat Roughness"].default_value = .3
    I["Subsurface Weight"].default_value = sss; I["Subsurface Radius"].default_value = (1.2, .3, .4); I["Sheen Weight"].default_value = sheen
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion"); ao.inputs["Distance"].default_value = 5; ao.samples = 8
    cr = nt.nodes.new("ShaderNodeValToRGB"); cr.color_ramp.elements[0].position = .1; cr.color_ramp.elements[1].position = .75
    cr.color_ramp.elements[0].color = (col[0] * .42, col[1] * .3, col[2] * .4, 1); cr.color_ramp.elements[1].color = col
    nt.links.new(ao.outputs["AO"], cr.inputs[0]); nt.links.new(cr.outputs[0], I["Base Color"])
    return m
SKIN = mat("skin", (214, 58, 132), .42, sss=.12, coat=.15); TUN = mat("tunic", (244, 188, 6), .62, sheen=.25)
HAIRS = [mat("hair%d" % i, c, .5, coat=.08) for i, c in enumerate([(124, 72, 22), (142, 86, 28), (104, 58, 16), (160, 102, 38)])]
def obj(v, f, m):
    me = bpy.data.meshes.new("m"); me.from_pydata([tuple(x) for x in v.tolist()], [], f.tolist()); me.update()
    for p in me.polygons: p.use_smooth = True
    o = bpy.data.objects.new("m", me); sc.collection.objects.link(o); me.materials.append(m)
    s = o.modifiers.new("s", "SMOOTH"); s.factor = .5; s.iterations = 3; return o
def hair(head, roll, H):
    """Chunky swept-back locks from the crown to shoulder length, their tips flicking out; they swing a little late."""
    rnd = random.Random(7); lag = math.sin(2 * math.pi * H / 56 - .5); out = []
    M = Matrix.Translation(Vector(head)) @ Matrix.Rotation(roll * .4, 4, "Y")
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=40, v_segments=24, radius=1)
    bm.transform(M @ Matrix.Translation((0, 0, 2.2)) @ Matrix.Diagonal((7.7, 7.8, 10.0, 1)))
    me = bpy.data.meshes.new("cap"); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new("cap", me); sc.collection.objects.link(o); me.materials.append(HAIRS[2]); out.append(o)
    for layer, n, R in ((0, 15, 1.0), (1, 11, 1.07)):
        for k in range(n):
            a = math.radians(-112 + 224 * (k + (.5 if layer else 0) + rnd.uniform(-.2, .2)) / (n - 1)); sa, ca = math.sin(a), -math.cos(a)
            zb = -12.2 + rnd.uniform(-1.4, 1.0) + (1.6 if layer else 0); fl = rnd.uniform(.8, 1.5)
            pts = []
            for t in np.linspace(0, 1, 14):
                if t < .4:                      # over the crown
                    e = t / .4 * math.pi / 2; r = math.sin(e); z = 2.4 + 10.4 * math.cos(e) * R
                else:
                    q = (t - .4) / .6; r = 1 + .16 * q + .5 * fl * max(0, q - .7) ** 1.4 * 2.6; z = 2.4 + (zb - 2.4) * q
                sw = lag * 1.3 * max(0, t - .45) ** 1.5 * 2.2
                pts.append(Vector((sa * 8.0 * r * R + sw + (sa * .8 * (1 - r) if t < .4 else 0), ca * 8.4 * r * R, z)))
            cu = bpy.data.curves.new("lock", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 1; cu.bevel_resolution = 5; cu.use_fill_caps = True
            sp = cu.splines.new("NURBS"); sp.points.add(len(pts) - 1); sp.use_endpoint_u = True; sp.order_u = 4
            wd = rnd.uniform(1.7, 2.3) * (1 if layer == 0 else .8)
            for i, p in enumerate(pts):
                t = i / (len(pts) - 1); sp.points[i].co = (*p, 1); sp.points[i].radius = wd * (.55 + .45 * min(1, t * 4)) * (1 if t < .78 else max(.12, 1 - ((t - .78) / .22) ** 1.6))
            o = bpy.data.objects.new("lock", cu); o.matrix_world = M; sc.collection.objects.link(o); cu.materials.append(HAIRS[rnd.choice([0, 0, 1, 1, 2, 3])]); out.append(o)
    return out
# camera: 56 x 88 units, his feet level 6 units from the bottom
W, HH = 56, 88
cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = HH; co = bpy.data.objects.new("c", cam); sc.collection.objects.link(co); sc.camera = co
co.location = (0, -120, HH / 2 - 6); co.rotation_euler = (math.pi / 2, 0, 0); cam.clip_end = 400
def area(loc, size, e, col):
    l = bpy.data.lights.new("a", "AREA"); l.size = size; l.energy = e; l.color = col; o = bpy.data.objects.new("a", l); o.location = loc
    o.rotation_euler = (Vector((0, -8, 38)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler(); sc.collection.objects.link(o)
area((-38, -70, 110), 40, 66000, (1, .96, .9)); area((55, -60, 50), 50, 17000, (.95, .95, 1)); area((0, 45, 95), 40, 9000, (1, .97, .92))
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND"); bg.inputs[0].default_value = (.85, .88, 1, 1); bg.inputs[1].default_value = .55
sc.render.engine = "CYCLES"; sc.cycles.samples = SPP; sc.cycles.use_denoising = True; sc.render.film_transparent = True
sc.view_settings.view_transform = "Standard"; sc.render.resolution_x = round(W * PPU); sc.render.resolution_y = round(HH * PPU)
sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
try:
    p = bpy.context.preferences.addons["cycles"].preferences; p.compute_device_type = "METAL"; p.get_devices()
    for d in p.devices: d.use = True
    sc.cycles.device = "GPU"
except Exception as e: print("CPU", e)
for f in sorted(glob.glob(D + "/" + ONLY + "*.npz")):
    z = np.load(f); objs = [obj(z["sv"], z["sf"], SKIN), obj(z["tv"], z["tf"], TUN)] + hair(z["head"], float(z["roll"]), float(z["H"]))
    sc.render.filepath = OUT + "/" + os.path.basename(f)[:-4] + ".png"; bpy.ops.render.render(write_still=True)
    for o in objs: bpy.data.objects.remove(o, do_unlink=True)
print("DONE")
