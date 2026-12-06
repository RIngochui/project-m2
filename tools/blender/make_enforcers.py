"""Build the enforcer enemies: assets/blender/grunt.blend, rusher.blend,
grabber.blend and elite.blend.

    blender --background --factory-startup --python tools/blender/make_enforcers.py -- \
        [--only grunt|rusher|grabber|elite] [--preview DIR]

Low-poly models from the turnarounds in assets/concepts/grunts/ and the art
bible (docs/STYLE.md, "Enforcers"):
  grunt   baton grunt (grunts/baton grunt.jpg), about 1.4 m: rounded white
          helmet with an orange visor band and ear discs, white chest/back
          plates, shoulder pads and backpack over an orange jumpsuit, light
          stun baton in the right hand.
  rusher  grunts/rusher grunt.jpg, 1.4 m on the grunt's rig: red helmet stripe
          and visor, dark collar, forearm guards, thigh holster, red knee pads.
  grabber grunts/grabber grunt.jpg, 1.4 m on the grunt's rig: grey armor and
          stacked pauldrons, gold visor, huge segmented gauntlets.
  elite  Unit 09, about 2.0 m: dark red armor plates over a white suit with
         orange bands, white helmet with a red stripe and dark slit visor,
         power baton in the right hand, riot shield on the left.

Same bone names as Jax (tools/blender/make_jax.py) minus the jetpack, so
tools/blender/pose_jax.py can pose all three. Every part is rigid on one bone.
Props are separate meshes skinned to the hand bones, so they can be swapped.
Feet at the origin, facing +X. Re-running overwrites the files: pose and
export afterwards (tools/blender/README.md).
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

COLORS = {
    "enf_white": "#DBDAD6",
    "enf_orange": "#E08A2E",
    "enf_steel": "#A7A49A",
    "enf_dark": "#4A4844",
    "enf_black": "#1C1C22",
    "enf_red": "#772927",
    "enf_belt": "#5D554B",
    "enf_shield": "#94999B",
    "enf_rim": "#2E3032",
    "enf_slit": "#E08A2E",       # grunt visor, slightly emissive
    "enf_stun": "#FEF97B",       # stun baton glow
    "enf_power": "#FA5E58",      # power baton head
    "enf_stripe": "#C7332F",     # rusher helmet stripe and knee pads
    "enf_visor_red": "#E0453A",  # rusher visor
    "enf_grey": "#8E9294",       # grabber armor
    "enf_grey_dark": "#62676A",  # grabber gauntlet fingers and cuffs
    "enf_gold": "#D4A72C",       # grabber visor
}
EMISSIVE = {"enf_slit": 0.8, "enf_stun": 3.0, "enf_power": 2.5, "enf_visor_red": 0.8, "enf_gold": 0.4}
MAT_NAMES = list(COLORS.keys())
SHIELD_TURN = 40.0  # degrees the riot shield turns its face toward the camera
ARM_OUT = math.radians(22)  # A-pose, same as Jax (pose_jax.py assumes it)

# Proportions per enforcer (meters; +X forward, +Y = the enforcer's left, +Z up).
SPECS = {
    "grunt": dict(hip_z=0.58, hip_y=0.085, knee_z=0.32, ankle_z=0.09, foot_y=0.09, toe_x=0.12,
                  spine_z=0.72, chest_z=0.80, neck_z=0.93, head_z=0.96, shoulder=(0.92, 0.2),
                  upper=0.19, fore=0.17, hand=0.08, head_c=(0.01, 0.0, 1.13)),
    "rusher": None,   # the grunt's proportions (same rig, so the grunt's poses fit)
    "grabber": None,
    "elite": dict(hip_z=0.88, hip_y=0.16, knee_z=0.5, ankle_z=0.15, foot_y=0.17, toe_x=0.2,
                  spine_z=1.1, chest_z=1.28, neck_z=1.5, head_z=1.58, shoulder=(1.47, 0.4),
                  upper=0.32, fore=0.29, hand=0.12, head_c=(0.03, 0.0, 1.79)),
}


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"only": None, "preview": None}
    for i, a in enumerate(argv):
        if a == "--only" and i + 1 < len(argv):
            opts["only"] = argv[i + 1]
        if a == "--preview" and i + 1 < len(argv):
            opts["preview"] = os.path.abspath(argv[i + 1])
    return opts


def srgb_to_linear(c):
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
        m.diffuse_color = (*rgb, 1.0)
        mats.append(m)
    return mats


class Builder:
    """One bmesh; every part tagged with a material and the bone it rides on."""

    def __init__(self):
        self.bm = bmesh.new()
        self.groups = {}

    def _tag(self, verts, bone, mat):
        faces = {f for v in verts for f in v.link_faces}
        for f in faces:
            f.material_index = MAT_NAMES.index(mat)
            f.smooth = False
        self.groups.setdefault(bone, []).extend(verts)
        return faces

    def box(self, center, size, bone, mat, bevel=0.0, rot=None):
        verts = bmesh.ops.create_cube(self.bm, size=1.0)["verts"]
        m = Matrix.Translation(Vector(center)) @ (rot or Matrix.Identity(4)) @ Matrix.Diagonal((*size, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        if bevel > 0:
            edges = list({e for v in verts for e in v.link_edges})
            res = bmesh.ops.bevel(self.bm, geom=edges + verts, offset=bevel, segments=1, affect="EDGES", profile=0.5)
            verts = list({v for f in res["faces"] for v in f.verts} | {v for v in verts if v.is_valid})
        return self._tag([v for v in verts if v.is_valid], bone, mat)

    def cone(self, p0, p1, r0, r1, segs, bone, mat, squash=(1.0, 1.0)):
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        verts = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segs,
                                      radius1=r0, radius2=r1, depth=d.length)["verts"]
        rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
        m = Matrix.Translation((p0 + p1) / 2) @ rot @ Matrix.Diagonal((squash[0], squash[1], 1.0, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self._tag(verts, bone, mat)

    def sphere(self, center, radii, u, v, bone, mat):
        verts = bmesh.ops.create_uvsphere(self.bm, u_segments=u, v_segments=v, radius=1.0)["verts"]
        m = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((*radii, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self._tag(verts, bone, mat)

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


# --- Skeleton points ------------------------------------------------------------------

def arm_points(p, side):
    s = 1 if side == "L" else -1
    sz, sy = p["shoulder"]
    sh = Vector((0.0, s * sy, sz))
    d = Vector((0.0, s * math.sin(ARM_OUT), -math.cos(ARM_OUT)))
    el = sh + d * p["upper"]
    wr = el + d * p["fore"]
    return sh, el, wr, wr + d * p["hand"], d


def leg_points(p, side):
    s = 1 if side == "L" else -1
    hip = Vector((0.0, s * p["hip_y"], p["hip_z"]))
    knee = Vector((0.012, s * p["foot_y"], p["knee_z"]))
    ankle = Vector((0.0, s * p["foot_y"], p["ankle_z"]))
    toe = Vector((p["toe_x"], s * p["foot_y"], 0.02))
    return hip, knee, ankle, toe


def frame_along(d):
    """Rotation whose local Z runs along d and local X faces forward (+X)."""
    z = d.normalized()
    x = (Vector((1, 0, 0)) - z * z.x).normalized()
    y = z.cross(x)
    return Matrix((x, y, z)).transposed().to_4x4()


# --- Grunt ----------------------------------------------------------------------------

def enforcer_body(b: Builder, p, o):
    """The light enforcers' shared body (grunt, rusher, grabber): legs, belt,
    jumpsuit torso, chest and back plates, neck, arms and gloves. `o` holds
    the variant's limb radius scale and plate colors."""
    k = o.get("limb", 1.0)
    plate = o.get("plate", "enf_white")
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        hip, knee, ankle, toe = leg_points(p, side)
        b.cone(hip + Vector((0, 0, 0.03)), knee, 0.088 * k, 0.074 * k, 8, "thigh." + side, "enf_orange")
        b.cone(knee, ankle + Vector((0, 0, 0.06)), 0.074 * k, 0.068 * k, 8, "shin." + side, "enf_orange")
        b.cone(ankle + Vector((0, 0, -0.05)), ankle + Vector((0, 0, 0.12)), 0.078, 0.075, 8, "foot." + side, "enf_dark")
        b.box((0.035, s * p["foot_y"], 0.045), (0.21, 0.115, 0.09), "foot." + side, "enf_dark", bevel=0.012)
    hz = p["hip_z"]
    w = o.get("torso", 1.0)
    b.box((0, 0, hz), (0.17 * w, 0.22 * w, 0.1), "hips", "enf_orange", bevel=0.01)
    b.cone((0, 0, hz + 0.02), (0, 0, hz + 0.06), 1.0, 1.0, 10, "hips", "enf_dark", squash=(0.118 * w, 0.155 * w))
    b.box((0.118 * w, 0, hz + 0.04), (0.02, 0.06, 0.035), "hips", "enf_steel")  # buckle
    b.cone((0, 0, hz + 0.05), (0, 0, p["chest_z"]), 1.0, 1.08, 10, "spine", "enf_orange",
           squash=(0.115 * w, 0.155 * w))
    b.cone((0, 0, p["chest_z"]), (0, 0, p["neck_z"]), 1.08, 1.0, 10, "chest", "enf_orange",
           squash=(0.115 * w, 0.155 * w))
    # Chest plate: pecs over an ab plate, seams like the turnarounds.
    b.box((0.075 * w, 0, 0.855), (0.13, 0.31 * w, 0.14), "chest", plate, bevel=0.025)
    b.box((0.07 * w, 0, 0.75), (0.12, 0.23 * w, 0.1), "spine", plate, bevel=0.02)
    b.box((0.142 * w, 0, 0.855), (0.012, 0.012, 0.11), "chest", "enf_steel")  # pec seam
    for z in (0.785, 0.745):
        b.box((0.131 * w, 0, z), (0.012, 0.17 * w, 0.008), "spine", "enf_steel")  # ab seams
    b.box((-0.06 * w, 0, 0.84), (0.1, 0.26 * w, 0.2), "chest", plate, bevel=0.02)  # back plate
    b.cone((0, 0, p["neck_z"] - 0.03), (0, 0, p["head_z"] + 0.03), 0.075, 0.07, 8, "neck", "enf_dark")
    for side in ("L", "R"):  # dark harness straps over the shoulders
        s = 1 if side == "L" else -1
        b.box((0.0, s * 0.1 * w, 0.915), (0.24 * w, 0.045, 0.03), "chest", "enf_dark")
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand, d = arm_points(p, side)
        b.cone(sh, el, 0.058 * k, 0.054 * k, 8, "upper_arm." + side, "enf_orange")
        b.cone(el, wr, 0.054 * k, 0.048 * k, 8, "forearm." + side, "enf_orange")
        if not o.get("gauntlets"):
            b.cone(wr - d * 0.03, wr + d * 0.01, 0.056, 0.056, 8, "forearm." + side, "enf_dark")  # glove cuff
            b.box(wr + d * 0.05, (0.095, 0.08, 0.1), "hand." + side, "enf_dark", bevel=0.014, rot=frame_along(d))
        if o.get("pads", True):
            b.box(sh + Vector((0, s * 0.03, 0.0)), (0.14, 0.11, 0.1), "upper_arm." + side, plate, bevel=0.03)


