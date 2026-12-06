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
## Pylons, plates, exit arrows and field bolts (visual only).
var _deco: Node3D
var _pylons: Array[Node3D] = []
var _arrows: Array[Node3D] = []
var _bolts: MeshInstance3D
var _field_mat: StandardMaterial3D
## Shown sink amount: 0 = pylons up (field on), 1 = sunk into their plates.
var _sink := 0.0
## Field colour (corporate cyan; the hazard that bounces you), see
## assets/concepts/misc/barriers.jpg.
const FIELD_COLOR := Color(0.3, 0.9, 1.0, 0.2)
const BOLT_COLOR := Color(0.75, 1.0, 1.0, 0.9)
## Pylon depth offsets (meters, toward and away from the camera); the field
## spans between them.
const PYLON_Z := 1.05
## How far the pylons sink when the barrier opens (their height plus a bit).
const SINK_DEPTH := 3.2
## Where the floor is under the pylons, relative to the node (arenas sit at 0).
const FLOOR_Y := 0.0


func _ready() -> void:
	add_to_group(&"side_barriers")
	_mesh = MeshInstance3D.new()
	var box := BoxMesh.new()
	_field_mat = StandardMaterial3D.new()
	_field_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_field_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_field_mat.albedo_color = FIELD_COLOR
	_field_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	box.material = _field_mat
	_mesh.mesh = box
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh, false, Node.INTERNAL_MODE_FRONT)
	_deco = Node3D.new()
	add_child(_deco, false, Node.INTERNAL_MODE_FRONT)
	_build_deco()
	_sink = 1.0 if open else 0.0
	_update_look()


## Pylons on floor plates front and back, an exit arrow by each plate, and
## the bolt mesh. Built once; the pylons are mirrored so their emitter strip
## faces into the arena.
func _build_deco() -> void:
	for z in [PYLON_Z, -PYLON_Z]:
		var plate := PropKit.piece(&"barrier", &"Plate")
		if plate != null:
			plate.position = Vector3(0.0, FLOOR_Y + 0.004, z)
			_deco.add_child(plate)
		var pylon := PropKit.piece(&"barrier", &"Pylon")
		if pylon == null:
			pylon = _fallback_post()
		pylon.scale = Vector3(-side, 1.0, 1.0)
		pylon.position = Vector3(0.0, FLOOR_Y, z)
		_deco.add_child(pylon)
		_pylons.append(pylon)
	var arrow := PropKit.piece(&"barrier", &"Arrow")
	if arrow != null:
		arrow.scale = Vector3(side * 1.6, 1.6, 1.6)
		arrow.position = Vector3(-side * 1.2, FLOOR_Y + 0.6, -0.9)
		_deco.add_child(arrow)
		_arrows.append(arrow)
	_bolts = MeshInstance3D.new()
	_bolts.mesh = ImmediateMesh.new()
	_bolts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = BOLT_COLOR
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bolts.material_override = m
	_deco.add_child(_bolts)


## A plain post if the prop kit isn't there (keeps the barrier readable).
func _fallback_post() -> Node3D:
	var post := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.6, 3.0, 0.6)
	post.mesh = b
	post.position.y = 1.5
	var holder := Node3D.new()
	holder.add_child(post)
	return holder


## Visual only: the pylons sink or rise toward `open`, the field shimmers and
## crackles (render clock; the bolt shapes come from a hash of the time step,
## no randomness).
func _process(delta: float) -> void:
	if _field_mat == null:
		return
	var target := 1.0 if open else 0.0
	_sink = move_toward(_sink, target, delta * 1.6)
	_place_pylons()
	var t := Time.get_ticks_msec() * 0.001
	_field_mat.albedo_color.a = FIELD_COLOR.a * (0.75 + 0.25 * sin(t * 3.0)) * (1.0 - _sink)
	_draw_bolts(int(t * 14.0))


func _place_pylons() -> void:
	for p in _pylons:
		p.position.y = FLOOR_Y - SINK_DEPTH * _sink
		p.visible = _sink < 0.999
	for a in _arrows:
		a.visible = _sink > 0.5
	_mesh.visible = _sink < 0.999


## A few jagged cyan bolts across the field between the pylons (low on the
## field, where the pylons are, plus a couple higher up).
func _draw_bolts(step: int) -> void:
	var im := _bolts.mesh as ImmediateMesh
	im.clear_surfaces()
	if _sink > 0.6:
		return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var lift := -SINK_DEPTH * _sink
	for k in 4:
		var y0 := FLOOR_Y + 0.8 + _hash(step, k, 0) * (3.4 if k < 3 else top * 0.4) + lift
		var prev := Vector3(0.0, y0, -PYLON_Z)
		var segs := 6
		for i in range(1, segs + 1):
			var z := -PYLON_Z + 2.0 * PYLON_Z * i / segs
			var y := y0 + (_hash(step, k, i) - 0.5) * 0.7
			var cur := Vector3(0.0, y, z)
			_quad(im, prev, cur, 0.035)
			prev = cur
	im.surface_end()


## A thin flat strip from a to b (in the YZ plane, facing the camera side).
static func _quad(im: ImmediateMesh, a: Vector3, b: Vector3, w: float) -> void:
	var up := Vector3(0.0, w, 0.0)
	for v in [a - up, b - up, b + up, a - up, b + up, a + up]:
		im.surface_add_vertex(v)


## 0..1 from integers (deterministic, for the bolt shapes).
static func _hash(a: int, b: int, c: int) -> float:
	var h := (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h) % 10007) / 10007.0


func _update_look() -> void:
	if _mesh == null:
		return
	(_mesh.mesh as BoxMesh).size = Vector3(0.06, top - bottom, 1.9)  # inside the floor depth (2 m)
	_mesh.position = Vector3(0.0, (top + bottom) * 0.5, 0.0)
	for p in _pylons:
		p.scale = Vector3(-side, 1.0, 1.0)
	if not is_inside_tree() or Engine.is_editor_hint():
		_sink = 1.0 if open else 0.0
	_place_pylons()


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
