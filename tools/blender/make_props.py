"""Build the arena prop kits from the concept art and export one .glb per kit.

    blender --background --factory-startup --python tools/blender/make_props.py -- \
        [--only barrier|rooftop|docks|boss] [--preview DIR] [--export]

Kits (each a .blend in assets/blender/ and, with --export, a .glb in
assets/models/ whose top-level objects the game instances by name):
  barrier  misc/barriers.jpg: Pylon (white post, orange band, hazard base),
           Plate (the floor plate it sinks into), Arrow (green exit arrow).
  rooftop  arenas/rooftops.jpg + rooftop building pieces.jpg: AC, WaterTower,
           Antenna, Shed, Skylight, Billboard, NeonBolt, NeonEye, Catwalk,
           Vent, Rubble.
  docks    arenas/dock.jpg + dock building pieces.jpg: ContainerBlue,
           ContainerRust, ContainerGreen, ContainerOpen, Crate, CrateSteel,
           Bollard, LampPost, Crane, Warehouse, Rocks, Catwalk.
  boss     arenas/boss arena.jpg: BossPlatform, Tower, Speakers, Searchlight,
           Billboard.

Flat colors, faceted low poly (docs/STYLE.md). Every object's origin is its
base center (feet on the floor), front facing -Y (the game camera), so the
game places them with plain positions. Glows (neon, lamps, the cyan field
emitters) are emissive materials; fields, beams and effects are Godot's.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

COLORS = {
    "white": "#DCDAD4",
    "orange": "#E08A2E",
    "grey": "#8E9294",
    "grey_dark": "#5A5E62",
    "black": "#232428",
    "hazard_yellow": "#F2C230",
    "hazard_black": "#1E1E22",
    "concrete": "#7A746E",
    "concrete_dark": "#57524E",
    "steel": "#6F777C",
    "steel_dark": "#454B50",
    "rust": "#7B4A33",
    "rust_dark": "#5A3626",
    "wood": "#8A6A48",
    "wood_dark": "#634A33",
    "crate_green": "#5E6B47",
    "box_blue": "#465A6E",
    "box_red": "#8A4A3A",
    "box_green": "#5C6E57",
    "glass": "#9DB7C2",
    "rope": "#B39A72",
    "tower": "#4A4F57",
    "tower_dark": "#33373D",
    "tower_orange": "#9C5A33",
    "panel": "#E9E7E1",
    "cyan": "#3FE6F0",
    "green": "#3DE36B",
    "neon_pink": "#E46BE8",
    "neon_yellow": "#F7D046",
    "neon_cyan": "#5FE8F2",
    "lamp": "#FFF1B8",
    "logo": "#8D9196",
}
EMISSIVE = {"cyan": 2.5, "green": 2.5, "neon_pink": 3.0, "neon_yellow": 3.0, "neon_cyan": 3.0, "lamp": 3.0}
MAT_NAMES = list(COLORS.keys())


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"only": None, "preview": None, "export": False}
    for i, a in enumerate(argv):
        if a == "--only" and i + 1 < len(argv):
            opts["only"] = argv[i + 1]
        if a == "--preview" and i + 1 < len(argv):
            opts["preview"] = os.path.abspath(argv[i + 1])
        if a == "--export":
            opts["export"] = True
    return opts


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def make_materials():
    mats = []
    for name, hx in COLORS.items():
        rgb = [srgb_to_linear(int(hx[i:i + 2], 16) / 255.0) for i in (1, 3, 5)]
        m = bpy.data.materials.new(name)
        m.use_nodes = True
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
    """One bmesh per object; every face tagged with a material."""

    def __init__(self):
        self.bm = bmesh.new()

    def _mat(self, faces, mat):
        idx = MAT_NAMES.index(mat)
        for f in faces:
            f.material_index = idx
            f.smooth = False
        return faces

    def _faces_of(self, verts):
        return list({f for v in verts for f in v.link_faces})

    def box(self, x, y, z, mat, rot=None, pivot=None, bevel=0.0):
        """Axis ranges x, y, z = (min, max); optional rotation about `pivot`."""
        c = Vector(((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2))
        size = (x[1] - x[0], y[1] - y[0], z[1] - z[0])
        verts = bmesh.ops.create_cube(self.bm, size=1.0)["verts"]
        m = Matrix.Translation(c) @ Matrix.Diagonal((*size, 1.0))
        if rot is not None:
            p = Vector(pivot if pivot is not None else c)
            m = Matrix.Translation(p) @ rot @ Matrix.Translation(-p) @ m
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        if bevel > 0:
            edges = list({e for v in verts for e in v.link_edges})
            res = bmesh.ops.bevel(self.bm, geom=edges + verts, offset=bevel, segments=1, affect="EDGES", profile=0.5)
            verts = list({v for f in res["faces"] for v in f.verts} | {v for v in verts if v.is_valid})
        return self._mat(self._faces_of([v for v in verts if v.is_valid]), mat)

    def bar(self, p0, p1, w, mat, d=None):
        """A square beam from p0 to p1, w wide (and d deep)."""
        p0, p1 = Vector(p0), Vector(p1)
        v = p1 - p0
        verts = bmesh.ops.create_cube(self.bm, size=1.0)["verts"]
        rot = Vector((0, 0, 1)).rotation_difference(v.normalized()).to_matrix().to_4x4()
        m = Matrix.Translation((p0 + p1) / 2) @ rot @ Matrix.Diagonal((w, d or w, v.length, 1.0))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self._mat(self._faces_of(verts), mat)

    def cyl(self, p0, p1, r, segs, mat, r1=None):
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        verts = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segs,
                                      radius1=r, radius2=r if r1 is None else r1, depth=d.length)["verts"]
        rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation((p0 + p1) / 2) @ rot, verts=verts)
        return self._mat(self._faces_of(verts), mat)

    def prism(self, pts_xz, y0, y1, mat):
        """A 2D outline in the XZ plane extruded from y0 to y1 (front at y0)."""
        front = [self.bm.verts.new((x, y0, z)) for x, z in pts_xz]
        back = [self.bm.verts.new((x, y1, z)) for x, z in pts_xz]
        faces = [self.bm.faces.new(front), self.bm.faces.new(list(reversed(back)))]
        n = len(pts_xz)
        for i in range(n):
            j = (i + 1) % n
            faces.append(self.bm.faces.new((front[i], back[i], back[j], front[j])))
        return self._mat(faces, mat)

    def poly_prism(self, pts_xy, z0, z1, mat):
        """A 2D outline in the XY plane (top view) extruded from z0 up to z1."""
        lo = [self.bm.verts.new((x, y, z0)) for x, y in pts_xy]
        hi = [self.bm.verts.new((x, y, z1)) for x, y in pts_xy]
        faces = [self.bm.faces.new(list(reversed(lo))), self.bm.faces.new(hi)]
        n = len(pts_xy)
        for i in range(n):
            j = (i + 1) % n
            faces.append(self.bm.faces.new((lo[i], lo[j], hi[j], hi[i])))
        return self._mat(faces, mat)

    def stripes(self, x0, x1, z0, z1, y, mat_a="hazard_yellow", w=0.12, period=0.26, slant=0.12):
        """Diagonal hazard stripes on a front face (at depth y, facing -Y)."""
        u = x0 - slant - w
        while u < x1:
            pts = [(max(x0, min(x1, a)), b) for a, b in
                   ((u, z0), (u + w, z0), (u + w + slant, z1), (u + slant, z1))]
            if pts[1][0] - pts[0][0] > 0.005 or pts[2][0] - pts[3][0] > 0.005:
                verts = [self.bm.verts.new((a, y, b)) for a, b in pts]
                f = self.bm.faces.new(verts)
                f.normal_update()
                self._mat([f], mat_a)
            u += period

    def ring(self, center, r_out, r_in, segs, y0, y1, mat, axis="y"):
        """A flat ring (washer) facing -Y (axis y) or up (axis z)."""
        cx, cy, cz = center
        for i in range(segs):
            a0 = 2 * math.pi * i / segs
            a1 = 2 * math.pi * (i + 1) / segs
            if axis == "y":
                pts = [(cx + math.cos(a0) * r_out, cz + math.sin(a0) * r_out),
                       (cx + math.cos(a1) * r_out, cz + math.sin(a1) * r_out),
                       (cx + math.cos(a1) * r_in, cz + math.sin(a1) * r_in),
                       (cx + math.cos(a0) * r_in, cz + math.sin(a0) * r_in)]
                self.prism(pts[::-1], y0, y1, mat)
            else:
                pts = [(cx + math.cos(a0) * r_out, cy + math.sin(a0) * r_out),
                       (cx + math.cos(a1) * r_out, cy + math.sin(a1) * r_out),
                       (cx + math.cos(a1) * r_in, cy + math.sin(a1) * r_in),
                       (cx + math.cos(a0) * r_in, cy + math.sin(a0) * r_in)]
                self.poly_prism(pts, y0, y1, mat)

    def tri_logo(self, center, size, y0, y1, mat, axis="y"):
        """The corporation's mark: a ring with a triangle outline inside."""
        self.ring(center, size, size * 0.82, 16, y0, y1, mat, axis)
        cx, cy, cz = center
        r_o, r_i = size * 0.68, size * 0.42
        for k in range(3):
            a0 = math.pi / 2 + 2 * math.pi * k / 3
            a1 = math.pi / 2 + 2 * math.pi * (k + 1) / 3
            o0 = (math.cos(a0) * r_o, math.sin(a0) * r_o)
            o1 = (math.cos(a1) * r_o, math.sin(a1) * r_o)
            i0 = (math.cos(a0) * r_i, math.sin(a0) * r_i)
            i1 = (math.cos(a1) * r_i, math.sin(a1) * r_i)
            quad = [o0, o1, i1, i0]
            if axis == "y":
                self.prism([(cx + p[0], cz + p[1]) for p in quad][::-1], y0, y1, mat)
            else:
                self.poly_prism([(cx + p[0], cy + p[1]) for p in quad], y0, y1, mat)

    def jitter(self, amount, seed):
        rng = random.Random(seed)
        for v in self.bm.verts:
            v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * amount

    def to_object(self, name, mats):
        bmesh.ops.recalc_face_normals(self.bm, faces=list(self.bm.faces))
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


