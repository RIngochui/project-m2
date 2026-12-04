@tool
class_name KillVolume
extends Node3D
## An out-of-bounds box inside a room (a bottomless pit, a crusher shaft):
## a fighter whose feet enter it is KO'd at once, like crossing a blast line.
## The room places these; its CombatWorld checks every fighter once per tick,
## right after the blast lines (custom checks, no physics).
##
## The node's position is the center of the box. The box is axis-aligned in
## the gameplay plane (x, y), in meters.

## Width and height of the box in meters.
@export var size := Vector2(4.0, 2.0):
	set(v):
		size = v
		_build_visual()
## Which way the KO effect reads (&"bottom" for a pit: the burst shoots up
## out of it; &"left" / &"right" / &"top" otherwise).
@export var side: StringName = &"bottom"
## Like the top blast line: only fighters in hitstun or tumble are KO'd.
## Off (default) = anyone who falls in.
@export var needs_damage_state := false
## Draw the box as a translucent red block (like the room's blast lines).
@export var show_box := true:
	set(v):
		show_box = v
		_build_visual()

const COLOR := Color(1.0, 0.25, 0.2, 0.14)

var _mesh: MeshInstance3D


func _ready() -> void:
	add_to_group(&"kill_volumes")
	_build_visual()


## The box in world meters (x, y).
func rect() -> Rect2:
	return Rect2(Vector2(global_position.x, global_position.y) - size * 0.5, size)


## True if a fighter with feet at `pos` is inside. `damaged` = in hitstun or
## tumble (for needs_damage_state).
func contains(pos: Vector3, damaged: bool) -> bool:
	if needs_damage_state and not damaged:
		return false
	return rect().has_point(Vector2(pos.x, pos.y))


## Where the KO effect goes: `pos` clamped into the box.
func exit_point(pos: Vector3) -> Vector3:
	var r := rect()
	return Vector3(clampf(pos.x, r.position.x, r.end.x), clampf(pos.y, r.position.y, r.end.y), 0.0)


func _build_visual() -> void:
	if not is_inside_tree():
		return
	if not show_box:
		if _mesh != null:
			_mesh.visible = false
		return
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.name = "Box"
		add_child(_mesh, false, Node.INTERNAL_MODE_FRONT)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = COLOR
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mesh.material_override = mat
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = Vector3(size.x, size.y, 0.1)
	_mesh.mesh = box
	_mesh.visible = true