def enforcer_helmet(b: Builder, p, shell, visor, stripe=None, visor_h=0.05, visor_d=0.0):
    """Rounded faceted helmet (a beveled box rounded off by a dome), a visor
    band across the front, a dark chin seal and an ear disc on each side.
    `stripe` paints a front-to-back center stripe (the rusher's red)."""
    hc = Vector(p["head_c"])
    dome = b.sphere(hc + Vector((0, 0, 0.01)), (0.16, 0.15, 0.16), 10, 7, "head", shell)
    if stripe:
        si = MAT_NAMES.index(stripe)
        for f in dome:
            c = f.calc_center_median() - hc
            if abs(c.y) < 0.035 and c.z > -0.02:
                f.material_index = si
    b.box(hc + Vector((0.0, 0, -0.04)), (0.27, 0.27, 0.14), "head", shell, bevel=0.045)
    b.box(hc + Vector((0.075, 0, -0.115)), (0.13, 0.17, 0.06), "head", "enf_dark", bevel=0.02)  # chin seal
    b.box(hc + Vector((0.146 + visor_d, 0, 0.0)), (0.05, 0.2, visor_h), "head", visor, bevel=0.01)
    for s in (1, -1):
        b.cone(hc + Vector((-0.01, s * 0.13, -0.02)), hc + Vector((-0.01, s * 0.155, -0.02)), 0.055, 0.05, 8,
               "head", "enf_dark")


