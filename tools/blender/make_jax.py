"""Build the starter Jet-Jax .blend: low-poly model, rig, and empty blockout actions.

    blender --background --factory-startup --python tools/blender/make_jax.py -- \
        [--out assets/blender/jax.blend] [--preview DIR]

Follows docs/STYLE.md and the concepts in assets/concepts/jax/:
  * 1.6 m, feet at the origin, facing +X, meters, 60 fps
  * late-90s segmented model: each part is rigid and bound 100% to one bone
    (no weight painting), flat shaded, flat colors, about 2,000 triangles
  * 21 bones, Blender .L/.R names so pose mirroring (Ctrl+C / Ctrl+Shift+V) works.
    Jax's left is +Y (he faces +X).
  * the 30 "Blockout first" actions from docs/ANIMATIONS.md, already the right
    length, keyed in the rest pose on the first and last frame, with pose
    markers on the frames that matter (hit, IASA, intangible, ...). Show them in
    the Action Editor with View > Show Pose Markers.

This makes a starting point, not final art: open the .blend and change anything.
Re-running the script overwrites the .blend, so once you start posing, work
in the .blend and don't re-run it.
"""
import math
import os
import re
import sys

import bmesh
import bpy
import mathutils
from mathutils import Matrix, Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ANIMATIONS_MD = os.path.join(REPO, "docs", "ANIMATIONS.md")

# --- Palette (docs/STYLE.md), sRGB hex -------------------------------------------
COLORS = {
    "jax_jacket": "#283D5C",
    "jax_jacket_dark": "#1F2D46",   # gloves, cuffs, hem
    "jax_helmet": "#2F4A7A",
    "jax_camo": "#3A5A50",
    "jax_visor": "#0E1327",
    "jax_highlight": "#E8F4FF",
    "jax_rim": "#5B6675",
    "jax_pants": "#4A5A40",
    "jax_strap": "#3A4632",
    "jax_boot": "#5A4B38",
    "jax_sole": "#3A3026",
    "jax_steel": "#6F8590",
    "jax_steel_dark": "#4E5D66",
    "jax_cyan": "#3FE6F0",          # emissive
    "jax_zip": "#8A9099",
}
EMISSIVE = {"jax_cyan": 3.0, "jax_highlight": 0.5}


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"out": os.path.join(REPO, "assets", "blender", "jax.blend"), "preview": None}
    for i, a in enumerate(argv):
        if a in ("--out", "--preview") and i + 1 < len(argv):
            opts[a[2:]] = os.path.abspath(argv[i + 1])
    return opts


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def make_materials():
    mats = []
    for name, hx in COLORS.items():
        rgb = [srgb_to_linear(int(hx[i:i + 2], 16) / 255.0) for i in (1, 3, 5)]
        m = bpy.data.materials.new(name)
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.85
        if name in EMISSIVE:
            bsdf.inputs["Emission Color"].default_value = (*rgb, 1.0)
            bsdf.inputs["Emission Strength"].default_value = EMISSIVE[name]
        m.diffuse_color = (*rgb, 1.0)  # what the Solid viewport shows
        mats.append(m)
    return mats


MAT_NAMES = list(COLORS.keys())


# --- Mesh building: one bmesh, every part tagged with a material and a bone -------

