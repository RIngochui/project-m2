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
## Emitter posts and field stripes (visual only).
var _deco: Node3D
var _field_mat: StandardMaterial3D
## Field colour (corporate cyan-white; the hazard that bounces you).
const FIELD_COLOR := Color(0.55, 0.85, 1.0, 0.16)
const STRIPE_COLOR := Color(0.75, 0.95, 1.0, 0.35)
const POST_COLOR := Color(0.16, 0.17, 0.2)


func _ready() -> void:
	add_to_group(&"side_barriers")
	_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	_field_mat = StandardMaterial3D.new()
	_field_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_field_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_field_mat.albedo_color = FIELD_COLOR
	box.material = _field_mat
	_mesh.mesh = box
	add_child(_mesh, false, Node.INTERNAL_MODE_FRONT)
	_deco = Node3D.new()
	add_child(_deco, false, Node.INTERNAL_MODE_FRONT)
	_update_look()


## Rebuilds the posts and stripes for the current extent.
func _build_deco() -> void:
	if _deco == null:
		return
	for c in _deco.get_children():
		c.free()
	var stripe_mat := StandardMaterial3D.new()
	stripe_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	stripe_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stripe_mat.albedo_color = STRIPE_COLOR
	var y := ceilf(bottom)
	while y < top:
		var s := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.16, 0.05, 1.62)
		b.material = stripe_mat
		s.mesh = b
		s.position = Vector3(0, y, 0)
		_deco.add_child(s)
		y += 0.9
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = POST_COLOR
	var light_mat := StandardMaterial3D.new()
	light_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light_mat.albedo_color = Color(0.6, 0.95, 1.0)
	for z in [-0.85, 0.85]:
		var post := MeshInstance3D.new()
		var pb := BoxMesh.new()
		pb.size = Vector3(0.35, 1.3, 0.3)
		pb.material = post_mat
		post.mesh = pb
		post.position = Vector3(0, 0.65, z)
		_deco.add_child(post)
		var lamp := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.38, 0.12, 0.33)
		lb.material = light_mat
		lamp.mesh = lb
		lamp.position = Vector3(0, 1.2, z)
		_deco.add_child(lamp)


## Visual only: the field shimmers (time-based, no randomness).
func _process(_delta: float) -> void:
	if _field_mat == null or open:
		return
	var t := Time.get_ticks_msec() * 0.001
	_field_mat.albedo_color.a = FIELD_COLOR.a * (0.8 + 0.2 * sin(t * 3.0))


func _update_look() -> void:
	if _mesh == null:
		return
	(_mesh.mesh as BoxMesh).size = Vector3(0.12, top - bottom, 1.6)
	_mesh.position = Vector3(0.0, (top + bottom) * 0.5, 0.0)
	_mesh.visible = not open
	_build_deco()
	_deco.visible = not open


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
