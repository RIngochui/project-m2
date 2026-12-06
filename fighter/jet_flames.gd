class_name JetFlames
extends BoneAttachment3D
## Visual only: cyan jetpack thruster flames (docs/STYLE.md, Effects) on a
## model with a "jetpack" bone (Jax), lit during special moves. Two faceted
## teardrops hang from the nozzles and follow the bone (so the pose's lean
## aims them); mild thrust while a special winds up, full boost (longer
## flames plus a trail of grey-blue puffs) while it moves fast. Reads the
## fighter's state, never writes it. The flicker runs on the render clock and
## the puffs are spawned on physics ticks; no randomness anywhere.

const BONE := &"jetpack"
## Nozzle bottoms in the jetpack bone's space (meters; make_jax.py puts them
## at Blender (-0.29, +-0.17, 0.93), the bone head at (-0.25, 0, 1.0)).
const NOZZLES: Array[Vector3] = [Vector3(-0.04, -0.07, 0.17), Vector3(-0.04, -0.07, -0.17)]
const CYAN := Color("3FE6F0")
const CORE := Color("C3FBFA")
const SMOKE := Color("8FA3B5")
## Flame length (meters, before body scale) at full intensity, and its width.
const LENGTH := 1.25
const WIDTH := 0.13
## Intensity during a special that isn't moving fast, and at full boost.
const THRUST := 0.45
const BOOST := 1.0
## Always burning at least this hard during Overdrive (a power core boost).
const OVERDRIVE := 0.7
## A special moving at least this fast (units/frame) is at full boost.
const BOOST_SPEED := 1.8
## Full boost drops a smoke puff from each nozzle every this many ticks.
const PUFF_EVERY := 3

var fighter: Fighter
## Shown intensity (0..1), eased toward thrust() each render frame.
var intensity := 0.0
var _flames: Array[Node3D] = []
var _ticks := 0


## Adds flames to `model` if it has a jetpack bone. Returns them, or null.
static func attach_to(model: Node, f: Fighter) -> JetFlames:
	for n in model.find_children("*", "Skeleton3D", true, false):
		var sk := n as Skeleton3D
		if sk.find_bone(BONE) < 0:
			continue
		var jf := JetFlames.new()
		jf.name = "JetFlames"
		jf.bone_name = BONE
		jf.fighter = f
		sk.add_child(jf)
		return jf
	return null


## How hard the jetpack fires for `f` right now (0 = off): THRUST during a
## special move, BOOST while that special moves at BOOST_SPEED or more, and
## at least OVERDRIVE during Overdrive.
static func thrust(f: Fighter) -> float:
	if f == null:
		return 0.0
	var base := OVERDRIVE if f.power_frames > 0 else 0.0
	if f.current_move == null or not (f.state == &"attack" or f.state == &"air_attack"):
		return base
	if not String(f.current_move.id).begins_with("special_"):
		return base
	return BOOST if f.vel.length() >= BOOST_SPEED else maxf(THRUST, base)


func _ready() -> void:
	process_physics_priority = 1001  # after the fighters and their FighterVisual
	var outer := _material(Color(CYAN, 0.8), true)
	var inner := _material(CORE, false)
	var mesh := _teardrop()
	for p in NOZZLES:
		var holder := Node3D.new()
		holder.position = p
		add_child(holder)
		for layer in [[outer, 1.0, 1.0], [inner, 0.5, 0.62]]:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = layer[0]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.scale = Vector3(layer[1], layer[2], layer[1])
			holder.add_child(mi)
		holder.visible = false
		_flames.append(holder)


func _process(delta: float) -> void:
	var target := thrust(fighter)
	intensity = lerpf(intensity, target, minf(1.0, delta * (24.0 if target > intensity else 12.0)))
	var on := intensity > 0.03 and fighter != null and fighter.state != &"ko"
	var t := Time.get_ticks_msec() * 0.001
	for i in _flames.size():
		var h := _flames[i]
		h.visible = on
		if not on:
			continue
		var flicker := 1.0 + 0.12 * sin(t * 45.0 + i * 1.7) + 0.06 * sin(t * 97.0 + i * 0.6)
		var w := WIDTH * (0.75 + 0.35 * intensity)
		h.scale = Vector3(w, LENGTH * intensity * flicker, w)


func _physics_process(_delta: float) -> void:
	_ticks += 1
	if thrust(fighter) < BOOST or _ticks % PUFF_EVERY != 0 or fighter.get_parent() == null:
		return
	for p in NOZZLES:
		var at := global_transform * (p + Vector3(0.0, -0.25, 0.0))
		var puff := Puff.new()
		puff.mesh = _puff_mesh()
		puff.material_override = _material(Color(SMOKE, 0.7), true)
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fighter.get_parent().add_child(puff)
		puff.global_position = at


## A faceted teardrop, nozzle at the origin, tip at y = -1, 1 wide.
static func _teardrop() -> ArrayMesh:
	var sides := 6
	var rings := [[0.0, 0.55], [-0.28, 1.0], [-0.6, 0.6]]  # [y, radius]
	var tip := Vector3(0.0, -1.0, 0.0)
	var top := Vector3(0.0, 0.0, 0.0)
	var pts: Array = []
	for r in rings:
		var ring: Array[Vector3] = []
		for k in sides:
			var a := TAU * k / sides
			ring.append(Vector3(cos(a) * r[1] * 0.5, r[0], sin(a) * r[1] * 0.5))
		pts.append(ring)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in sides:
		var n := (k + 1) % sides
		st.add_vertex(top); st.add_vertex(pts[0][n]); st.add_vertex(pts[0][k])
		for j in rings.size() - 1:
			var a: Array = pts[j]
			var b: Array = pts[j + 1]
			st.add_vertex(a[k]); st.add_vertex(a[n]); st.add_vertex(b[n])
			st.add_vertex(a[k]); st.add_vertex(b[n]); st.add_vertex(b[k])
		var last: Array = pts[-1]
		st.add_vertex(last[k]); st.add_vertex(last[n]); st.add_vertex(tip)
	return st.commit()


static func _puff_mesh() -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	s.radial_segments = 6
	s.rings = 3
	return s


static func _material(c: Color, transparent: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED  # the model is mirrored by facing
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## A grey-blue smoke puff: grows, drifts up, fades, frees itself (visual only).
class Puff extends MeshInstance3D:
	const LIFE := 0.4
	var age := 0.0

	func _process(delta: float) -> void:
		age += delta
		var k := age / LIFE
		if k >= 1.0:
			queue_free()
			return
		scale = Vector3.ONE * lerpf(0.12, 0.38, k)
		position.y += delta * 0.6
		var m := material_override as StandardMaterial3D
		m.albedo_color.a = 0.7 * (1.0 - k)