# =====================================================================================
# Barrier kit (misc/barriers.jpg)
# =====================================================================================

PYLON_H = 3.0


def build_pylon(b):
    """White post with an orange band facing the camera, chamfered top, a grey
    flared base with hazard stripes, and a cyan emitter strip on the inner
    side (+X; the game mirrors it for the left barrier)."""
    b.box((-0.38, 0.38), (-0.38, 0.38), (0.0, 0.12), "grey_dark")
    b.prism([(-0.36, 0.12), (0.36, 0.12), (0.3, 0.62), (-0.3, 0.62)], -0.36, 0.36, "grey")  # flared base
    b.stripes(-0.29, 0.29, 0.16, 0.58, -0.365, w=0.09, period=0.2, slant=0.1)
    b.box((-0.3, 0.3), (-0.3, 0.3), (0.62, PYLON_H - 0.3), "white", bevel=0.04)
    b.box((-0.18, 0.18), (-0.315, -0.29), (0.8, PYLON_H - 0.55), "orange")  # front band
    b.box((-0.315, -0.29), (-0.18, 0.18), (0.8, PYLON_H - 0.55), "orange")  # outer band
    b.box((0.29, 0.32), (-0.08, 0.08), (0.75, PYLON_H - 0.45), "cyan")  # emitter strip (inner side)
    b.poly_prism([(-0.3, -0.3), (0.3, -0.3), (0.3, 0.3), (-0.3, 0.3)], PYLON_H - 0.3, PYLON_H - 0.22, "white")
    b.cyl((0, 0, PYLON_H - 0.22), (0, 0, PYLON_H), 0.3, 4, "white", r1=0.1)  # chamfered cap
    b.box((0.2, 0.31), (-0.05, 0.05), (PYLON_H - 0.42, PYLON_H - 0.3), "cyan")