def build_backpack(b: Builder, p, mat="enf_white"):
    b.box((-0.145, 0, 0.83), (0.1, 0.22, 0.22), "chest", mat, bevel=0.025)
    b.box((-0.197, 0, 0.75), (0.012, 0.12, 0.035), "chest", "enf_dark")  # vent slot


# --- Grunt (baton grunt) ----------------------------------------------------------------

def build_grunt(b: Builder, p):
    """grunts/baton grunt.jpg: white helmet with an orange visor band, chest
    and back plates, backpack, shoulder pads, stun baton."""
    enforcer_body(b, p, {})
    enforcer_helmet(b, p, "enf_white", "enf_slit")
    build_backpack(b, p)


# --- Rusher ---------------------------------------------------------------------------

def build_rusher(b: Builder, p):
    """grunts/rusher grunt.jpg: leaner, red center stripe and red visor, dark
    collar, white forearm guards, a holster on the right thigh, red knee pads,
    dark shin bands. No weapon (it lunges and spins)."""
    enforcer_body(b, p, {"limb": 0.9, "torso": 0.95})
    enforcer_helmet(b, p, "enf_white", "enf_visor_red", stripe="enf_stripe")
    build_backpack(b, p, "enf_steel")
    b.cone((0, 0, p["neck_z"] - 0.04), (0, 0, p["neck_z"] + 0.05), 0.1, 0.085, 8, "chest", "enf_dark")  # collar
    for s in (1, -1):
        b.box((0.09, s * 0.06, 0.9), (0.02, 0.02, 0.012), "chest", "enf_visor_red")  # collar lights
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand, d = arm_points(p, side)
        rot = frame_along(d)
        b.box(el + d * 0.09 + (rot @ Vector((0, s * 0.03, 0, 0))).to_3d(), (0.06, 0.05, 0.12), "forearm." + side,
              "enf_white", bevel=0.012, rot=rot)
        hip, knee, ankle, toe = leg_points(p, side)
        b.box(knee + Vector((0.05, 0, 0.0)), (0.07, 0.1, 0.09), "shin." + side, "enf_stripe", bevel=0.02)  # knee pad
        b.cone(ankle + Vector((0, 0, 0.1)), ankle + Vector((0, 0, 0.14)), 0.062, 0.062, 8, "shin." + side, "enf_dark")
        b.cone(knee + Vector((0, 0, 0.05)), knee + Vector((0, 0, 0.08)), 0.064, 0.066, 8, "thigh." + side, "enf_dark")
    hip, knee, _, _ = leg_points(p, "R")
    b.box(hip.lerp(knee, 0.35) + Vector((0.02, -0.075, 0.0)), (0.07, 0.035, 0.12), "thigh.R", "enf_white",
          bevel=0.01)  # holster
    b.cone(hip.lerp(knee, 0.45) + Vector((0, 0, -0.01)), hip.lerp(knee, 0.45) + Vector((0, 0, 0.02)), 0.075, 0.075, 8,
           "thigh.R", "enf_dark")  # holster strap


