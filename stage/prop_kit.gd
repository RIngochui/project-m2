class_name PropKit
extends RefCounted
## Visual only: pieces from the prop kits that tools/blender/make_props.py
## exports (assets/models/props_<kit>.glb). Each kit is one scene whose
## top-level children are the pieces, named as in the script (Pylon, AC,
## ContainerBlue, ...), origin at the base center, front facing +Z (the game
## camera). piece() returns a fresh copy you can place and scale.

const KITS := {
	&"barrier": "res://assets/models/props_barrier.glb",
	&"rooftop": "res://assets/models/props_rooftop.glb",
	&"docks": "res://assets/models/props_docks.glb",
	&"boss": "res://assets/models/props_boss.glb",
}

## Loaded kit scenes (resources are shared, so copies are cheap).
static var _cache := {}


## A copy of `piece` from `kit`, or null if the kit or piece is missing.
static func piece(kit: StringName, piece_name: StringName) -> Node3D:
	var scene := _kit(kit)
	if scene == null:
		return null
	var root := scene.instantiate()
	var src := root.get_node_or_null(NodePath(String(piece_name))) as Node3D
	if src == null:
		push_warning("PropKit: no piece %s in kit %s" % [piece_name, kit])
		root.free()
		return null
	root.remove_child(src)
	root.free()
	src.owner = null
	src.transform = Transform3D.IDENTITY
	var meshes := src.find_children("*", "MeshInstance3D", true, false)
	if src is MeshInstance3D:
		meshes.append(src)
	for mi in meshes:
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return src


static func _kit(kit: StringName) -> PackedScene:
	if not _cache.has(kit):
		var path: String = KITS.get(kit, "")
		_cache[kit] = load(path) as PackedScene if path != "" and ResourceLoader.exists(path) else null
	return _cache[kit]