def build_plate(b):
    b.box((-0.48, 0.48), (-0.48, 0.48), (0.0, 0.05), "grey")
    b.box((-0.38, 0.38), (-0.38, 0.38), (0.05, 0.06), "grey_dark")


def build_arrow(b):
    """A green chevron arrow pointing +X, standing up, facing -Y."""
    pts = [(-0.3, 0.12), (0.05, 0.12), (0.05, 0.26), (0.32, 0.0), (0.05, -0.26), (0.05, -0.12), (-0.3, -0.12)]
    b.prism([(x, z + 0.3) for x, z in pts][::-1], -0.02, 0.02, "green")


# =====================================================================================
# Rooftop kit
# =====================================================================================

def build_ac(b):
    b.box((-0.75, 0.75), (-0.5, 0.5), (0.0, 0.08), "steel_dark")
    b.box((-0.7, 0.7), (-0.45, 0.45), (0.08, 1.0), "grey", bevel=0.03)
    for x in (-0.33, 0.33):  # two fans on the front
        b.cyl((x, -0.47, 0.54), (x, -0.44, 0.54), 0.27, 10, "steel_dark")
        b.cyl((x, -0.49, 0.54), (x, -0.47, 0.54), 0.06, 6, "grey")
        for k in range(3):
            a = k * math.pi / 3
            b.bar((x - math.cos(a) * 0.24, -0.48, 0.54 - math.sin(a) * 0.24),
                  (x + math.cos(a) * 0.24, -0.48, 0.54 + math.sin(a) * 0.24), 0.05, "grey", d=0.01)
    for i in range(5):  # side grille
        b.box((0.7, 0.72), (-0.35 + i * 0.16, -0.29 + i * 0.16), (0.2, 0.85), "steel_dark")
    b.box((0.15, 0.5), (-0.2, 0.2), (1.0, 1.06), "steel")  # top panel