# --- Grabber --------------------------------------------------------------------------

def build_grabber(b: Builder, p):
    """grunts/grabber grunt.jpg: grey armor (chest, back, layered shoulder
    pauldrons), grey helmet with a big gold visor, and huge segmented grey
    gauntlets over the forearms and hands. No weapon (it grabs)."""
    enforcer_body(b, p, {"plate": "enf_grey", "pads": False, "gauntlets": True, "torso": 1.12})
    enforcer_helmet(b, p, "enf_grey", "enf_gold", visor_h=0.095, visor_d=0.0)
    b.box((-0.15, 0, 0.84), (0.1, 0.28, 0.22), "chest", "enf_grey", bevel=0.025)  # back armor
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand, d = arm_points(p, side)
        for i, (dz, size) in enumerate(((0.06, (0.2, 0.16, 0.08)), (0.0, (0.21, 0.17, 0.08)),
                                        (-0.06, (0.19, 0.15, 0.07)))):
            b.box(sh + Vector((0, s * (0.05 + i * 0.012), dz)), size, "upper_arm." + side, "enf_grey", bevel=0.02)
        rot = frame_along(d)
        b.box(el + d * 0.1, (0.17, 0.17, 0.2), "forearm." + side, "enf_grey", bevel=0.025, rot=rot)
        b.box(el + d * 0.1 + d * 0.11, (0.18, 0.18, 0.03), "forearm." + side, "enf_grey_dark", rot=rot)  # cuff
        palm = wr + d * 0.12
        b.box(palm, (0.2, 0.19, 0.16), "hand." + side, "enf_grey", bevel=0.025, rot=rot)
        for j in range(4):  # chunky fingers, curled forward
            off = (rot @ Vector((0.06, (j - 1.5) * 0.045, 0.1, 0))).to_3d()
            b.box(palm + off, (0.07, 0.04, 0.08), "hand." + side, "enf_grey_dark", bevel=0.01, rot=rot)
        b.box(palm + (rot @ Vector((0.07, -s * 0.11, 0.0, 0))).to_3d(), (0.06, 0.05, 0.08), "hand." + side,
              "enf_grey_dark", bevel=0.01, rot=rot)  # thumb


