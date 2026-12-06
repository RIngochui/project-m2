class_name PowerCore
extends Node3D
## A rooftop arena event (RunRules core_*): a breakable orb that floats over
## the arena on a looping path. The player's attacks chip it (one hit per
## hitbox group per move, like hitting a fighter); at core_hp damage it
## breaks and the RunRoom gives the player Overdrive. If it isn't broken
## within core_life frames (or the arena is cleared first) it escapes up and
## out. Enemies never hit it.
##
## Gameplay: step() once per fight tick from the RunRoom, after the
## CombatWorld (so the player's hitboxes are this tick's). Position, damage
## and state are plain numbers advanced by frames; the path is a Lissajous
## loop whose phases come from the arena's seeded rng. Visuals animate in
## _process from `state`, `frame` and `hp_left` and never feed back.

## Hit by the player: damage dealt (after multipliers), at `point`.
signal hit(damage: float, point: Vector3)
signal broken
signal escaped

const ARRIVE := &"arrive"
const FLOAT := &"float"
const BROKEN := &"broken"
const LEAVING := &"leaving"
const GONE := &"gone"
## Frames it takes to float in (not hittable yet) and to fly out.
const ARRIVE_FRAMES := 30
const LEAVE_FRAMES := 50

const CORE := Color("FFF4B8")
const GLOW := Color("FEC93A")
const SHELL := Color("3FE6F0")

var rules: RunRules
var state: StringName = ARRIVE
## Frames since it appeared.
var frame := 0
var hp_left := 30.0
## Path center and half-extents (meters), and the two phases.
var center := Vector2.ZERO
var extent := Vector2.ONE
var _phase := Vector2.ZERO
## Push from hits (meters) and its velocity, decaying.
var _push := Vector2.ZERO
var _push_vel := Vector2.ZERO
var _state_frame := 0
## Hit keys already counted: "move id:start tick:group".
var _hit_keys := {}

var _shell: MeshInstance3D
var _core: MeshInstance3D
var _ring: MeshInstance3D
var _flash := 0.0


## Sets the path from the arena's camera bounds (meters) and `rng`.
func setup(r: RunRules, bounds: Rect2, rng: RandomNumberGenerator) -> void:
	rules = r
	hp_left = r.core_hp
	extent = Vector2(minf(r.core_range.x, bounds.size.x * 0.5 - 2.0), minf(r.core_range.y, bounds.size.y * 0.25))
	center = Vector2(bounds.get_center().x, r.core_height)  # arena floors sit at y 0
	center.y = minf(center.y, bounds.end.y - extent.y - 1.0)
	_phase = Vector2(rng.randf() * TAU, rng.randf() * TAU)
	global_position = _path_point()


## True while the player can hit it.
func hittable() -> bool:
	return state == FLOAT


## One fight tick: move, take the player's hits, count down its life.
func step(player: Fighter, world: CombatWorld) -> void:
	if state == GONE:
		return
	frame += 1
	_state_frame += 1
	_push += _push_vel
	_push_vel *= 0.82
	_push *= 0.96
	match state:
		ARRIVE:
			global_position = _path_point()
			if _state_frame >= ARRIVE_FRAMES:
				_set_state(FLOAT)
		FLOAT:
			global_position = _path_point()
			_take_hits(player, world)
			if state == FLOAT and frame >= rules.core_life:
				escape()
		LEAVING:
			global_position += Vector3(0.0, 0.05 + _state_frame * 0.012, 0.0)
			if _state_frame >= LEAVE_FRAMES:
				_set_state(GONE)
		BROKEN:
			if _state_frame >= LEAVE_FRAMES:
				_set_state(GONE)


## Flies off (time up, or the arena was cleared). No-op once broken or gone.
func escape() -> void:
	if state == ARRIVE or state == FLOAT:
		_set_state(LEAVING)
		escaped.emit()


func _set_state(s: StringName) -> void:
	state = s
	_state_frame = 0


func _path_point() -> Vector3:
	var t := float(frame)
	var x := center.x + extent.x * sin(TAU * t / rules.core_sweep_frames + _phase.x) + _push.x
	var y := center.y + extent.y * sin(TAU * t / rules.core_bob_frames + _phase.y) + _push.y
	return Vector3(x, y, 0.0)


