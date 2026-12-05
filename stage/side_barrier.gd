@tool
class_name SideBarrier
extends Node3D
## The left or right edge of a run arena during a fight. Solid to normal
## movement: the fighter clamps itself to it, like platforms and ledges it's
## custom, not physics. A fighter in hitstun or tumble that reaches it is
## zapped and bounces back, unless the launch is strong or its damage high
## (CombatRules.barrier_ko_speed / barrier_ko_percent): then it goes through
## and CombatWorld KOs it. Player and enemies alike. When the arena is cleared
## the room sets `open`, and the barrier is an exit: no clamp, no KO.
##
## The node's x is the barrier line. It covers `bottom`..`top` meters relative
## to the node; above or below that it does nothing.

## Which edge: -1 = left edge (blocks going left), 1 = right edge.
@export_enum("Left:-1", "Right:1") var side := 1:
	set(v):
		side = v
		_update_look()
## Lowest point it covers, meters relative to the node.
@export var bottom := -12.0:
	set(v):
		bottom = v
		_update_look()
## Highest point it covers, meters relative to the node.
@export var top := 24.0:
	set(v):
		top = v
		_update_look()
## A fighter's center stops this far inside the line (meters), so its body
## doesn't poke through.
@export var inset := 0.4
## Open = an exit: fighters walk through and nobody is KO'd by it.
@export var open := false:
	set(v):
		open = v
		_update_look()

var _mesh: MeshInstance3D


func _ready() -> void:
	add_to_group(&"side_barriers")
	_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 0.8, 1.0, 0.22)
	box.material = mat
	_mesh.mesh = box
	add_child(_mesh, false, Node.INTERNAL_MODE_FRONT)
	_update_look()


func _update_look() -> void:
	if _mesh == null:
		return
	(_mesh.mesh as BoxMesh).size = Vector3(0.12, top - bottom, 1.6)
	_mesh.position = Vector3(0.0, (top + bottom) * 0.5, 0.0)
	_mesh.visible = not open


## The barrier line (world x, meters).
func line_x() -> float:
	return global_position.x


## Furthest a fighter's center may go while the barrier is closed.
func limit_x() -> float:
	return line_x() - side * inset


## True if world height `y` is inside what the barrier covers.
func covers(y: float) -> bool:
	var base := global_position.y
	return y >= base + bottom and y <= base + top


## True if `pos` is on the far (outside) side of the line.
func is_past(pos: Vector3) -> bool:
	return (pos.x - line_x()) * side > 0.0