def build_stun_baton(b: Builder, p):
    _, _, wr, _, d = arm_points(p, "R")
    grip = wr + d * 0.045
    b.cone(grip - d * 0.09, grip + d * 0.2, 0.021, 0.021, 8, "hand.R", "enf_white")
    for t in (-0.07, 0.12):
        b.cone(grip + d * t, grip + d * (t + 0.03), 0.024, 0.024, 8, "hand.R", "enf_orange")
    b.cone(grip + d * 0.2, grip + d * 0.23, 0.026, 0.026, 8, "hand.R", "enf_dark")
    b.cone(grip + d * 0.23, grip + d * 0.44, 0.024, 0.02, 8, "hand.R", "enf_stun")


# --- Elite ----------------------------------------------------------------------------

def build_elite(b: Builder, p):
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        hip, knee, ankle, toe = leg_points(p, side)
        fy = s * p["foot_y"]
        b.cone(hip + Vector((0, 0, 0.04)), knee, 0.14, 0.12, 8, "thigh." + side, "enf_white")
        b.cone(knee, ankle + Vector((0, 0, 0.1)), 0.12, 0.1, 8, "shin." + side, "enf_white")
        b.cone(hip + Vector((0, 0, -0.12)), hip + Vector((0, 0, -0.16)), 0.147, 0.145, 8, "thigh." + side, "enf_belt")
        b.box((0.1, s * 0.16, 0.67), (0.11, 0.22, 0.25), "thigh." + side, "enf_red", bevel=0.025)
        b.box((0.1, fy, 0.48), (0.12, 0.18, 0.13), "shin." + side, "enf_red", bevel=0.025)   # knee pad
        b.box((0.09, fy, 0.32), (0.09, 0.18, 0.2), "shin." + side, "enf_red", bevel=0.02)
        b.cone(ankle + Vector((0, 0, -0.08)), ankle + Vector((0, 0, 0.12)), 0.11, 0.105, 8, "foot." + side, "enf_dark")
        b.box((0.05, fy, 0.07), (0.3, 0.17, 0.14), "foot." + side, "enf_dark", bevel=0.015)
        b.box((0.17, fy, 0.065), (0.1, 0.175, 0.12), "foot." + side, "enf_red", bevel=0.015)
    hz = p["hip_z"]
    b.box((0, 0, hz), (0.3, 0.44, 0.16), "hips", "enf_white", bevel=0.02)
    b.cone((0, 0, hz - 0.02), (0, 0, hz + 0.03), 1.0, 1.0, 10, "hips", "enf_orange", squash=(0.17, 0.24))
    b.cone((0, 0, hz + 0.05), (0, 0, hz + 0.11), 1.0, 1.0, 10, "hips", "enf_belt", squash=(0.185, 0.26))
    b.cone((0, 0, hz + 0.08), (0, 0, p["chest_z"]), 1.0, 1.1, 10, "spine", "enf_white", squash=(0.19, 0.27))
    b.cone((0, 0, p["chest_z"]), (0, 0, p["neck_z"]), 1.1, 1.05, 10, "chest", "enf_white", squash=(0.19, 0.27))
    b.box((0.17, 0, 1.13), (0.1, 0.36, 0.14), "spine", "enf_red", bevel=0.02)       # abdomen plate
    b.box((0.14, 0, 1.33), (0.18, 0.54, 0.34), "chest", "enf_red", bevel=0.035)   # chest plate
    b.box((0.232, 0, 1.33), (0.02, 0.02, 0.26), "chest", "enf_rim")                  # plate seam
    b.box((-0.15, 0, 1.31), (0.16, 0.5, 0.38), "chest", "enf_red", bevel=0.03)    # back plate
    b.cone((0, 0, 1.42), (0, 0, 1.47), 1.12, 1.1, 10, "chest", "enf_orange", squash=(0.19, 0.27))
    for s in (1, -1):  # grey straps over the shoulders
        b.box((0.0, s * 0.2, 1.45), (0.36, 0.05, 0.03), "chest", "enf_belt")
    b.cone((0, 0, p["neck_z"] - 0.03), (0, 0, p["head_z"] + 0.03), 0.09, 0.085, 8, "neck", "enf_dark")
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand, d = arm_points(p, side)
        b.box(sh + Vector((0, s * 0.04, 0.03)), (0.3, 0.27, 0.24), "upper_arm." + side, "enf_red", bevel=0.04)
        b.cone(sh, el, 0.1, 0.09, 8, "upper_arm." + side, "enf_white")
        b.cone(sh + d * 0.18, sh + d * 0.22, 0.103, 0.1, 8, "upper_arm." + side, "enf_orange")
        b.cone(el, wr, 0.09, 0.08, 8, "forearm." + side, "enf_white")
        b.cone(el + d * 0.05, wr - d * 0.03, 0.115, 0.1, 8, "forearm." + side, "enf_red")
        b.box(wr + d * 0.06, (0.15, 0.14, 0.15), "hand." + side, "enf_dark", bevel=0.018, rot=frame_along(d))
    # Helmet: faceted white dome, red center stripe, dark slit visor, respirator.
    hc = Vector(p["head_c"])
    dome = b.sphere(hc, (0.19, 0.17, 0.19), 10, 7, "head", "enf_white")
    red = MAT_NAMES.index("enf_red")
    for f in dome:
        c = f.calc_center_median() - hc
        if abs(c.y) < 0.045 and c.z > -0.03 and c.x < 0.16:
            f.material_index = red
    b.box(hc + Vector((0.17, 0, 0.0)), (0.05, 0.2, 0.045), "head", "enf_black")
    b.box(hc + Vector((0.15, 0, -0.11)), (0.12, 0.15, 0.11), "head", "enf_steel", bevel=0.018)
    for dy, dz in ((0, -0.085), (-0.025, -0.11), (0.025, -0.11), (0, -0.135)):
        b.box(hc + Vector((0.212, dy, dz)), (0.006, 0.015, 0.015), "head", "enf_black")
    for s in (1, -1):
        b.box(hc + Vector((0.0, s * 0.165, 0.0)), (0.1, 0.03, 0.1), "head", "enf_white", bevel=0.012)