func _take_hits(player: Fighter, world: CombatWorld) -> void:
	if player == null or player.is_ko() or not player.is_attacking():
		return
	var me := CombatShape.circle(Vector2(global_position.x, global_position.y) / Fighter.UNIT,
			rules.core_radius / Fighter.UNIT)
	var start := world.tick - player.state_frame
	for h in player.active_hitboxes():
		var key := "%s:%d:%d" % [player.current_move.id, start, h.group]
		if _hit_keys.has(key):
			continue
		var s := player.hitbox_shape(h)
		if not s.overlaps(me):
			continue
		_hit_keys[key] = true
		var dmg := h.damage * player.stats.damage_dealt_mult
		hp_left -= dmg
		var a := deg_to_rad(Knockback.world_angle(float(h.angle), player.facing))
		_push_vel += Vector2(cos(a), sin(a)) * rules.core_knock
		_flash = 1.0
		hit.emit(dmg, global_position)
		if hp_left <= 0.0:
			hp_left = 0.0
			_set_state(BROKEN)
			broken.emit()
			return


# --- Visuals (render clock; no randomness) ------------------------------------------------

func _ready() -> void:
	_core = _mesh(_ico(1), CORE, false, 0.45)
	_shell = _mesh(_ico(1), Color(SHELL, 0.45), true, 1.0)
	_ring = _mesh(_ring_mesh(), GLOW, false, 1.25)
	_ring.rotation = Vector3(deg_to_rad(70.0), 0.0, 0.0)


func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	_flash = maxf(0.0, _flash - delta * 6.0)
	var r := rules.core_radius if rules != null else 0.7
	var k := 1.0
	match state:
		ARRIVE: k = clampf(_state_frame / float(ARRIVE_FRAMES), 0.0, 1.0)
		BROKEN: k = 0.0
		GONE: k = 0.0
	visible = k > 0.0
	scale = Vector3.ONE * r * (0.6 + 0.4 * k) * (1.0 + 0.15 * _flash)
	var damage := 1.0 - (hp_left / rules.core_hp if rules != null else 1.0)
	_core.rotation.y = t * 2.0
	_shell.rotation = Vector3(t * 0.7, -t * 1.1, 0.0)
	_ring.rotation.y = t * 3.0
	_core.scale = Vector3.ONE * (0.45 + 0.06 * sin(t * 9.0))
	var shell_mat := _shell.material_override as StandardMaterial3D
	shell_mat.albedo_color = Color(SHELL.lerp(Color(1.0, 0.35, 0.3), damage * 0.8), 0.45).lerp(Color.WHITE, _flash)
	var core_mat := _core.material_override as StandardMaterial3D
	core_mat.albedo_color = CORE.lerp(Color.WHITE, _flash)


func _mesh(m: Mesh, c: Color, transparent: bool, s: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.scale = Vector3.ONE * s
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = c
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = mat
	add_child(mi)
	return mi


## A faceted icosphere of radius 1 (flat-shaded triangles).
static func _ico(subdiv: int) -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = []
	for p in [[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
			[t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]]:
		v.append(Vector3(p[0], p[1], p[2]).normalized())
	var f := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var tris: Array = []
	for tri in f:
		tris.append([v[tri[0]], v[tri[1]], v[tri[2]]])
	for i in subdiv:
		var next: Array = []
		for tri in tris:
			var a: Vector3 = tri[0]
			var b: Vector3 = tri[1]
			var c: Vector3 = tri[2]
			var ab := ((a + b) * 0.5).normalized()
			var bc := ((b + c) * 0.5).normalized()
			var ca := ((c + a) * 0.5).normalized()
			next.append_array([[a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]])
		tris = next
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in tris:
		for p in tri:
			st.add_vertex(p)
	st.generate_normals()
	return st.commit()


## A flat faceted ring (radius 1, 12 segments).
static func _ring_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 12
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var o0 := Vector3(cos(a0), 0.0, sin(a0))
		var o1 := Vector3(cos(a1), 0.0, sin(a1))
		var i0 := o0 * 0.82
		var i1 := o1 * 0.82
		for p in [o0, o1, i1, o0, i1, i0]:
			st.add_vertex(p)
	return st.commit()