def build_water_tower(b):
    h_legs = 3.2
    for sx in (-1, 1):
        for sy in (-1, 1):
            b.bar((sx * 1.0, sy * 0.8, 0), (sx * 0.85, sy * 0.68, h_legs), 0.14, "rust_dark")
    for sy in (-1, 1):  # X bracing front and back
        b.bar((-0.95, sy * 0.76, 0.2), (0.9, sy * 0.72, h_legs - 0.3), 0.07, "rust_dark")
        b.bar((0.95, sy * 0.76, 0.2), (-0.9, sy * 0.72, h_legs - 0.3), 0.07, "rust_dark")
    b.box((-1.25, 1.25), (-1.05, 1.05), (h_legs, h_legs + 0.25), "rust")  # deck
    b.cyl((0, 0, h_legs + 0.25), (0, 0, h_legs + 2.6), 1.15, 8, "rust")  # tank
    for z in (h_legs + 0.9, h_legs + 1.9):
        b.cyl((0, 0, z), (0, 0, z + 0.08), 1.18, 8, "rust_dark")  # hoops
    b.cyl((0, 0, h_legs + 2.6), (0, 0, h_legs + 3.5), 1.3, 8, "rust_dark", r1=0.08)  # roof
    b.tri_logo((0, -1.12, h_legs + 1.4), 0.42, -1.16, -1.1, "white")


def build_antenna(b):
    b.box((-0.25, 0.25), (-0.25, 0.25), (0, 0.15), "steel_dark")
    b.cyl((0, 0, 0.15), (0, 0, 5.0), 0.07, 6, "steel_dark")
    for z, w in ((4.6, 1.3), (4.0, 1.0), (3.4, 0.8)):
        b.bar((-w / 2, 0, z), (w / 2, 0, z), 0.06, "steel_dark")
        for x in (-w / 2, w / 2):
            b.bar((x, 0, z), (x, 0, z + 0.3), 0.04, "steel_dark")
    for (x, z, r, tilt) in ((-0.35, 2.6, 0.5, -30), (0.38, 1.9, 0.62, 25)):  # dishes
        rot = Matrix.Rotation(math.radians(tilt), 4, "Z") @ Matrix.Rotation(math.radians(70), 4, "X")
        bb = Builder()
        bb.cyl((0, 0, 0), (0, 0, 0.12), r, 10, "rust", r1=r * 0.25)
        bb.cyl((0, 0, 0.12), (0, 0, 0.45), 0.03, 4, "steel_dark")
        bmesh.ops.transform(bb.bm, matrix=Matrix.Translation((x, -0.1, z)) @ rot, verts=list(bb.bm.verts))
        merge(b, bb)


def build_shed(b):
    b.box((-1.0, 1.0), (-0.8, 0.8), (0, 2.0), "grey")
    b.prism([(-1.1, 2.0), (1.1, 2.0), (0.0, 2.6)], -0.9, 0.9, "steel")  # gable roof
    b.box((0.15, 0.85), (-0.82, -0.8), (0.0, 1.75), "steel_dark")  # door
    b.box((0.25, 0.75), (-0.835, -0.82), (1.3, 1.6), "black")      # door vent
    for x in (-0.9, -0.6, -0.3):
        b.box((x, x + 0.03), (-0.82, -0.8), (0.1, 1.9), "grey_dark")  # siding seams


def build_skylight(b):
    b.box((-0.85, 0.85), (-0.65, 0.65), (0, 0.2), "steel_dark")
    b.poly_prism([(-0.8, -0.6), (0.8, -0.6), (0.8, 0.6), (-0.8, 0.6)], 0.2, 0.24, "steel_dark")
    pts = [(-0.75, 0.24), (0.75, 0.24), (0.45, 0.62), (-0.45, 0.62)]
    b.prism(pts, -0.55, 0.55, "glass")
    b.bar((0, -0.56, 0.24), (0, -0.56, 0.62), 0.04, "steel_dark")
    b.bar((-0.45, -0.3, 0.62), (0.45, -0.3, 0.62), 0.04, "steel_dark")


def build_billboard(b):
    for x in (-1.6, 1.6):
        b.bar((x, 0.2, 0), (x, 0.2, 2.2), 0.14, "steel_dark")
        b.bar((x, 0.2, 0.3), (x, 0.9, 0.0), 0.08, "steel_dark")
    b.box((-2.6, 2.6), (0.05, 0.25), (2.0, 4.8), "steel_dark")  # frame
    b.box((-2.5, 2.5), (0.0, 0.05), (2.1, 4.7), "panel")
    b.prism([(0.2, 2.1), (2.5, 2.1), (2.5, 4.7), (1.1, 4.7)][::-1], -0.01, 0.0, "orange")  # orange wedge
    b.tri_logo((-1.15, -0.02, 3.4), 0.85, -0.03, -0.01, "logo")
    for i in range(3):
        b.box((0.7 + i * 0.5, 1.05 + i * 0.5), (-0.03, -0.01), (2.6, 2.75), "panel")  # text dashes
    for x in (-2.0, 0.0, 2.0):  # lamps on top
        b.bar((x, 0.1, 4.8), (x, -0.3, 5.1), 0.05, "steel_dark")
        b.box((x - 0.12, x + 0.12), (-0.42, -0.25), (5.0, 5.12), "lamp")