def build_power_baton(b: Builder, p):
    _, _, wr, _, d = arm_points(p, "R")
    grip = wr + d * 0.06
    b.cone(grip - d * 0.1, grip + d * 0.26, 0.03, 0.03, 8, "hand.R", "enf_black")
    b.cone(grip - d * 0.13, grip - d * 0.1, 0.036, 0.036, 8, "hand.R", "enf_black")   # pommel
    b.cone(grip + d * 0.26, grip + d * 0.32, 0.045, 0.045, 8, "hand.R", "enf_steel")  # collar
    b.sphere(grip + d * 0.44, (0.08, 0.08, 0.13), 6, 4, "hand.R", "enf_power")


def build_riot_shield(b: Builder, p):
    """A tall slab on the left fist, long side along the forearm. It sits on
    the back of the hanging arm, which is the front once the forearm is raised
    upright (how pose_jax.py holds it). The grip is near the top third, so
    the shield covers the body from the knees up, like the gameplay guard
    (elite_stats guard_bottom..guard_top)."""
    _, _, wr, _, d = arm_points(p, "L")
    rot = frame_along(d)  # local X = face normal, Z = along the forearm
    # -d is down the shield once the forearm points up.
    c = wr - d * 0.42 + (rot @ Vector((-0.28, 0, 0, 0))).to_3d()  # center near guard_x (0.7 m)
    # Turned SHIELD_TURN about its long axis, near edge forward, so the face
    # shows to the side-on game camera instead of a thin edge.
    rot = rot @ Matrix.Rotation(math.radians(SHIELD_TURN), 4, "Z")
    b.box(c, (0.11, 0.82, 1.38), "hand.L", "enf_rim", bevel=0.04, rot=rot)
    b.box(c, (0.13, 0.72, 1.28), "hand.L", "enf_shield", rot=rot)
    slot = c + (rot @ Vector((0, 0, 0.48, 0))).to_3d()
    b.box(slot, (0.135, 0.34, 0.06), "hand.L", "enf_black", rot=rot)


