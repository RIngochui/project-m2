"""Export the open .blend as a Godot-ready .glb (Project M2).

Run from Blender's Scripting tab, or headless:

    blender --background assets/blender/jax.blend --python tools/blender/export_glb.py -- \
        --out assets/models/jax.glb

Options after the "--":
    --out PATH      output .glb (default: assets/models/<blend name>.glb)
    --armature NAME armature object to export (default: the only armature)
    --check         only run the checks, don't write a file
    --height M      expected model height in meters (default: by file name,
                    grunt 1.4, elite 2.0, anything else 1.6)

What it does:
  * forces the scene to 60 fps (one Blender frame = one game frame)
  * checks every action name against docs/ANIMATIONS.md and the model's scale,
    facing and root motion, and prints problems (it still exports)
  * exports GLB, Y-up, meters, every action as its own animation, sampled at
    60 fps, no NLA strips merged, no root motion

Axes: glTF Y-up is converted from Blender Z-up as (x, y, z) -> (x, z, -y), so a
character that faces +X in Blender faces +X in Godot. No extra rotation needed.

Tested headless on Blender 5.3 with a rigged test model (tools/blender/
make_test_rig.py, checked end to end by tests/import_tests.gd). Older versions
keep F-curves flat on the action; both layouts are handled. If an exporter
option name is rejected by your version, the script says which one.
"""
import os
import re
import sys

import bpy
import mathutils

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ANIMATIONS_MD = os.path.join(REPO, "docs", "ANIMATIONS.md")
TARGET_HEIGHT = 1.6
HEIGHTS = {"grunt": 1.3, "rusher": 1.3, "grabber": 1.3, "elite": 2.0}  # docs/STYLE.md, by .blend name (light enforcers: 1.4 m capsule, helmet tops out ~1.3 m)
HEIGHT_TOLERANCE = 0.15
ROOT_MOTION_TOLERANCE = 0.01  # meters the root may drift over an action


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = {"out": None, "armature": None, "check": False, "height": None}
    i = 0
    while i < len(argv):
        if argv[i] == "--check":
            opts["check"] = True
        elif argv[i] == "--height" and i + 1 < len(argv):
            opts["height"] = float(argv[i + 1])
            i += 1
        elif argv[i] in ("--out", "--armature") and i + 1 < len(argv):
            opts[argv[i][2:]] = argv[i + 1]
            i += 1
        i += 1
    return opts