def build_neon(b, symbol):
    b.box((-0.55, 0.55), (-0.06, 0.06), (0.0, 1.5), "steel_dark")
    b.box((-0.48, 0.48), (-0.07, -0.06), (0.07, 1.43), "black")
    b.bar((-0.45, 0.0, -1.3), (-0.45, 0.0, 0.0), 0.06, "steel_dark")
    b.bar((0.45, 0.0, -1.3), (0.45, 0.0, 0.0), 0.06, "steel_dark")
    if symbol == "bolt":
        pts = [(0.12, 1.32), (-0.22, 0.7), (0.0, 0.7), (-0.14, 0.18), (0.24, 0.86), (0.02, 0.86), (0.18, 1.32)]
        b.prism(pts[::-1], -0.1, -0.07, "neon_yellow")
        b.ring((0, 0, 0.75), 0.45, 0.41, 4, -0.1, -0.07, "neon_pink")
    else:  # eye
        for k in range(12):
            a0 = math.pi * k / 12
            a1 = math.pi * (k + 1) / 12
            for sgn in (1, -1):
                p0 = (math.cos(a0) * 0.4, 0.75 + sgn * math.sin(a0) * 0.22)
                p1 = (math.cos(a1) * 0.4, 0.75 + sgn * math.sin(a1) * 0.22)
                b.bar((p0[0], -0.09, p0[1]), (p1[0], -0.09, p1[1]), 0.035, "neon_pink", d=0.03)
        b.ring((0, 0, 0.75), 0.15, 0.08, 10, -0.1, -0.07, "neon_cyan")


def build_catwalk(b, length=4.0):
    """A grate walkway (top at z 0) with a railing along the back, 1.4 deep."""
    half = length / 2
    b.box((-half, half), (-0.7, 0.7), (-0.08, 0.0), "rust_dark")
    for i in range(int(length / 0.4)):  # grate bars
        x = -half + 0.2 + i * 0.4
        b.box((x - 0.02, x + 0.02), (-0.7, 0.7), (0.0, 0.012), "steel_dark")
    for x in [-half + 0.1 + k * (length - 0.2) / max(1, round(length / 1.4)) for k in range(int(round(length / 1.4)) + 1)]:
        b.bar((x, 0.62, 0.0), (x, 0.62, 1.0), 0.05, "rust_dark")
    b.bar((-half + 0.05, 0.62, 1.0), (half - 0.05, 0.62, 1.0), 0.05, "rust_dark")
    b.bar((-half + 0.05, 0.62, 0.5), (half - 0.05, 0.62, 0.5), 0.035, "rust_dark")
    for x in (-half + 0.5, half - 0.5):  # brackets under
        b.bar((x, 0.0, -0.08), (x, 0.55, -0.7), 0.06, "rust_dark")


def build_vent(b):
    b.box((-0.45, 0.45), (-0.3, 0.3), (0, 0.35), "grey", bevel=0.02)
    for i in range(4):
        b.box((-0.35, 0.35), (-0.31, -0.29), (0.07 + i * 0.07, 0.1 + i * 0.07), "steel_dark")


def build_rubble(b, seed=3):
    rng = random.Random(seed)
    for k in range(5):
        r = rng.uniform(0.12, 0.3)
        x = rng.uniform(-0.8, 0.8)
        bb = Builder()
        bmesh.ops.create_icosphere(bb.bm, subdivisions=1, radius=r)
        bb._mat(list(bb.bm.faces), "concrete" if k % 2 else "concrete_dark")
        bb.jitter(r * 0.25, seed + k)
        bmesh.ops.transform(bb.bm, matrix=Matrix.Translation((x, rng.uniform(-0.3, 0.3), r * 0.6)) @
                            Matrix.Diagonal((1.0, 1.0, 0.7, 1.0)), verts=list(bb.bm.verts))
        merge(b, bb)


def merge(b, other):
    """Appends `other`'s bmesh into `b` (keeping material indices)."""
    me = bpy.data.meshes.new("tmp")
    other.bm.to_mesh(me)
    other.bm.free()
    b.bm.from_mesh(me)
    bpy.data.meshes.remove(me)


# =====================================================================================
# Docks kit
# =====================================================================================

