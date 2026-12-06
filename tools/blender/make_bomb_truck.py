"""Build the bomb truck prop: assets/blender/bomb_truck.blend (+ .glb).

    blender --background --factory-startup --python tools/blender/make_bomb_truck.py -- \
        [--preview DIR] [--export]

From assets/concepts/bomb/bomb.jpg: a white box truck ("UNIT 08", "BOOM"
graffiti) with an orange lower body, a hazard stripe, a roof beacon, and
side doors that open on a cargo of charges wired to a timer screen. Flat
colors and faceted shapes (docs/STYLE.md); the outline and toon shading are
added in Godot.

Separate objects, so run/bomb_prop.gd can animate the states on the sheet
(parked, armed, last seconds, wrecked):
  Body       everything that doesn't move
  DoorRear   left side door, origin on its hinge (Blender Z axis)
  DoorFront  right side door, origin on its hinge
  Cargo      crates, wires and the timer screen inside the box
  Beacon     the roof light (blinks)
  Wreck      the burnt-out truck, shown after the blast

Facing +X (cab at +X), wheels on the ground at Z 0, the camera side is -Y
(glTF turns it into Godot +Z). Re-running overwrites the files.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BLEND = os.path.join(REPO, "assets", "blender", "bomb_truck.blend")
GLB = os.path.join(REPO, "assets", "models", "bomb_truck.glb")

COLORS = {
    "truck_white": "#E4E2DC",
    "truck_rear": "#C7C6D2",
    "truck_orange": "#E07F2A",
    "hazard_yellow": "#F2C230",
    "hazard_black": "#1E1E22",
    "truck_dark": "#3A3B3F",
    "tire": "#242427",
    "rim": "#9A9C9E",
    "glass": "#2E3C48",
    "grille": "#B5B7B5",
    "headlight": "#F4EFD8",
    "taillight": "#C8322A",
    "beacon": "#FF3B2B",
    "interior": "#4F4C48",
    "door_inner": "#B9B6AE",
    "crate": "#D98A3C",
    "strap": "#7A4E28",
    "wire_red": "#C0302A",
    "wire_dark": "#2A2A2E",
    "screen": "#0E1210",
    "graffiti": "#2E2E33",
    "char": "#2B2927",
    "char_light": "#4D4844",
    "char_dark": "#161517",
    "char_orange": "#4A3122",
    "char_stripe": "#5A4E2E",
    "ember": "#FF7A2A",
}
EMISSIVE = {"headlight": 0.3, "beacon": 2.0, "ember": 3.0}
MAT_NAMES = list(COLORS.keys())

# Burnt palette for the wreck: same geometry builders, swapped colors.
CHARRED = {
    "truck_white": "char_light", "truck_rear": "char", "truck_orange": "char_orange",
    "hazard_yellow": "char_stripe", "hazard_black": "char_dark", "truck_dark": "char_dark",
    "tire": "char_dark", "rim": "char", "glass": "char_dark", "grille": "char",
    "headlight": "char_dark", "taillight": "char_dark", "interior": "char_dark",
    "door_inner": "char", "graffiti": "char_dark",
}

# Layout (meters). Box behind the cab; the side opening sits in the box's middle.
W = 0.95                     # half width of the box and skirt
BOX_X = (-2.6, 0.75)
CAB_X = (0.75, 2.35)
SKIRT_Z = (0.65, 1.2)
STRIPE_Z = (1.2, 1.42)
BOX_TOP = 2.65
OPEN_X = (-1.975, 0.125)     # side opening; one door hinged at each end
OPEN_Z = (1.45, 2.55)
DOOR_T = 0.05
WHEEL_R = 0.45
WHEELS = [(-1.65, 0.8), (-1.65, -0.8), (1.55, 0.8), (1.55, -0.8)]


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"preview": None, "export": False}
    for i, a in enumerate(argv):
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


def clip_x(poly, x0, x1):
    """Clip a 2D polygon (list of (u, v)) to x0 <= u <= x1."""
    def clip(pts, keep, cross):
        out = []
        for i, p in enumerate(pts):
            q = pts[i - 1]
            if keep(p):
                if not keep(q):
                    out.append(cross(q, p))
                out.append(p)
            elif keep(q):
                out.append(cross(q, p))
        return out

    def at(xc):
        return lambda a, b: (xc, a[1] + (b[1] - a[1]) * (xc - a[0]) / (b[0] - a[0]))
    poly = clip(poly, lambda p: p[0] >= x0, at(x0))
    if poly:
        poly = clip(poly, lambda p: p[0] <= x1, at(x1))
    return poly


class Builder:
    """One bmesh per object; every face tagged with a material (through a
    palette, so the wreck can reuse the builders with burnt colors)."""

    def __init__(self, palette=None):
        self.bm = bmesh.new()
        self.pal = palette or {}

    def _mat(self, faces, mat):
        idx = MAT_NAMES.index(self.pal.get(mat, mat))
        for f in faces:
            f.material_index = idx
            f.smooth = False
        return faces

    def _faces_of(self, verts):
        return list({f for v in verts for f in v.link_faces})

    def box(self, x, y, z, mat, rot=None, pivot=None):
        """Axis ranges x, y, z = (min, max); optional rotation about `pivot`."""
        c = Vector(((x[0] + x[1]) / 2, (y[0] + y[1]) / 2, (z[0] + z[1]) / 2))
        size = (x[1] - x[0], y[1] - y[0], z[1] - z[0])
        verts = bmesh.ops.create_cube(self.bm, size=1.0)["verts"]
        m = Matrix.Translation(c) @ Matrix.Diagonal((*size, 1.0))
        if rot is not None:
            p = Vector(pivot if pivot is not None else c)
            m = Matrix.Translation(p) @ rot @ Matrix.Translation(-p) @ m
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        return self._mat(self._faces_of(verts), mat)

    def prism(self, pts_xz, y0, y1, mat):
        """A 2D outline in the XZ plane (counterclockwise seen from -Y),
        extruded from y0 to y1."""
        front = [self.bm.verts.new((x, y0, z)) for x, z in pts_xz]
        back = [self.bm.verts.new((x, y1, z)) for x, z in pts_xz]
        faces = [self.bm.faces.new(front), self.bm.faces.new(list(reversed(back)))]
        n = len(pts_xz)
        for i in range(n):
            j = (i + 1) % n
            faces.append(self.bm.faces.new((front[i], back[i], back[j], front[j])))
        return self._mat(faces, mat)

    def prism_yz(self, pts_yz, x0, x1, mat):
        """A 2D outline in the YZ plane extruded along X (for front/rear decals)."""
        a = [self.bm.verts.new((x0, y, z)) for y, z in pts_yz]
        b = [self.bm.verts.new((x1, y, z)) for y, z in pts_yz]
        faces = [self.bm.faces.new(a), self.bm.faces.new(list(reversed(b)))]
        n = len(pts_yz)
        for i in range(n):
            j = (i + 1) % n
            faces.append(self.bm.faces.new((a[i], a[j], b[j], b[i])))
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)
        return self._mat(faces, mat)

    def slab(self, p0, p1, thick, y0, y1, mat, outward=1.0):
        """A plate along the XZ segment p0-p1, `thick` deep on its outer side."""
        p0, p1 = Vector(p0), Vector(p1)
        d = (p1 - p0).normalized()
        n = Vector((d.y, -d.x)) * outward * thick  # right-hand normal in XZ
        pts = [tuple(p0), tuple(p1), tuple(p1 + n), tuple(p0 + n)]
        if (pts[1][0] - pts[0][0]) * (pts[2][1] - pts[0][1]) - (pts[1][1] - pts[0][1]) * (pts[2][0] - pts[0][0]) < 0:
            pts.reverse()
        return self.prism(pts, y0, y1, mat)

    def cyl(self, p0, p1, r, segs, mat, r1=None, squash_z=1.0):
        p0, p1 = Vector(p0), Vector(p1)
        d = p1 - p0
        verts = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segs,
                                      radius1=r, radius2=r if r1 is None else r1, depth=d.length)["verts"]
        rot = Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()
        m = Matrix.Translation((p0 + p1) / 2) @ rot
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        if squash_z != 1.0:
            c = (p0 + p1) / 2
            for v in verts:
                v.co.z = c.z + (v.co.z - c.z) * squash_z
        return self._mat(self._faces_of(verts), mat)

    def stripes(self, u0, u1, v0, v1, place, w=0.13, slant=0.12, period=0.28):
        """Diagonal hazard stripes (yellow) in a band u0..u1, v0..v1 of one face;
        `place(u, v)` maps band coordinates to a 3D point just off that face."""
        u = u0 - slant - w
        while u < u1:
            quad = clip_x([(u, v0), (u + w, v0), (u + w + slant, v1), (u + slant, v1)], u0, u1)
            if len(quad) >= 3:
                verts = [self.bm.verts.new(place(a, b)) for a, b in quad]
                f = self.bm.faces.new(verts)
                f.normal_update()
                self._mat([f], "hazard_yellow")
            u += period

    def jitter(self, amount, seed):
        """Dents: every vertex nudged a little (the wreck)."""
        rng = random.Random(seed)
        for v in self.bm.verts:
            v.co += Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-1, 1))) * amount

    def transform(self, m):
        bmesh.ops.transform(self.bm, matrix=m, verts=list(self.bm.verts))

    def to_object(self, name, mats, origin=(0, 0, 0)):
        """Mesh object at `origin` (the bmesh is in truck space)."""
        self.transform(Matrix.Translation(-Vector(origin)))
        bmesh.ops.recalc_face_normals(self.bm, faces=list(self.bm.faces))
        me = bpy.data.meshes.new(name)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in mats:
            me.materials.append(m)
        ob = bpy.data.objects.new(name, me)
        ob.location = origin
        bpy.context.scene.collection.objects.link(ob)
        return ob


# --- Body --------------------------------------------------------------------------

def skirt_outline():
    """Orange lower body along the whole truck, with angular wheel arches."""
    z0, z1 = SKIRT_Z
    arch_top = 1.0
    pts = [(BOX_X[0], z0)]
    for cx, _ in sorted({(x, 0) for x, _ in WHEELS}):
        pts += [(cx - 0.62, z0), (cx - 0.4, arch_top), (cx + 0.4, arch_top), (cx + 0.62, z0)]
    pts += [(CAB_X[1], z0), (CAB_X[1], z1), (BOX_X[0], z1)]
    return pts


def build_wheels(b, flat=None):
    for i, (x, y) in enumerate(WHEELS):
        sq = 0.82 if flat == i else 1.0
        zc = WHEEL_R * sq
        b.cyl((x, y - 0.16, zc), (x, y + 0.16, zc), WHEEL_R, 12, "tire", squash_z=sq)
        out = -1 if y < 0 else 1
        b.cyl((x, y + out * 0.16, zc), (x, y + out * 0.185, zc), 0.22, 8, "rim", squash_z=sq)
        b.cyl((x, y + out * 0.185, zc), (x, y + out * 0.2, zc), 0.08, 6, "truck_dark")


def build_box(b, wreck=False):
    x0, x1 = BOX_X
    zs = STRIPE_Z[1]
    # Hazard band (black base, yellow stripes on both sides and the back).
    b.box((x0, x1), (-W, W), STRIPE_Z, "hazard_black")
    b.stripes(x0, x1, *STRIPE_Z, lambda u, v: (u, -W - 0.004, v))
    b.stripes(x0, x1, *STRIPE_Z, lambda u, v: (x1 - (u - x0), W + 0.004, v))
    b.stripes(-W, W, *STRIPE_Z, lambda u, v: (x0 - 0.004, -u, v))
    # Walls: far side, front, back (rear doors), and posts around the opening.
    top = BOX_TOP
    b.box((x0, x1), (W - 0.07, W), (zs, top), "truck_white")
    b.box((x1 - 0.07, x1), (-W, W), (zs, top), "truck_white")
    b.box((x0, x0 + 0.07), (-W, W), (zs, top), "truck_rear")
    b.box((x0, OPEN_X[0]), (-W, -W + 0.07), (zs, top), "truck_white")
    b.box((OPEN_X[1], x1), (-W, -W + 0.07), (zs, top), "truck_white")
    b.box((OPEN_X[0], OPEN_X[1]), (-W, -W + 0.07), (OPEN_Z[1], top), "truck_white")
    if wreck:
        # Caved-in roof: two plates sagging to the middle.
        mid = (x0 + x1) / 2
        b.slab((x0, top), (mid, top - 0.32), 0.07, -W, W, "truck_white", outward=-1.0)
        b.slab((mid, top - 0.32), (x1, top - 0.1), 0.07, -W, W, "truck_white", outward=-1.0)
    else:
        b.box((x0, x1), (-W, W), (top - 0.07, top), "truck_white")
    # Inside: floor and a darker lining so the cargo reads.
    b.box((x0 + 0.07, x1 - 0.07), (-W + 0.07, W - 0.07), (zs - 0.06, zs + 0.02), "interior")
    b.box((x0 + 0.07, x1 - 0.07), (W - 0.09, W - 0.07), (zs, top - 0.07), "interior")
    b.box((x0 + 0.07, x0 + 0.09), (-W + 0.07, W - 0.07), (zs, top - 0.07), "interior")
    b.box((x1 - 0.09, x1 - 0.07), (-W + 0.07, W - 0.07), (zs, top - 0.07), "interior")
    if not wreck:
        b.box((x0 + 0.07, x1 - 0.07), (-W + 0.07, W - 0.07), (top - 0.09, top - 0.07), "interior")
    # Rear doors (decoration): seam and handles.
    b.box((x0 - 0.012, x0), (-0.012, 0.012), (zs + 0.03, top - 0.03), "truck_dark")
    for y in (-0.13, 0.13):
        b.box((x0 - 0.03, x0), (y - 0.03, y + 0.03), (1.85, 2.05), "truck_dark")


def build_cab(b, wreck=False):
    x0, x1 = CAB_X
    z0 = STRIPE_Z[0]
    roof = 2.12 if wreck else 2.3
    hood = 1.6 if wreck else 1.62
    cw = W - 0.03
    b.box((x0, x1), (-cw, cw), (z0, STRIPE_Z[1]), "truck_orange")
    upper = [(x0, STRIPE_Z[1]), (x1, STRIPE_Z[1]), (x1, hood), (1.95, hood + 0.13), (1.6, roof), (x0, roof)]
    b.prism(upper, -cw, cw, "truck_white")
    # Windows: side ones and the windshield along the slant.
    zw0, zw1 = 1.8, roof - 0.1
    xs = 1.95 - 0.35 * (zw0 - (hood + 0.13)) / (roof - hood - 0.13)
    xe = 1.95 - 0.35 * (zw1 - (hood + 0.13)) / (roof - hood - 0.13)
    win = [(0.95, zw0), (xs - 0.06, zw0), (xe - 0.06, zw1), (0.95, zw1)]
    b.prism(win, -cw - 0.012, -cw + 0.02, "glass")
    b.prism(win, cw - 0.02, cw + 0.012, "glass")
    b.slab((1.95, hood + 0.13), (1.6, roof), 0.012, -cw + 0.08, cw - 0.08, "glass")
    # Front: grille with slats, headlights, bumper with stripes.
    b.box((x1, x1 + 0.04), (-0.42, 0.42), (0.85, 1.4), "grille")
    for z in (0.98, 1.12, 1.26):
        b.box((x1 + 0.04, x1 + 0.055), (-0.38, 0.38), (z - 0.02, z + 0.02), "truck_dark")
    for s in (-1, 1):
        b.box((x1, x1 + 0.04), sorted((s * 0.52, s * 0.8)), (1.1, 1.3), "headlight")
    b.box((x1 - 0.02, x1 + 0.2), (-W, W), (0.48, 0.78), "truck_dark")
    b.stripes(-W, W, 0.48, 0.78, lambda u, v: (x1 + 0.204, u, v))
    # Mirror, door handle.
    b.box((1.76, 1.8), (-cw - 0.16, -cw), (1.86, 1.9), "truck_dark")
    b.box((1.72, 1.8), (-cw - 0.2, -cw - 0.12), (1.74, 2.04), "truck_dark")
    b.box((0.95, 1.12), (-cw - 0.02, -cw), (1.6, 1.65), "truck_dark")


def build_body(b, wreck=False):
    b.prism(skirt_outline(), -W, W, "truck_orange")
    b.box((BOX_X[0] + 0.2, CAB_X[1] - 0.2), (-0.7, 0.7), (0.3, SKIRT_Z[0]), "truck_dark")  # chassis
    build_box(b, wreck)
    build_cab(b, wreck)
    build_wheels(b, flat=3 if wreck else None)
    # Rear bumper and lights.
    x0 = BOX_X[0]
    b.box((x0 - 0.18, x0 + 0.02), (-W, W), (0.48, 0.78), "truck_dark")
    b.stripes(-W, W, 0.48, 0.78, lambda u, v: (x0 - 0.184, -u, v))
    for s in (-1, 1):
        b.box((x0 - 0.02, x0), sorted((s * 0.62, s * 0.86)), (0.88, 1.1), "taillight")
    # Fuel tank under the box, camera side.
    b.cyl((-0.9, -0.8, 0.55), (-0.1, -0.8, 0.55), 0.17, 8, "rim")
    for x in (-0.7, -0.3):
        b.cyl((x - 0.02, -0.8, 0.55), (x + 0.02, -0.8, 0.55), 0.18, 8, "truck_dark")
    # Beacon base on the roof, front of the box.
    if not wreck:
        b.box((0.45, 0.7), (-0.12, 0.12), (BOX_TOP, BOX_TOP + 0.05), "truck_dark")
    # "BOOM" tag on the post by the cab (camera side).
    return b


# --- Doors, cargo, beacon ------------------------------------------------------------------

DOOR_W = (OPEN_X[1] - OPEN_X[0]) / 2


def build_door(b, sign):
    """A side door closed in the opening; `sign` -1 = rear door (hinge at
    OPEN_X[0], spans +X), +1 = front door (hinge at OPEN_X[1], spans -X)."""
    hinge = OPEN_X[0] if sign < 0 else OPEN_X[1]
    xs = sorted((hinge, hinge - sign * DOOR_W))
    y = (-W, -W + DOOR_T)
    b.box((xs[0] + 0.005, xs[1] - 0.005), y, (OPEN_Z[0] + 0.01, OPEN_Z[1]), "truck_white")
    b.box((xs[0] + 0.05, xs[1] - 0.05), (y[1], y[1] + 0.01), (OPEN_Z[0] + 0.06, OPEN_Z[1] - 0.05), "door_inner")
    # Handle near the free edge.
    hx = hinge - sign * (DOOR_W - 0.12)
    b.box((hx - 0.03, hx + 0.03), (-W - 0.03, -W), (1.85, 2.02), "truck_dark")
    if sign > 0:
        # The dark window panel from the concept.
        b.box((xs[0] + 0.12, xs[0] + 0.72), (-W - 0.012, -W), (1.9, 2.35), "screen")
        b.box((xs[0] + 0.1, xs[0] + 0.74), (-W - 0.008, -W), (1.88, 2.37), "truck_dark")
    return (hinge, -W, OPEN_Z[0])


def build_cargo(b):
    zf = STRIPE_Z[1] + 0.02
    crates = [((-1.85, -1.1), (-0.15, 0.75), (zf, zf + 0.55)),
              ((-1.75, -1.2), (0.0, 0.7), (zf + 0.55, zf + 0.9)),
              ((-1.0, -0.4), (-0.35, 0.55), (zf, zf + 0.42)),
              ((-0.3, 0.05), (0.1, 0.7), (zf, zf + 0.3))]
    for x, y, z in crates:
        b.box(x, y, z, "crate")
        b.box(x, (y[0] - 0.01, y[0]), ((z[0] + z[1]) / 2 - 0.035, (z[0] + z[1]) / 2 + 0.035), "strap")
        mx = (x[0] + x[1]) / 2
        b.box((mx - 0.035, mx + 0.035), (y[0] - 0.012, y[0]), z, "strap")
    # The timer screen on the back wall (run/bomb_prop.gd puts the digits here).
    sx, sz = (-0.9, -0.02), (1.95, 2.45)
    b.box((sx[0] - 0.04, sx[1] + 0.04), (W - 0.13, W - 0.09), (sz[0] - 0.04, sz[1] + 0.04), "truck_dark")
    b.box(sx, (W - 0.14, W - 0.13), sz, "screen")
    # Wires from the crates up to the screen.
    for i, (x, mat) in enumerate([(-1.3, "wire_red"), (-1.1, "wire_dark"), (-0.7, "wire_red"), (-0.15, "wire_dark")]):
        y = 0.3 + 0.08 * i
        top = (x * 0.4 - 0.45, W - 0.15, sz[0] + 0.05)
        b.cyl((x, y - 0.2, zf + 0.5 - 0.1 * (i % 2)), (x, W - 0.16, zf + 0.6), 0.018, 5, mat)
        b.cyl((x, W - 0.16, zf + 0.6), top, 0.018, 5, mat)
    return SCREEN


SCREEN = Vector((-0.46, W - 0.145, 2.2))  # screen center, truck space


def build_beacon(b):
    c = (0.575, 0.0, BOX_TOP + 0.05)
    b.cyl(c, (c[0], c[1], c[2] + 0.17), 0.11, 8, "beacon", r1=0.075)
    return (c[0], c[1], c[2] + 0.08)


def build_wreck(b):
    build_body(b, wreck=True)
    # A torn door leaning on the skirt, embers in the cargo and under the hood.
    b.box((-1.5, -0.55), (-W - 0.35, -W - 0.31), (0.05, 1.0), "truck_white",
          rot=Matrix.Rotation(math.radians(-24), 4, "X"), pivot=(-1.0, -W - 0.33, 0.05))
    for x, y, z, s in [(-1.4, 0.2, 1.5, 0.12), (-0.8, -0.3, 1.47, 0.09), (-0.3, 0.4, 1.5, 0.1),
                       (2.1, -0.4, 1.66, 0.08), (1.3, -0.95, 1.3, 0.06)]:
        b.box((x - s, x + s), (y - s, y + s), (z - s * 0.6, z + s * 0.6), "ember")
    b.jitter(0.03, seed=8)
    # Slumped: nose down on the flat front tire.
    b.transform(Matrix.Translation((0, 0, 0.05)) @ Matrix.Rotation(math.radians(2.5), 4, "Y"))


# --- Text decals ------------------------------------------------------------------------

def text_mesh(body, size, at, rot_deg=0.0, name="Tag"):
    """Flat graffiti text on the camera (-Y) side, as a mesh object."""
    bpy.ops.object.text_add(location=at)
    t = bpy.context.object
    t.data.body = body
    t.data.size = size
    t.data.extrude = 0.004
    t.data.resolution_u = 2
    t.data.shear = 0.3  # leaning, tag-like
    t.data.align_x = "CENTER"
    t.data.align_y = "CENTER"
    t.rotation_euler = (math.radians(90), math.radians(-rot_deg), 0)
    bpy.ops.object.convert(target="MESH")
    ob = bpy.context.object
    ob.name = name
    ob.data.materials.clear()
    ob.data.materials.append(bpy.data.materials["graffiti"])
    return ob


def join_into(target, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    target.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    return target


def add_tags(door_rear, body):
    """UNIT 08 / BOOM tags from the concept: on the rear door and the post by the cab."""
    y = -W - 0.006
    tags = [text_mesh("UNIT", 0.36, (-1.55, y, 2.25), 6), text_mesh("=08", 0.3, (-1.4, y, 1.92), 4),
            text_mesh("\"BOOM\"", 0.17, (-1.55, y, 1.66), -4)]
    join_into(door_rear, tags)
    join_into(body, [text_mesh("BOOM", 0.2, (0.44, y, 1.95), 12)])


def fix_slots(ob, mats):
    """After a join, map every face to the shared material list by name."""
    names = [m.name if m else "" for m in ob.data.materials]
    remap = [MAT_NAMES.index(n) if n in MAT_NAMES else 0 for n in names]
    wanted = [remap[p.material_index] for p in ob.data.polygons]
    ob.data.materials.clear()  # (this resets every face's index)
    for m in mats:
        ob.data.materials.append(m)
    for p, i in zip(ob.data.polygons, wanted):
        p.material_index = i


# --- Scene, previews, export ----------------------------------------------------------------

def setup_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system, sc.unit_settings.scale_length = "METRIC", 1.0
    sc.render.fps, sc.render.fps_base = 60, 1


def render_previews(out_dir, objs):
    os.makedirs(out_dir, exist_ok=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light, sh.color_type = "STUDIO", "MATERIAL"
    sh.show_object_outline, sh.object_outline_color = True, (0, 0, 0)
    sc.render.resolution_x, sc.render.resolution_y = 1000, 600
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type, cam_data.ortho_scale = "ORTHO", 6.4
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    target = Vector((-0.1, 0, 1.3))
    views = {"side": (0, -8, 0.6), "three_quarter": (-6.0, -5.5, 2.6), "front_three_quarter": (6.0, -5.5, 2.2)}

    def shoot(label, open_deg, wreck):
        objs["DoorRear"].rotation_euler.z = math.radians(-open_deg)
        objs["DoorFront"].rotation_euler.z = math.radians(open_deg)
        for n, o in objs.items():
            o.hide_render = (n == "Wreck") != wreck
        for view, loc in views.items():
            if wreck and view == "front_three_quarter":
                continue
            cam.location = target + Vector(loc)
            cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
            sc.render.filepath = os.path.join(out_dir, "bomb_truck_%s_%s.png" % (label, view))
            bpy.ops.render.render(write_still=True)

    shoot("parked", 0, False)
    shoot("armed", 88, False)
    shoot("wreck", 0, True)
    objs["DoorRear"].rotation_euler.z = 0
    objs["DoorFront"].rotation_euler.z = 0
    for o in objs.values():
        o.hide_render = False
    bpy.data.objects.remove(cam, do_unlink=True)


def export(out):
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=False, export_yup=True,
                              export_apply=True, export_animations=False, export_cameras=False,
                              export_lights=False)
    print("Exported", out)


def main():
    opts = parse_args()
    setup_scene()
    mats = make_materials()
    objs = {}
    objs["Body"] = build_body(Builder()).to_object("Body", mats)
    b = Builder()
    o = build_door(b, -1)
    objs["DoorRear"] = b.to_object("DoorRear", mats, origin=o)
    b = Builder()
    o = build_door(b, 1)
    objs["DoorFront"] = b.to_object("DoorFront", mats, origin=o)
    b = Builder()
    build_cargo(b)
    objs["Cargo"] = b.to_object("Cargo", mats)
    b = Builder()
    o = build_beacon(b)
    objs["Beacon"] = b.to_object("Beacon", mats, origin=o)
    b = Builder(CHARRED)
    build_wreck(b)
    objs["Wreck"] = b.to_object("Wreck", mats)
    add_tags(objs["DoorRear"], objs["Body"])
    for n in ("DoorRear", "Body"):
        fix_slots(objs[n], mats)
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs.values())
    print("Bomb truck: %d triangles over %d objects; screen center (truck space) %s" % (tris, len(objs), tuple(SCREEN)))
    if opts["preview"]:
        render_previews(opts["preview"], objs)
    os.makedirs(os.path.dirname(BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND)
    if opts["export"]:
        export(GLB)


main()