def known_actions():
    """Action names from the first column of the tables in docs/ANIMATIONS.md."""
    names = set()
    with open(ANIMATIONS_MD, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\|\s*`([a-z0-9_]+)`\s*\|", line)
            if m:
                names.add(m.group(1))
    return names


def find_armature(name):
    if name:
        return bpy.data.objects[name]
    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    if len(arms) != 1:
        raise SystemExit("Found %d armatures; pass --armature NAME." % len(arms))
    return arms[0]


def world_height(arm):
    """Height of everything parented to the armature, in meters."""
    zs = []
    for o in bpy.data.objects:
        if o.type == "MESH" and (o.parent == arm or any(m.type == "ARMATURE" and m.object == arm for m in o.modifiers)):
            for corner in o.bound_box:
                zs.append((o.matrix_world @ mathutils.Vector(corner)).z)
    return (max(zs) - min(zs)) if zs else 0.0


def action_fcurves(action):
    """Every F-curve of an action. Blender 4.4+ keeps them in layers, strips and
    channelbags (and 5.0 removed `action.fcurves`); older versions have them flat."""
    if hasattr(action, "layers"):
        for layer in action.layers:
            for strip in layer.strips:
                for bag in getattr(strip, "channelbags", []):
                    yield from bag.fcurves
        return
    yield from action.fcurves


def root_drift(arm, action):
    """How far the armature object or the root bone moves in an action, meters."""
    drift = 0.0
    for fc in action_fcurves(action):
        is_root_bone = fc.data_path.startswith('pose.bones["') and fc.data_path.endswith('"].location') \
            and arm.pose.bones and fc.data_path.split('"')[1] == arm.pose.bones[0].name
        if (fc.data_path == "location" or is_root_bone) and fc.keyframe_points and fc.array_index in (0, 1):
            vals = [k.co[1] for k in fc.keyframe_points]
            drift = max(drift, max(vals) - min(vals))
    return drift


def check(arm, target_height=TARGET_HEIGHT):
    problems = []
    scene = bpy.context.scene
    if scene.render.fps != 60 or scene.render.fps_base != 1:
        print("Setting scene to 60 fps (was %s/%s)." % (scene.render.fps, scene.render.fps_base))
        scene.render.fps = 60
        scene.render.fps_base = 1
    if abs(scene.unit_settings.scale_length - 1.0) > 1e-6:
        problems.append("Unit scale is %s, set it to 1.0 (meters)." % scene.unit_settings.scale_length)
    if tuple(round(s, 4) for s in arm.scale) != (1.0, 1.0, 1.0):
        problems.append("Armature scale is %s; apply scale (Ctrl+A) so it is 1,1,1." % (tuple(arm.scale),))
    h = world_height(arm)
    if h and abs(h - target_height) > HEIGHT_TOLERANCE:
        problems.append("Model is %.2f m tall, the target is %.1f m (feet at the origin)." % (h, target_height))
    bones = len(arm.data.bones)
    if bones > 30:
        problems.append("Rig has %d bones; the art bible says 20-30." % bones)
    if not arm.animation_data and not bpy.data.actions:
        problems.append("No actions found.")
    names = known_actions()
    for act in bpy.data.actions:
        if act.name not in names:
            problems.append("Action '%s' is not in docs/ANIMATIONS.md (typo? it will play nothing)." % act.name)
        d = root_drift(arm, act)
        if d > ROOT_MOTION_TOLERANCE:
            problems.append("Action '%s' moves the root %.2f m. No root motion: animate in place." % (act.name, d))
        if act.use_fake_user is False and not (arm.animation_data and arm.animation_data.action == act):
            act.use_fake_user = True  # so the exporter keeps it
    missing = sorted(n for n in names if n not in {a.name for a in bpy.data.actions})
    print("%d actions in the file, %d names in docs/ANIMATIONS.md, %d not made yet." % (
        len(bpy.data.actions), len(names), len(missing)))
    return problems


def export(arm, out):
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    for o in bpy.data.objects:
        if o.parent == arm or any(m.type == "ARMATURE" and m.object == arm for m in o.modifiers):
            o.select_set(True)
    bpy.context.view_layer.objects.active = arm
    os.makedirs(os.path.dirname(out), exist_ok=True)
    settings = dict(
        filepath=out,
        export_format="GLB",
        use_selection=True,
        export_yup=True,                      # Godot is Y-up
        export_apply=True,                    # apply modifiers (not the armature)
        export_animations=True,
        export_animation_mode="ACTIONS",      # each action = one animation, named after it
        export_frame_range=False,             # whole action, not the scene range
        export_anim_slide_to_zero=True,       # frame 1 -> time 0, matching FighterVisual's (frame-1)/60
        export_force_sampling=True,           # bake to one key per frame
        export_frame_step=1,
        export_optimize_animation_size=False, # keep every frame: frame N = game frame N
        export_anim_single_armature=True,
        export_current_frame=False,
        export_skins=True,
        export_morph=False,
        export_cameras=False,
        export_lights=False,
    )
    try:
        bpy.ops.export_scene.gltf(**settings)
    except TypeError as e:
        raise SystemExit("This Blender's glTF exporter rejected an option (%s). "
                         "Edit `settings` in export_glb.py to match your version." % e)
    print("Exported", out)


def main():
    opts = parse_args()
    arm = find_armature(opts["armature"])
    base = os.path.splitext(os.path.basename(bpy.data.filepath or "model.blend"))[0]
    problems = check(arm, opts["height"] or HEIGHTS.get(base, TARGET_HEIGHT))
    for p in problems:
        print("WARNING:", p)
    if opts["check"]:
        return
    out = os.path.abspath(opts["out"] or os.path.join(REPO, "assets", "models", base + ".glb"))
    export(arm, out)


main()