# --- Rig, scene, previews ---------------------------------------------------------------

def build_armature(name, p):
    data = bpy.data.armatures.new(name)
    data.display_type = "STICK"
    arm = bpy.data.objects.new(name, data)
    arm.show_in_front = True
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = data.edit_bones

    def bone(n, head, tail, parent=None, connect=False):
        bn = eb.new(n)
        bn.head, bn.tail = Vector(head), Vector(tail)
        if parent:
            bn.parent = eb[parent]
            bn.use_connect = connect
        return bn

    top = p["head_c"][2] + 0.2
    bone("root", (0, 0, 0), (0, -0.25, 0))
    bone("hips", (0, 0, p["hip_z"]), (0, 0, p["spine_z"]), "root")
    bone("spine", (0, 0, p["spine_z"]), (0, 0, p["chest_z"]), "hips", True)
    bone("chest", (0, 0, p["chest_z"]), (0, 0, p["neck_z"]), "spine", True)
    bone("neck", (0, 0, p["neck_z"]), (0, 0, p["head_z"]), "chest", True)
    bone("head", (0, 0, p["head_z"]), (0, 0, top), "neck", True)
    for side in ("L", "R"):
        s = 1 if side == "L" else -1
        sh, el, wr, hand, _ = arm_points(p, side)
        bone("shoulder." + side, (0, s * p["shoulder"][1] * 0.25, p["neck_z"] - 0.02), sh, "chest")
        bone("upper_arm." + side, sh, el, "shoulder." + side, True)
        bone("forearm." + side, el, wr, "upper_arm." + side, True)
        bone("hand." + side, wr, hand, "forearm." + side, True)
        hip, knee, ankle, toe = leg_points(p, side)
        bone("thigh." + side, hip, knee, "hips")
        bone("shin." + side, knee, ankle, "thigh." + side, True)
        bone("foot." + side, ankle, toe, "shin." + side, True)
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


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


def bind(ob, arm):
    ob.parent = arm
    ob.modifiers.new("Armature", "ARMATURE").object = arm


def render_previews(out_dir, name, arm, height):
    os.makedirs(out_dir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_object_outline, sh.object_outline_color = True, (0, 0, 0)
    sc.render.resolution_x, sc.render.resolution_y = 600, 900
    arm.hide_render = True
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type, cam_data.ortho_scale = "ORTHO", height * 1.2
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = Vector((0, 0, height * 0.5))
    views = {"front": (4, 0, 0), "side": (0, -4, 0), "back": (-4, 0, 0), "three_quarter": (3.0, -2.6, 1.2)}
    for view, loc in views.items():
        cam.location = target + Vector(loc)
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out_dir, "%s_%s.png" % (name, view))
        bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    arm.hide_render = False


BUILDS = {
    "grunt": (build_grunt, [("StunBaton", build_stun_baton)], 1.4),
    "rusher": (build_rusher, [], 1.4),
    "grabber": (build_grabber, [], 1.4),
    "elite": (build_elite, [("PowerBaton", build_power_baton), ("RiotShield", build_riot_shield)], 2.0),
}


def build(name, preview):
    setup_scene()
    mats = make_materials()
    p = SPECS[name] or SPECS["grunt"]
    body_fn, props, height = BUILDS[name]
    arm = build_armature(name.capitalize() + "Rig", p)
    b = Builder()
    body_fn(b, p)
    body = b.to_object(name.capitalize(), mats)
    bind(body, arm)
    tris = sum(len(f.vertices) - 2 for f in body.data.polygons)
    for prop_name, fn in props:
        pb = Builder()
        fn(pb, p)
        ob = pb.to_object(prop_name, mats)
        bind(ob, arm)
        tris += sum(len(f.vertices) - 2 for f in ob.data.polygons)
    arm.animation_data_create()
    act = bpy.data.actions.new("idle")
    act.use_fake_user = True
    arm.animation_data.action = act
    print("%s: %d triangles, %d bones" % (name, tris, len(arm.data.bones)))
    if preview:
        render_previews(preview, name, arm, height)
    out = os.path.join(REPO, "assets", "blender", name + ".blend")
    bpy.ops.wm.save_as_mainfile(filepath=out)
    print("Saved", out)


def main():
    opts = parse_args()
    for name in BUILDS:
        if opts["only"] in (None, name):
            build(name, opts["preview"])


main()