class Builder:
    def __init__(self):
        self.bm = bmesh.new()
        self.groups = {}  # bone -> [BMVert]

    def _tag(self, verts, bone, mat):
        faces = {f for v in verts for f in v.link_faces}
        idx = MAT_NAMES.index(mat)
        for f in faces:
            f.material_index = idx
            f.smooth = False
        self.groups.setdefault(bone, []).extend(verts)
        return faces

    def box(self, center, size, bone, mat, bevel=0.0, rot=None):
        res = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = res["verts"]
        m = Matrix.Translation(Vector(center)) @ (rot or Matrix.Identity(4)) @ Matrix.Diagonal((*size, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        if bevel > 0:
            edges = list({e for v in verts for e in v.link_edges})
            res2 = bmesh.ops.bevel(self.bm, geom=edges + verts, offset=bevel, segments=1,
                                   affect="EDGES", profile=0.5)
            verts = list({v for f in res2["faces"] for v in f.verts} | set(v for v in verts if v.is_valid))
        return self._tag([v for v in verts if v.is_valid], bone, mat)

    def cone(self, p0, p1, r0, r1, segs, bone, mat, squash=(1.0, 1.0), cap=True, twist=0.0):
        """A tapered cylinder from p0 (radius r0) to p1 (radius r1). `squash`
        scales the cross-section (x, y) to make it elliptical."""
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        res = bmesh.ops.create_cone(self.bm, cap_ends=cap, cap_tris=False, segments=segs,
                                    radius1=r0, radius2=r1, depth=d.length)
        verts = res["verts"]
        rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
        m = (Matrix.Translation((p0 + p1) / 2) @ rot @ Matrix.Rotation(twist, 4, "Z")
             @ Matrix.Diagonal((squash[0], squash[1], 1.0, 1.0)))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self._tag(verts, bone, mat)

    def sphere(self, center, radii, u, v, bone, mat):
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=u, v_segments=v, radius=1.0)
        verts = res["verts"]
        m = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((*radii, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self._tag(verts, bone, mat)

    def band(self, z0, z1, rx, ry, bulge, segs, bone, mat, x=0.0):
        """A puffy jacket band: widest in the middle (the quilted look)."""
        zm = (z0 + z1) / 2
        f1 = self.cone((x, 0, z0), (x, 0, zm), 1.0, 1.0 + bulge, segs, bone, mat, squash=(rx, ry), cap=True)
        f2 = self.cone((x, 0, zm), (x, 0, z1), 1.0 + bulge, 1.0, segs, bone, mat, squash=(rx, ry), cap=True)
        return f1 | f2

    def to_object(self, name, mats):
        me = bpy.data.meshes.new(name)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        self.bm.verts.ensure_lookup_table()
        index = {v: i for i, v in enumerate(self.bm.verts)}
        self.bm.to_mesh(me)
        for m in mats:
            me.materials.append(m)
        for bone, verts in self.groups.items():
            vg = ob.vertex_groups.get(bone) or ob.vertex_groups.new(name=bone)
            vg.add(sorted({index[v] for v in verts if v.is_valid}), 1.0, "REPLACE")
        self.bm.free()
        return ob


# --- Proportions (meters; +X forward, +Y = Jax's left, +Z up) ----------------------

SHOULDER_Z = 1.25
SHOULDER_Y = 0.27
ARM_OUT = math.radians(22)        # A-pose: arms hang 22 degrees out from the body
UPPER_ARM = 0.25
FOREARM = 0.22
HIP_Y = 0.105
HIP_Z = 0.80
KNEE_Z = 0.45
ANKLE_Z = 0.13
HEAD_C = Vector((0.0, 0.0, 1.43))
HEAD_R = 0.175


def arm_points(side):
    s = 1 if side == "L" else -1
    sh = Vector((0.0, s * SHOULDER_Y, SHOULDER_Z))
    d = Vector((0.0, s * math.sin(ARM_OUT), -math.cos(ARM_OUT)))
    el = sh + d * UPPER_ARM
    wr = el + d * FOREARM + Vector((0.02, 0, 0))
    hand = wr + d * 0.1
    return sh, el, wr, hand


def leg_points(side):
    s = 1 if side == "L" else -1
    hip = Vector((0.0, s * HIP_Y, HIP_Z))
    knee = Vector((0.015, s * 0.115, KNEE_Z))
    ankle = Vector((0.0, s * 0.115, ANKLE_Z))
    toe = Vector((0.17, s * 0.115, 0.02))
    return hip, knee, ankle, toe


def build_body(b: Builder):
    # Legs: olive cargo pants, chunky brown boots.
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        hip, knee, ankle, toe = leg_points(side)
        b.cone(hip + Vector((0, 0, 0.04)), knee, 0.098, 0.085, 8, "thigh." + side, "jax_pants")
        b.cone(knee, ankle + Vector((0, 0, 0.08)), 0.085, 0.078, 8, "shin." + side, "jax_pants")
        b.box((0.0, s * 0.19, 0.6), (0.08, 0.03, 0.12), "thigh." + side, "jax_strap", bevel=0.008)  # cargo pocket
        b.cone(ankle + Vector((0, 0, -0.06)), ankle + Vector((0, 0, 0.12)), 0.092, 0.088, 8, "foot." + side, "jax_boot")
        b.box((0.06, s * 0.115, 0.075), (0.28, 0.145, 0.12), "foot." + side, "jax_boot", bevel=0.012)
        b.box((0.06, s * 0.115, 0.014), (0.295, 0.155, 0.03), "foot." + side, "jax_sole")
    b.box((0.0, 0.0, 0.8), (0.24, 0.3, 0.12), "hips", "jax_pants", bevel=0.02)

    # Puffy navy jacket: ribbed hem, three quilted bands, high collar.
    b.cone((0, 0, 0.8), (0, 0, 0.85), 1.0, 1.0, 10, "spine", "jax_jacket_dark", squash=(0.16, 0.23))
    b.band(0.84, 0.99, 0.17, 0.245, 0.09, 10, "spine", "jax_jacket")
    b.band(0.98, 1.13, 0.18, 0.26, 0.09, 10, "chest", "jax_jacket")
    b.band(1.12, 1.27, 0.17, 0.25, 0.08, 10, "chest", "jax_jacket")
    b.cone((0, 0, 1.25), (0, 0, 1.31), 1.0, 0.75, 10, "chest", "jax_jacket", squash=(0.16, 0.24))  # shoulder slope
    b.cone((0.005, 0, 1.27), (0.005, 0, 1.36), 0.13, 0.12, 10, "neck", "jax_jacket", squash=(1.0, 1.1))  # collar
    b.box((0.192, 0.0, 1.07), (0.012, 0.012, 0.3), "chest", "jax_zip")  # zipper
    # Backpack straps (dark olive) over the shoulders.
    for s in (1, -1):
        b.box((0.17, s * 0.12, 1.1), (0.03, 0.045, 0.3), "chest", "jax_strap", rot=Matrix.Rotation(math.radians(-8), 4, "Y"))
        b.box((0.0, s * 0.13, 1.3), (0.34, 0.05, 0.03), "chest", "jax_strap")

    # Arms: puffy sleeves, dark ribbed cuffs, blocky gloved fists.
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand = arm_points(side)
        b.sphere(sh + Vector((0, s * 0.01, -0.02)), (0.1, 0.1, 0.095), 8, 5, "upper_arm." + side, "jax_jacket")
        b.cone(sh, el, 0.085, 0.078, 8, "upper_arm." + side, "jax_jacket")
        b.cone(el, wr + (el - wr).normalized() * 0.04, 0.078, 0.07, 8, "forearm." + side, "jax_jacket")
        b.cone(wr + (el - wr).normalized() * 0.045, wr, 0.06, 0.06, 8, "forearm." + side, "jax_jacket_dark")
        d = (hand - wr).normalized()
        rot = Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4()
        fist_c = wr + d * 0.07
        b.box(fist_c, (0.12, 0.105, 0.125), "hand." + side, "jax_jacket_dark", bevel=0.02, rot=rot)
        b.box(fist_c + Vector((0.065, -s * 0.02, 0.01)), (0.035, 0.045, 0.06), "hand." + side, "jax_jacket_dark", rot=rot)  # thumb

    # Helmet: rounded shell with flat camo patches, big dark visor, ear discs.
    shell = b.sphere(HEAD_C, (HEAD_R * 1.02, HEAD_R, HEAD_R * 1.02), 12, 8, "head", "jax_helmet")
    camo = MAT_NAMES.index("jax_camo")
    for f in shell:
        c = f.calc_center_median() - HEAD_C
        if math.sin(c.x * 23 + c.z * 19) + math.cos(c.y * 21 - c.z * 13) > 0.35:
            f.material_index = camo
    b.sphere(HEAD_C + Vector((0.068, 0, -0.01)), (0.13, 0.152, 0.138), 12, 8, "head", "jax_visor")
    b.box(HEAD_C + Vector((0.19, 0.06, 0.06)), (0.012, 0.03, 0.022), "head", "jax_highlight",
          rot=Matrix.Rotation(math.radians(-35), 4, "Y"))
    for s in (1, -1):
        b.cone(HEAD_C + Vector((0.0, s * 0.165, -0.01)), HEAD_C + Vector((0.0, s * 0.19, -0.01)),
               0.05, 0.045, 10, "head", "jax_rim")
    b.cone(HEAD_C + Vector((0, 0, -0.16)), HEAD_C + Vector((0, 0, -0.1)), 0.13, 0.15, 12, "head", "jax_helmet",
           squash=(1.0, 0.95))  # chin ring

    # Jetpack: two capsules with cone tops, cyan light bands, center plate.
    for s in (1, -1):
        y = s * 0.17
        x = -0.29
        b.cone((x, y, 1.0), (x, y, 1.38), 0.09, 0.09, 8, "jetpack", "jax_steel")
        b.cone((x, y, 1.38), (x, y, 1.53), 0.09, 0.0, 8, "jetpack", "jax_steel")
        b.cone((x, y, 0.93), (x, y, 1.0), 0.06, 0.08, 8, "jetpack", "jax_steel_dark")
        for z in (1.08, 1.34):
            b.cone((x, y, z), (x, y, z + 0.022), 0.095, 0.095, 8, "jetpack", "jax_cyan")
        b.box((x, y + s * 0.092, 1.21), (0.012, 0.012, 0.18), "jetpack", "jax_cyan",
              rot=Matrix.Rotation(math.radians(-30), 4, "Y"))  # side panel line
        b.box((x, y + s * 0.088, 1.21), (0.11, 0.012, 0.2), "jetpack", "jax_steel_dark")  # side panel
    b.box((-0.25, 0.0, 1.2), (0.08, 0.2, 0.36), "jetpack", "jax_steel_dark", bevel=0.012)  # center housing


# --- Rig ---------------------------------------------------------------------------

def build_armature():
    data = bpy.data.armatures.new("JaxRig")
    data.display_type = "STICK"
    arm = bpy.data.objects.new("JaxRig", data)
    arm.show_in_front = True
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = data.edit_bones

    def bone(name, head, tail, parent=None, connect=False):
        bn = eb.new(name)
        bn.head, bn.tail = Vector(head), Vector(tail)
        if parent:
            bn.parent = eb[parent]
            bn.use_connect = connect
        return bn

    bone("root", (0, 0, 0), (0, -0.25, 0))  # lies flat on the floor, like most rigs
    bone("hips", (0, 0, HIP_Z), (0, 0, 0.92), "root")
    bone("spine", (0, 0, 0.92), (0, 0, 1.1), "hips", True)
    bone("chest", (0, 0, 1.1), (0, 0, 1.28), "spine", True)
    bone("neck", (0, 0, 1.28), (0, 0, 1.34), "chest", True)
    bone("head", (0, 0, 1.34), (0, 0, 1.6), "neck", True)
    bone("jetpack", (-0.25, 0, 1.0), (-0.25, 0, 1.35), "chest")
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand = arm_points(side)
        bone("shoulder." + side, (0, s * 0.06, 1.26), sh, "chest")
        bone("upper_arm." + side, sh, el, "shoulder." + side, True)
        bone("forearm." + side, el, wr, "upper_arm." + side, True)
        bone("hand." + side, wr, hand, "forearm." + side, True)
        hip, knee, ankle, toe = leg_points(side)
        bone("thigh." + side, hip, knee, "hips")
        bone("shin." + side, knee, ankle, "thigh." + side, True)
        bone("foot." + side, ankle, toe, "shin." + side, True)
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


# --- Actions from docs/ANIMATIONS.md -----------------------------------------------

LOOP_LENGTHS = {"idle": 61, "walk": 61, "run": 41, "fall": 31, "fastfall": 31, "helpless": 31,
                "shield": 61, "tumble": 31, "grab_hold": 61, "lying": 61, "dizzy": 61, "ledge_hang": 61}


def read_animation_table():
    """{name: (frames_text, keys_text)} from the tables, and the blockout list."""
    rows, blockout = {}, []
    in_blockout = False
    with open(ANIMATIONS_MD, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\|\s*`([a-z0-9_]+)`\s*\|([^|]*)\|([^|]*)\|([^|]*)\|", line)
            if m:
                rows[m.group(1)] = (m.group(3).strip(), m.group(4).strip())
            if line.startswith("## Blockout first"):
                in_blockout = True
            elif line.startswith("## ") and in_blockout:
                in_blockout = False
            elif in_blockout and re.match(r"\d+\.", line.strip()):
                blockout += re.findall(r"`([a-z0-9_]+)`", line)
    return rows, blockout


def action_length(name, frames_text):
    if "loop" in frames_text:
        return LOOP_LENGTHS.get(name, 61)
    m = re.search(r"(\d+)\s*[–-]\s*(\d+)\s*pose", frames_text)
    if m:
        return int(m.group(2))
    m = re.search(r"\d+", frames_text)
    return int(m.group(0)) if m else 20


def markers_for(keys_text):
    """[(frame, label)] from the Key frames column."""
    out = []
    for part in keys_text.split(";"):
        part = part.strip()
        rng = re.findall(r"(\d+)\s*[–-]\s*(\d+)", part)
        single = re.findall(r"\b(\d+)\b", part)
        if part.startswith("hit") or part.startswith("strong hit") or part.startswith("weak hit") \
                or "hits" in part:
            label = part.split(" ")[0] if not part.startswith(("strong", "weak")) else part.split(" ")[0]
            if rng:
                for i, (a, b2) in enumerate(rng):
                    tag = label if len(rng) == 1 else "%s %d" % (label, i + 1)
                    out += [(int(a), tag), (int(b2), tag + " end")]
            elif single:
                out.append((int(single[0]), label))
        elif part.startswith("intangible") and rng:
            out += [(int(rng[0][0]), "intangible"), (int(rng[0][1]), "intangible end")]
        elif part.startswith("can act from") and single:
            out.append((int(single[0]), "IASA"))
        elif part.startswith("next jab from") and single:
            out.append((int(single[0]), "next jab"))
        elif part.startswith("charge holds on") and single:
            out.append((int(single[0]), "charge hold"))
        elif "released on" in part and single:
            out.append((int(single[-1]), "release"))
        elif part.startswith("grab reaches") and rng:
            out += [(int(rng[0][0]), "grab"), (int(rng[0][1]), "grab end")]
        elif part.startswith("landing lag") and single:
            out.append((1, "landing lag %s" % single[0]))
    return out


def build_actions(arm):
    rows, blockout = read_animation_table()
    if arm.animation_data is None:
        arm.animation_data_create()
    made = []
    for name in blockout:
        frames_text, keys_text = rows.get(name, ("20", ""))
        length = action_length(name, frames_text)
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        arm.animation_data.action = act
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            for f in (1, length):
                pb.keyframe_insert("rotation_quaternion", frame=f)
                pb.keyframe_insert("location", frame=f)
        act.use_frame_range = True
        act.frame_start, act.frame_end = 1, length
        act.use_cyclic = "loop" in frames_text
        for frame, label in markers_for(keys_text):
            mk = act.pose_markers.new(label)
            mk.frame = frame
        made.append((name, length))
    idle = bpy.data.actions.get("idle")
    arm.animation_data.action = idle
    return made


# --- Scene, binding, preview -------------------------------------------------------

def setup_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.armatures, bpy.data.actions, bpy.data.materials,
                 bpy.data.cameras, bpy.data.lights):
        for item in list(coll):
            coll.remove(item)
    sc = bpy.context.scene
    sc.render.fps, sc.render.fps_base = 60, 1
    sc.unit_settings.system, sc.unit_settings.scale_length = "METRIC", 1.0
    sc.frame_start, sc.frame_end = 1, 61


def bind(mesh_ob, arm):
    mesh_ob.parent = arm
    mod = mesh_ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm


def add_readme():
    t = bpy.data.texts.new("JAX_README")
    t.write(__doc__ + "\nExport: blender --background assets/blender/jax.blend --python "
            "tools/blender/export_glb.py -- --out assets/models/jax.glb\n")


def render_previews(out_dir, mesh_ob, arm):
    os.makedirs(out_dir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_object_outline, sh.object_outline_color = True, (0, 0, 0)
    sh.show_cavity = False
    sc.render.film_transparent = False
    sc.world = sc.world or bpy.data.worlds.new("World")
    sc.render.resolution_x, sc.render.resolution_y = 600, 900
    arm.hide_render = True
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type, cam_data.ortho_scale = "ORTHO", 1.85
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = Vector((0, 0, 0.8))
    views = {"front": (4, 0, 0.8), "side": (0, -4, 0.8), "back": (-4, 0, 0.8), "three_quarter": (3.0, -2.6, 2.0)}
    for name, loc in views.items():
        cam.location = Vector(loc)
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out_dir, "jax_%s.png" % name)
        bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    arm.hide_render = False


def main():
    opts = parse_args()
    setup_scene()
    mats = make_materials()
    b = Builder()
    build_body(b)
    mesh_ob = b.to_object("Jax", mats)
    arm = build_armature()
    bind(mesh_ob, arm)
    made = build_actions(arm)
    add_readme()
    tris = sum(len(p.vertices) - 2 for p in mesh_ob.data.polygons)
    print("Jax: %d triangles, %d bones, %d actions: %s" % (
        tris, len(arm.data.bones), len(made), ", ".join("%s(%d)" % m for m in made)))
    if opts["preview"]:
        render_previews(opts["preview"], mesh_ob, arm)
    os.makedirs(os.path.dirname(opts["out"]), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=opts["out"])
    print("Saved", opts["out"])


main()
