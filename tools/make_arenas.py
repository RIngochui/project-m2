"""Writes the run arena layouts and sets (run/arenas/*.tres) from the tables
below. Edit here and rerun (python tools/make_arenas.py), or edit the .tres
files in Godot and stop using this script. Meters; floor top is y = 0."""
import os

CAM = (-15, -8, 30, 22)
FENCE, FAN, COMPACTOR = 0, 1, 2

LAYOUTS = {
    "docks_open": dict(
        floor=[(-15, -4, 14, 4), (1, -4, 14, 4)], hatch=(-1, -4, 2, 4),
        plats=[(-4.5, 2.7, 3.2), (4.5, 2.7, 3.2), (0, 5.4, 3.6)],
        traps=[(COMPACTOR, -7, 0, 1)],
        spawns=[(4, 0.05), (7.5, 0.05), (-4.5, 0.05), (0, 5.5), (9, 0.05)],
        entry_left=(-9.5, 0.05), entry_right=(9.5, 0.05), entry_bottom=(0, 0.05), entry_top=(0, 8),
        top_exit=(-2.5, 9, 5, 4)),
    "docks_pit": dict(
        floor=[(-15, -4, 5.5, 4), (-7.5, -4, 2.5, 4), (5, -4, 10, 4)], hatch=(-9.5, -4, 2, 4),
        plats=[(0, 2.0, 4.0), (-7, 4.2, 3.0), (7, 4.2, 3.0), (0, 6.5, 3.0)],
        traps=[(FENCE, 8, 0, -1)],
        spawns=[(6, 0.05), (9.5, 0.05), (0, 2.1), (-6.2, 0.05), (7, 4.3)],
        entry_left=(-10.3, 0.05), entry_right=(10, 0.05), entry_bottom=(-8.5, 0.05), entry_top=(0, 9),
        top_exit=(-2, 9.5, 4, 4)),
    "docks_tiers": dict(
        floor=[(-15, -4, 17, 4), (4, -4, 11, 4), (-15, 0, 8, 2.5)], hatch=(2, -4, 2, 4),
        plats=[(0, 3.2, 3.4), (5.5, 5.0, 3.0), (-3, 6.4, 3.0)],
        traps=[(FAN, 6.5, 0, -1)],
        spawns=[(8.5, 0.05), (0, 0.05), (-9.5, 2.55), (5.5, 5.1), (-4, 0.05)],
        entry_left=(-10, 2.55), entry_right=(10, 0.05), entry_bottom=(3, 0.05), entry_top=(-3, 9),
        top_exit=(-5.5, 9.5, 5, 4)),
    "roof_triplat": dict(
        floor=[(-15, -4, 14, 4), (1, -4, 14, 4)], hatch=(-1, -4, 2, 4),
        plats=[(-6, 2.5, 3.0), (6, 2.5, 3.0), (-2.5, 5.0, 3.0), (2.5, 5.0, 3.0)],
        traps=[(FAN, -8, 0, 1)],
        spawns=[(5, 0.05), (8.5, 0.05), (-4.5, 0.05), (2.5, 5.1), (6, 2.6)],
        entry_left=(-9.5, 0.05), entry_right=(9.5, 0.05), entry_bottom=(0, 0.05), entry_top=(0, 8),
        top_exit=(-4, 8.6, 8, 4)),
    "roof_islands": dict(
        floor=[(-15, -4, 12, 4), (3, -4, 4, 4), (9, -4, 6, 4)], hatch=(7, -4, 2, 4),
        plats=[(0, 2.8, 3.0), (0, 5.8, 2.6), (-8, 3.5, 3.0), (8, 3.5, 3.0)],
        traps=[(COMPACTOR, -8, 0, 1)],
        spawns=[(5, 0.05), (-6, 0.05), (0, 2.9), (8, 3.6), (-8, 3.6)],
        entry_left=(-10, 0.05), entry_right=(10, 0.05), entry_bottom=(8, 0.05), entry_top=(0, 8.5),
        top_exit=(-2, 9.5, 4, 4)),
    "roof_tower": dict(
        floor=[(-15, -4, 7, 4), (-6, -4, 21, 4), (-1.5, 0, 3, 4)], hatch=(-8, -4, 2, 4),
        plats=[(-6, 3.0, 3.0), (6, 3.0, 3.0), (0, 7.0, 3.0)],
        traps=[(FENCE, 7.5, 0, -1)],
        spawns=[(5, 0.05), (9.5, 0.05), (-4, 0.05), (0, 4.05), (6, 3.1)],
        entry_left=(-10, 0.05), entry_right=(10, 0.05), entry_bottom=(-7, 0.05), entry_top=(-6, 7),
        top_exit=(-2, 10, 4, 3.5)),
}