def build_container(b, mat, open_doors=False):
    L, W, H = 6.0, 2.4, 2.6
    b.box((-L / 2, L / 2), (-W / 2, W / 2), (0, H), mat)
    for i in range(int(L / 0.3)):  # corrugation ribs on front and back
        x = -L / 2 + 0.25 + i * 0.3
        for y in (-W / 2 - 0.03, W / 2):
            b.box((x, x + 0.1), (y, y + 0.03), (0.15, H - 0.15), mat)
    for x in (-L / 2, L / 2 - 0.12):  # corner posts
        for y in (-W / 2 - 0.04, W / 2 - 0.08):
            b.box((x, x + 0.12), (y, y + 0.12), (0, H), "rust_dark")
    for z in (0.0, H - 0.12):
        b.box((-L / 2, L / 2), (-W / 2 - 0.035, -W / 2 + 0.01), (z, z + 0.12), "rust_dark")
    b.box((-L / 2 + 0.6, -L / 2 + 1.2), (-W / 2 - 0.06, -W / 2 - 0.03), (H - 0.3, H - 0.2), "rust")  # rust streaks
    b.box((L / 2 - 1.8, L / 2 - 1.1), (-W / 2 - 0.06, -W / 2 - 0.03), (0.2, 0.5), "rust")
    if open_doors:
        b.box((L / 2 - 0.02, L / 2), (-W / 2 + 0.1, W / 2 - 0.1), (0.1, H - 0.1), "black")
        for sgn in (-1, 1):  # doors swung out toward the camera
            y0 = sgn * (W / 2 - 0.05)
            b.box((L / 2, L / 2 + 0.05), (min(y0, y0 - sgn * 1.1), max(y0, y0 - sgn * 1.1)), (0.08, H - 0.08), mat,
                  rot=Matrix.Rotation(math.radians(sgn * 70), 4, "Z"), pivot=(L / 2, y0, 0))


def build_crate(b, mat="wood", trim="wood_dark", s=1.0):
    b.box((-0.5 * s, 0.5 * s), (-0.5 * s, 0.5 * s), (0, s), mat)
    for (x0, x1, z0, z1) in ((-0.5, -0.42, 0, 1), (0.42, 0.5, 0, 1), (-0.5, 0.5, 0, 0.08), (-0.5, 0.5, 0.92, 1)):
        b.box((x0 * s, x1 * s), (-0.52 * s, -0.5 * s), (z0 * s, z1 * s), trim)
    b.bar((-0.42 * s, -0.51 * s, 0.08 * s), (0.42 * s, -0.51 * s, 0.92 * s), 0.08 * s, trim, d=0.02 * s)


def build_bollard(b):
    b.box((-0.4, 0.4), (-0.4, 0.4), (0, 0.08), "steel_dark")
    b.cyl((0, 0, 0.08), (0, 0, 0.55), 0.18, 8, "black")
    b.cyl((0, 0, 0.55), (0, 0, 0.75), 0.28, 8, "black", r1=0.22)
    for k in range(3):  # rope coil on the ground
        b.ring((0.0, 0.0, 0.08 + k * 0.05), 0.42 - k * 0.04, 0.36 - k * 0.04, 12, 0.08 + k * 0.05, 0.13 + k * 0.05,
               "rope", axis="z")


def build_lamp_post(b):
    b.box((-0.25, 0.25), (-0.25, 0.25), (0, 0.15), "grey_dark")
    b.cyl((0, 0, 0.15), (0, 0, 6.0), 0.08, 6, "white")
    b.cyl((0, 0, 0.6), (0, 0, 0.9), 0.1, 6, "orange")
    b.bar((0, 0, 5.6), (0.9, 0, 6.2), 0.08, "white")
    b.bar((0, 0, 5.2), (0.5, 0, 5.75), 0.06, "rust")
    b.box((0.7, 1.4), (-0.2, 0.2), (6.05, 6.3), "white")
    b.box((0.75, 1.35), (-0.16, 0.16), (6.0, 6.05), "lamp")


def build_crane(b):
    """A ship-to-shore gantry crane silhouette, ~22 m tall (background)."""
    for x in (-4.0, 4.0):
        for y in (-3.0, 3.0):
            b.bar((x, y, 0), (x * 0.8, y * 0.8, 15.0), 0.6, "steel")
    for y in (-2.4, 2.4):
        b.bar((-3.2, y, 15.0), (3.2, y, 15.0), 0.6, "steel")
        b.bar((-4.0, y * 1.25, 1.0), (3.2, y, 14.0), 0.35, "steel")
    b.box((-14.0, 18.0), (-1.2, 1.2), (15.0, 16.2), "orange")  # boom
    b.box((-2.0, 2.0), (-2.6, 2.6), (16.2, 17.2), "steel")
    for x in (-3.0, 3.0):
        b.bar((x, 0, 16.2), (0.0, 0, 22.0), 0.4, "steel")
        b.bar((0.0, 0, 22.0), (x * 4.5, 0, 16.2), 0.25, "steel_dark")
    b.box((-1.0, 1.0), (-1.4, 1.4), (13.6, 15.0), "grey")  # cab


