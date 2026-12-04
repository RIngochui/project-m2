"""Build a tiny rigged test character with two actions, for testing the export.

Used by tools/blender/build_test_rig.sh, which runs this and then
export_glb.py to make tests/fixtures/test_rig.glb (checked by
tests/import_tests.gd). Not a real character: a 1.6 m box figure facing +X.

    blender --background --factory-startup --python tools/blender/make_test_rig.py \
        --python tools/blender/export_glb.py -- --out tests/fixtures/test_rig.glb

Bones: root (at the origin), hips, chest, head, arm_R, hand_R. Actions:
  idle   frames 1-61, loop: the chest bobs and is back to rest on 61
  jab_1  frames 1-21 (the move's length): the right arm swings forward to
         horizontal on frame 3 (first hit frame), holds to 5, back by 21
"""
import json
import math
import os
import sys

import bmesh
import bpy
import mathutils

SHOULDER = mathutils.Vector((0.0, -0.25, 1.35))
ARM_LEN = 0.4


def clear_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.armatures, bpy.data.actions):
        for item in list(coll):
            coll.remove(item)
    scene = bpy.context.scene
    scene.render.fps = 60
    scene.render.fps_base = 1
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def build_armature():
    data = bpy.data.armatures.new("TestRig")
    arm = bpy.data.objects.new("TestRig", data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = data.edit_bones

    def bone(name, head, tail, parent=None):
        b = eb.new(name)
        b.head, b.tail = head, tail
        if parent:
            b.parent = eb[parent]
            b.use_connect = (b.head - eb[parent].tail).length < 1e-6
        return b

    bone("root", (0, 0, 0), (0, 0, 0.2))
    bone("hips", (0, 0, 0.9), (0, 0, 1.1), "root")
    bone("chest", (0, 0, 1.1), (0, 0, 1.4), "hips")
    bone("head", (0, 0, 1.4), (0, 0, 1.6), "chest")
    bone("arm_R", tuple(SHOULDER), tuple(SHOULDER - mathutils.Vector((0, 0, ARM_LEN))), "chest")
    bone("hand_R", tuple(SHOULDER - mathutils.Vector((0, 0, ARM_LEN))),
         tuple(SHOULDER - mathutils.Vector((0, 0, ARM_LEN + 0.1))), "arm_R")
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def build_mesh(arm):
    """Boxes skinned to the bones (vertex groups + armature modifier)."""
    parts = [  # (bone, center, size)
        ("hips", (0, 0, 0.45), (0.3, 0.35, 0.9)),       # legs block
        ("chest", (0, 0, 1.15), (0.3, 0.45, 0.5)),
        ("head", (0, 0, 1.5), (0.22, 0.22, 0.2)),
        ("arm_R", (0, -0.3, 1.15), (0.1, 0.1, 0.4)),
        ("hand_R", (0, -0.3, 0.9), (0.1, 0.1, 0.1)),
        ("chest", (0.12, 0, 1.25), (0.1, 0.12, 0.08)),  # "nose" so facing reads
    ]
    me = bpy.data.meshes.new("TestBody")
    ob = bpy.data.objects.new("TestBody", me)
    bpy.context.scene.collection.objects.link(ob)
    bm = bmesh.new()
    groups = {}
    for bone_name, center, size in parts:
        res = bmesh.ops.create_cube(bm, size=1.0)
        for v in res["verts"]:
            v.co = mathutils.Vector((v.co.x * size[0] + center[0], v.co.y * size[1] + center[1],
                                     v.co.z * size[2] + center[2]))
        groups.setdefault(bone_name, []).extend(res["verts"])
    bm.verts.ensure_lookup_table()
    index_of = {v: i for i, v in enumerate(bm.verts)}
    bm.to_mesh(me)
    bm.free()
    for bone_name, verts in groups.items():
        vg = ob.vertex_groups.get(bone_name) or ob.vertex_groups.new(name=bone_name)
        vg.add([index_of[v] for v in verts], 1.0, "REPLACE")
    ob.parent = arm
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return ob


def new_action(arm, name):
    """Start an empty action and assign it, so keyframe_insert keys into it."""
    if arm.animation_data is None:
        arm.animation_data_create()
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    return act


def key_rot(pb, frame, angle, axis=0):
    pb.rotation_mode = "XYZ"
    rot = [0.0, 0.0, 0.0]
    rot[axis] = angle
    pb.rotation_euler = rot
    pb.keyframe_insert("rotation_euler", frame=frame)


def forward_swing(arm):
    """(axis, sign): the local rotation axis and direction that swing arm_R
    toward +X (the facing), found by trying them, since it depends on bone roll."""
    pb = arm.pose.bones["arm_R"]
    pb.rotation_mode = "XYZ"
    best = (0, 1.0, -1e9)
    for axis in (0, 2):
        for sign in (1.0, -1.0):
            rot = [0.0, 0.0, 0.0]
            rot[axis] = sign * math.radians(90)
            pb.rotation_euler = rot
            bpy.context.view_layer.update()
            tail_x = (arm.matrix_world @ pb.tail).x
            if tail_x > best[2]:
                best = (axis, sign, tail_x)
    pb.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    return best[0], best[1]


def build_actions(arm):
    axis, sign = forward_swing(arm)
    new_action(arm, "idle")
    chest = arm.pose.bones["chest"]
    key_rot(chest, 1, 0.0)
    key_rot(chest, 31, math.radians(8))
    key_rot(chest, 61, 0.0)

    new_action(arm, "jab_1")
    armb = arm.pose.bones["arm_R"]
    key_rot(chest, 1, 0.0)  # reset what idle moved, so the action is self-contained
    key_rot(armb, 1, 0.0, axis)
    key_rot(armb, 3, sign * math.radians(90), axis)
    key_rot(armb, 5, sign * math.radians(90), axis)
    key_rot(armb, 21, 0.0, axis)
    arm.animation_data.action = None


def write_expected(arm):
    """Where hand_R's head is on every frame of every action, in Godot axes
    (glTF Y-up: Blender (x, y, z) -> (x, z, -y)), next to the --out .glb. The
    Godot test compares the imported model against this frame by frame."""
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--out" not in argv:
        return
    out = os.path.abspath(argv[argv.index("--out") + 1])
    scene = bpy.context.scene
    data = {}
    for act in bpy.data.actions:
        arm.animation_data.action = act
        first, last = (int(v) for v in act.frame_range)
        frames = {}
        for f in range(first, last + 1):
            scene.frame_set(f)
            p = arm.matrix_world @ arm.pose.bones["hand_R"].head
            frames[str(f)] = [round(p.x, 5), round(p.z, 5), round(-p.y, 5)]
        data[act.name] = {"first": first, "last": last, "hand_R": frames}
    arm.animation_data.action = None
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(os.path.splitext(out)[0] + ".expected.json", "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=1, sort_keys=True)


clear_scene()
rig = build_armature()
build_mesh(rig)
build_actions(rig)
write_expected(rig)
print("Test rig built: bones=%d actions=%s" % (len(rig.data.bones), [a.name for a in bpy.data.actions]))