SETS = {
    "docks": dict(name="Loading Docks", floor=(0.30, 0.34, 0.42), sky=(0.08, 0.09, 0.12),
                  layouts=["docks_open", "docks_pit", "docks_tiers"],
                  look=dict(style=0, sky_top=(0.12, 0.14, 0.22), sky_horizon=(0.52, 0.42, 0.42),
                            sun_disc=(1.0, 0.7, 0.4, 0.0), sun_color=(0.85, 0.88, 1.0), sun_energy=0.9,
                            ambient_color=(0.55, 0.6, 0.75),
                            skyline=[(0.28, 0.29, 0.35), (0.35, 0.35, 0.41), (0.43, 0.40, 0.45)],
                            window_color=(1.0, 0.72, 0.38), trim_color=(0.55, 0.57, 0.6),
                            under_color=(0.07, 0.11, 0.15))),
    "rooftops": dict(name="Rooftops", floor=(0.46, 0.30, 0.25), sky=(0.16, 0.10, 0.16),
                     layouts=["roof_triplat", "roof_islands", "roof_tower"],
                     look=dict(style=1, sky_top=(0.22, 0.14, 0.30), sky_horizon=(0.95, 0.56, 0.36),
                               sun_disc=(1.0, 0.8, 0.5, 1.0), sun_color=(1.0, 0.76, 0.56), sun_energy=1.15,
                               ambient_color=(0.75, 0.6, 0.68),
                               skyline=[(0.45, 0.28, 0.33), (0.58, 0.36, 0.39), (0.73, 0.46, 0.43)],
                               window_color=(1.0, 0.82, 0.5), trim_color=(0.62, 0.5, 0.42),
                               under_color=(0.36, 0.23, 0.2))),
}


def r2(t): return "Rect2(%s)" % ", ".join(str(float(v)) for v in t)
def v2(t): return "Vector2(%s)" % ", ".join(str(float(v)) for v in t)
def v3(t): return "Vector3(%s)" % ", ".join(str(float(v)) for v in t)
def col(t): return "Color(%s)" % ", ".join(str(v) for v in (tuple(t) + (1,) if len(t) == 3 else t))


def layout_tres(lid, d):
    subs, refs = [], []
    for k, (kind, x, y, face) in enumerate(d["traps"]):
        subs.append('[sub_resource type="Resource" id="T%d"]\nscript = ExtResource("2_trap")\nkind = %d\nat = %s\nfacing = %d\n'
                    % (k, kind, v2((x, y)), face))
        refs.append('SubResource("T%d")' % k)
    return ('[gd_resource type="Resource" script_class="ArenaLayout" format=3]\n\n'
            '[ext_resource type="Script" path="res://run/arena_layout.gd" id="1_layout"]\n'
            '[ext_resource type="Script" path="res://run/arena_trap.gd" id="2_trap"]\n\n'
            + "\n".join(subs) + '\n[resource]\nscript = ExtResource("1_layout")\n'
            'id = &"%s"\nhalf_width = 11.0\n' % lid
            + 'floor_blocks = Array[Rect2]([%s])\n' % ", ".join(r2(b) for b in d["floor"])
            + 'platforms = Array[Vector3]([%s])\n' % ", ".join(v3(p) for p in d["plats"])
            + 'traps = Array[ExtResource("2_trap")]([%s])\n' % ", ".join(refs)
            + 'enemy_spawns = Array[Vector2]([%s])\n' % ", ".join(v2(s) for s in d["spawns"])
            + "".join('%s = %s\n' % (k, v2(d[k])) for k in ("entry_left", "entry_right", "entry_bottom", "entry_top"))
            + 'top_exit = %s\nhatch = %s\ncamera_bounds = %s\n' % (r2(d["top_exit"]), r2(d["hatch"]), r2(CAM)))


def look_tres(k):
    out = "style = %d\n" % k["style"]
    for f in ("sky_top", "sky_horizon", "sun_disc", "sun_color", "ambient_color", "window_color",
              "trim_color", "under_color"):
        out += "%s = %s\n" % (f, col(k[f]))
    out += "sun_energy = %s\n" % float(k["sun_energy"])
    out += "skyline_colors = Array[Color]([%s])\n" % ", ".join(col(c) for c in k["skyline"])
    return out


def set_tres(sid, d):
    ext = "".join('[ext_resource type="Resource" path="res://run/arenas/%s.tres" id="L%d"]\n' % (l, k)
                  for k, l in enumerate(d["layouts"]))
    return ('[gd_resource type="Resource" script_class="ArenaSet" format=3]\n\n'
            '[ext_resource type="Script" path="res://run/arena_set.gd" id="1_set"]\n'
            '[ext_resource type="Script" path="res://run/arena_layout.gd" id="2_layout"]\n' + ext
            + '\n[resource]\nscript = ExtResource("1_set")\nid = &"%s"\ndisplay_name = "%s"\n' % (sid, d["name"])
            + 'floor_color = %s\nsky_color = %s\n' % (col(d["floor"]), col(d["sky"]))
            + look_tres(d["look"])
            + 'layouts = Array[ExtResource("2_layout")]([%s])\n'
            % ", ".join('ExtResource("L%d")' % k for k in range(len(d["layouts"]))))


root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "run", "arenas")
for lid, d in LAYOUTS.items():
    open(os.path.join(root, lid + ".tres"), "w", encoding="utf-8", newline="\n").write(layout_tres(lid, d))
for sid, d in SETS.items():
    open(os.path.join(root, "set_" + sid + ".tres"), "w", encoding="utf-8", newline="\n").write(set_tres(sid, d))
print("wrote", len(LAYOUTS), "layouts,", len(SETS), "sets")