def build_warehouse(b):
    """A long shed with a curved roof and a roll-up door, front at -Y."""
    W, D, H = 14.0, 8.0, 6.0
    b.box((-W / 2, W / 2), (-D / 2, D / 2), (0, H), "concrete")
    arc = [(-W / 2 - 0.2, H)] + [(-W / 2 + W * (k / 8), H + 2.0 * math.sin(math.pi * k / 8)) for k in range(9)] + \
        [(W / 2 + 0.2, H)]
    b.prism(arc[::-1], -D / 2 - 0.2, D / 2, "steel_dark")
    b.box((-2.0, 2.0), (-D / 2 - 0.05, -D / 2), (0, 3.8), "steel")  # door
    for z in range(1, 12):
        b.box((-2.0, 2.0), (-D / 2 - 0.08, -D / 2 - 0.05), (z * 0.32, z * 0.32 + 0.04), "steel_dark")
    b.box((-2.3, 2.3), (-D / 2 - 0.1, -D / 2), (3.8, 4.1), "concrete_dark")
    b.box((-W / 2 + 0.8, -W / 2 + 2.6), (-D / 2 - 0.06, -D / 2), (0.4, 1.6), "neon_pink")  # graffiti band
    b.box((W / 2 - 3.6, W / 2 - 0.8), (-D / 2 - 0.06, -D / 2), (0.5, 1.4), "box_green")
    b.box((2.6, 3.0), (-D / 2 - 0.3, -D / 2), (4.4, 4.6), "lamp")


def build_rocks(b, seed=7):
    rng = random.Random(seed)
    for k in range(7):
        r = rng.uniform(0.35, 0.9)
        bb = Builder()
        bmesh.ops.create_icosphere(bb.bm, subdivisions=1, radius=r)
        bb._mat(list(bb.bm.faces), "concrete" if k % 3 else "concrete_dark")
        bb.jitter(r * 0.22, seed * 11 + k)
        bmesh.ops.transform(bb.bm, matrix=Matrix.Translation((rng.uniform(-1.6, 1.6), rng.uniform(-0.6, 0.6), r * 0.55))
                            @ Matrix.Diagonal((1.2, 1.0, 0.75, 1.0)), verts=list(bb.bm.verts))
        merge(b, bb)


# =====================================================================================
# Boss kit (arenas/boss arena.jpg)
# =====================================================================================

def build_boss_platform(b, width=18.0):
    """The floating octagonal stage: white top with orange corner inlays and a
    center logo, grey chamfered sides with an orange front band, and a dark
    pod hanging under it. Top at z 0 (the floor surface), 2 m deep in Y."""
    hw = width / 2
    top = [(-hw + 1.0, -1.2), (hw - 1.0, -1.2), (hw, -0.4), (hw, 0.4), (hw - 1.0, 1.2), (-hw + 1.0, 1.2),
           (-hw, 0.4), (-hw, -0.4)]
    b.poly_prism(top, -0.25, 0.0, "panel")
    mid = [(x * 1.0, y * 1.0) for x, y in top]
    b.poly_prism(mid, -0.9, -0.25, "grey")
    low = [(x * 0.82, y * 0.85) for x, y in top]
    b.poly_prism(low, -1.6, -0.9, "grey_dark")
    for sgn in (-1, 1):  # orange corner inlays on the top
        b.poly_prism([(sgn * (hw - 3.2), -0.9), (sgn * (hw - 1.1), -0.9), (sgn * (hw - 0.6), 0.2),
                      (sgn * (hw - 2.7), 0.2)][::sgn], 0.0, 0.012, "orange")
    b.box((-2.2, 2.2), (-1.26, -1.2), (-0.9, -0.3), "orange")  # front band
    b.box((-hw + 2.5, -hw + 4.5), (-1.25, -1.2), (-0.7, -0.4), "steel_dark")
    b.box((hw - 4.5, hw - 2.5), (-1.25, -1.2), (-0.7, -0.4), "steel_dark")
    b.tri_logo((0.0, 0.0, 0.0), 1.1, 0.0, 0.014, "logo", axis="z")
    b.box((-2.4, 2.4), (-1.0, 1.0), (-2.4, -1.6), "steel_dark")  # under pod
    b.poly_prism([(-1.2, -0.7), (1.2, -0.7), (1.2, 0.7), (-1.2, 0.7)], -3.0, -2.4, "black")
    for x in (-hw + 3.0, hw - 3.0):
        b.box((x - 0.8, x + 0.8), (-0.7, 0.7), (-2.1, -1.6), "steel_dark")


def build_tower(b):
    """The corporate tower the stage hangs off: 12 m wide, 70 m tall, grey
    panels with orange bands, top crown (background, behind the stage)."""
    b.box((-6.0, 6.0), (-4.0, 4.0), (-60.0, 10.0), "tower")
    for z in (-12.0, -3.0, 9.0):
        b.box((-6.1, 6.1), (-4.1, 4.0), (z, z + 0.4), "tower_dark")
    b.box((1.8, 4.2), (-4.15, -4.0), (-40.0, 8.0), "tower_orange")  # vertical orange stripe
    for x in (-4.6, -2.0):
        b.box((x, x + 2.2), (-4.12, -4.0), (-40.0, 8.0), "tower_dark")
    b.box((-6.8, 6.8), (-4.6, 4.6), (10.0, 14.0), "tower_dark")  # crown band
    for i, x in enumerate((-6.0, -2.0, 2.0)):
        b.box((x + 0.2, x + 3.8), (-4.7, -4.6), (10.5, 13.5), "tower_orange")
    b.box((-4.0, 4.0), (-3.0, 3.0), (14.0, 22.0), "tower")


