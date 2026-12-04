class_name KoEffect
extends Node3D
## Blast-zone KO burst: a flash and a beam shooting back into the room from
## where the fighter left, pulled onto the screen edge so it is always seen.
##
## Visual only. The KO itself (decision, respawn timing) is frame-counted in
## CombatWorld and Fighter during physics; this node only animates in _process
## (wall-clock time is fine here) and frees itself. Nothing reads it.
## With a SlowMotion clock it slows down with the fight. It stays inside the
## camera's current view (FightCamera.view_rect), whatever the zoom.

## Seconds the effect lasts. Visual only.
const LIFETIME := 0.7
## Burst radius at the end, meters.
const BURST_RADIUS := 2.6
## Beam length and thickness, meters.
const BEAM_LENGTH := 14.0
const BEAM_WIDTH := 0.7
## Distance kept from the screen edge, meters at the gameplay plane.
const EDGE_MARGIN := 0.8
const COLOR := Color(1.0, 0.82, 0.3, 0.9)

var _t := 0.0
var _point := Vector3.ZERO
## Unit vector from the exit point back into the room.
var _inward := Vector3.LEFT
var _camera: Camera3D
var _clock: SlowMotion
var _burst := MeshInstance3D.new()
var _beam := MeshInstance3D.new()
var _mat := StandardMaterial3D.new()


## Adds a KO effect under `parent` for a fighter that left at `point` through
## `side` (&"left", &"right", &"bottom", &"top"). `camera` (optional) is used
## to keep the effect on screen; `clock` (optional) slows it with slow motion.
static func spawn(parent: Node, point: Vector3, side: StringName, camera: Camera3D,
		clock: SlowMotion = null) -> KoEffect:
	var e := KoEffect.new()
	e._point = point
	e._camera = camera
	e._clock = clock
	match side:
		&"left":
			e._inward = Vector3.RIGHT
		&"right":
			e._inward = Vector3.LEFT
		&"bottom":
			e._inward = Vector3.UP
		_:
			e._inward = Vector3.DOWN
	parent.add_child(e)
	return e


func _ready() -> void:
	_mat.albedo_color = COLOR
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.no_depth_test = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	_burst.mesh = sphere
	_burst.material_override = _mat
	_burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_burst)
	var box := BoxMesh.new()
	var horizontal := absf(_inward.x) > 0.5
	box.size = Vector3(BEAM_LENGTH, BEAM_WIDTH, BEAM_WIDTH) if horizontal else Vector3(BEAM_WIDTH, BEAM_LENGTH, BEAM_WIDTH)
	_beam.mesh = box
	_beam.material_override = _mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)
	_place()


func _process(delta: float) -> void:
	_t += delta * (_clock.visual_scale() if _clock != null else 1.0)
	if _t >= LIFETIME:
		queue_free()
		return
	_place()


func _place() -> void:
	var k := clampf(_t / LIFETIME, 0.0, 1.0)
	var grow := 1.0 - pow(1.0 - k, 3.0)  # ease out
	global_position = _on_screen(_point)
	_burst.scale = Vector3.ONE * lerpf(0.3, BURST_RADIUS, grow)
	_beam.position = _inward * BEAM_LENGTH * 0.5 * grow
	_beam.scale = Vector3.ONE - _inward.abs() * (1.0 - maxf(grow, 0.05))  # grows along the beam only
	_mat.albedo_color = Color(COLOR, COLOR.a * (1.0 - k))


func _on_screen(p: Vector3) -> Vector3:
	if _camera == null or not is_instance_valid(_camera):
		return p
	return on_screen(p, FightCamera.view_rect(_camera))


## `p` clamped into `view` (the camera's view of the gameplay plane, z = 0),
## EDGE_MARGIN in from its edges. Pure.
static func on_screen(p: Vector3, view: Rect2) -> Vector3:
	var inner := view.grow(-EDGE_MARGIN)
	if inner.size.x < 0.0 or inner.size.y < 0.0:
		inner = Rect2(view.get_center(), Vector2.ZERO)
	return Vector3(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y), 0.0)