def build_speakers(b):
    for i in range(3):
        x = (i - 1) * 0.9
        b.box((x - 0.42, x + 0.42), (-0.4, 0.4), (0, 1.3), "black")
        for z in (0.35, 0.95):
            b.cyl((x, -0.41, z), (x, -0.43, z), 0.28, 10, "steel_dark")
            b.cyl((x, -0.44, z), (x, -0.46, z), 0.1, 8, "grey")


def build_searchlight(b):
    b.box((-0.5, 0.5), (-0.5, 0.5), (0, 0.3), "steel_dark")
    b.bar((-0.4, 0, 0.3), (-0.4, 0, 1.1), 0.1, "steel_dark")
    b.bar((0.4, 0, 0.3), (0.4, 0, 1.1), 0.1, "steel_dark")
    b.cyl((0, -0.4, 1.0), (0, 0.5, 1.0), 0.35, 10, "grey")
    b.cyl((0, -0.42, 1.0), (0, -0.45, 1.0), 0.3, 10, "lamp")


# =====================================================================================

KITS = {
    "barrier": [("Pylon", build_pylon), ("Plate", build_plate), ("Arrow", build_arrow)],
    "rooftop": [("AC", build_ac), ("WaterTower", build_water_tower), ("Antenna", build_antenna),
                ("Shed", build_shed), ("Skylight", build_skylight), ("Billboard", build_billboard),
                ("NeonBolt", lambda b: build_neon(b, "bolt")), ("NeonEye", lambda b: build_neon(b, "eye")),
                ("Catwalk", build_catwalk), ("Vent", build_vent), ("Rubble", build_rubble)],
    "docks": [("ContainerBlue", lambda b: build_container(b, "box_blue")),
              ("ContainerRust", lambda b: build_container(b, "box_red")),
              ("ContainerGreen", lambda b: build_container(b, "box_green")),
              ("ContainerOpen", lambda b: build_container(b, "box_blue", True)),
              ("Crate", build_crate), ("CrateSteel", lambda b: build_crate(b, "steel", "steel_dark")),
              ("Bollard", build_bollard), ("LampPost", build_lamp_post), ("Crane", build_crane),
              ("Warehouse", build_warehouse), ("Rocks", build_rocks), ("Catwalk", build_catwalk)],
    "boss": [("BossPlatform", build_boss_platform), ("Tower", build_tower), ("Speakers", build_speakers),
             ("Searchlight", build_searchlight), ("Billboard", build_billboard)],
}


def setup_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system, sc.unit_settings.scale_length = "METRIC", 1.0


def render_preview(out_dir, kit, objs):
    """All of a kit's objects in a row (moved for the shot only), one image."""
    os.makedirs(out_dir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_object_outline, sh.object_outline_color = True, (0, 0, 0)
    sc.render.resolution_x, sc.render.resolution_y = 1600, 700
    x = 0.0
    spans = []
    for o in objs:
        bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
        w = max(v.x for v in bb) - min(v.x for v in bb)
        spans.append((o, x + w / 2 - (max(v.x for v in bb) + min(v.x for v in bb)) / 2, w))
        x += w + 0.8
    tall = max(max((o.matrix_world @ Vector(c)).z for c in o.bound_box) for o in objs)
    low = min(min((o.matrix_world @ Vector(c)).z for c in o.bound_box) for o in objs)
    for o, ox, _ in spans:
        o.location.x = ox
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = max(x, (tall - low) * 1600 / 700) * 1.05
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = Vector((x / 2 - 0.4, 0, (tall + low) / 2))
    cam.location = target + Vector((0, -60, 25))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(out_dir, "kit_%s.png" % kit)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    for o, _, _ in spans:
        o.location.x = 0.0


def export(out):
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=False, export_yup=True,
                              export_apply=True, export_animations=False, export_cameras=False,
                              export_lights=False)
    print("Exported", out)


def build_kit(kit, opts):
    setup_scene()
    mats = make_materials()
    objs = []
    tris = 0
    for name, fn in KITS[kit]:
        b = Builder()
        fn(b)
        ob = b.to_object(name, mats)
        tris += sum(len(f.vertices) - 2 for f in ob.data.polygons)
        objs.append(ob)
    print("%s: %d objects, %d triangles" % (kit, len(objs), tris))
    if opts["preview"]:
        render_preview(opts["preview"], kit, objs)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(REPO, "assets", "blender", "props_%s.blend" % kit))
    if opts["export"]:
        export(os.path.join(REPO, "assets", "models", "props_%s.glb" % kit))


def main():
    opts = parse_args()
    for kit in KITS:
        if opts["only"] in (None, kit):
            build_kit(kit, opts)


main()
