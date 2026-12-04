class_name HitSpark
extends Node3D
## White-and-yellow faceted hit spark (STYLE.md Effects): an impact star of
## spikes, a quick bloom and a ring of shards flying off, all from simple
## low-poly meshes with flat unshaded colors. Size scales with damage.
##
## Visual only. Whether one spawns is decided in physics (CombatWorld.hit_landed
## through Juice); it animates in _process and frees itself. The spike pattern
## is fixed, turned to the hit's launch direction: no random numbers.

const SPIKES := 8
const SHARDS := 6
const CORE_COLOR := Color(1.0, 1.0, 0.95)
const SPIKE_COLOR := Color(1.0, 0.86, 0.25)

## Meters across at full size.
var size := 0.8
## Frames the spark lasts at full speed.
var lifetime := 14
## Tint mixed into both colors (white = none). Shield hits use a pale blue.
var tint := Color.WHITE
## Radians: the star and shards turn to this (the hit's launch direction).
var turn := 0.0
## Optional: slows the spark with the room's slow motion.
var clock: SlowMotion

var _t := 0.0  # frames
var _core := MeshInstance3D.new()
var _spikes: Array[MeshInstance3D] = []
var _shards: Array[MeshInstance3D] = []
var _core_mat := StandardMaterial3D.new()
var _spike_mat := StandardMaterial3D.new()


## Adds a spark under `parent` at `point`. `damage` sets the size through
## `settings`; `angle_deg` turns the pattern (0 = right).
static func spawn(parent: Node, point: Vector3, damage: float, angle_deg: float, settings: JuiceSettings,
		shielded := false, slow: SlowMotion = null) -> HitSpark:
	var s := HitSpark.new()
	s.size = size_for(damage, settings) * (settings.shield_spark_scale if shielded else 1.0)
	s.lifetime = maxi(settings.spark_frames, 1)
	s.tint = settings.shield_spark_color if shielded else Color.WHITE
	s.turn = deg_to_rad(angle_deg)
	s.clock = slow
	s.process_mode = Node.PROCESS_MODE_PAUSABLE  # holds still in pause / frame advance
	parent.add_child(s)
	s.global_position = point
	return s


## Spark size in meters for `damage`.
static func size_for(damage: float, settings: JuiceSettings) -> float:
	return minf(settings.spark_size_base + damage * settings.spark_size_per_damage, settings.spark_size_max)


func _ready() -> void:
	_setup_mat(_core_mat, CORE_COLOR * tint)
	_setup_mat(_spike_mat, SPIKE_COLOR * tint)
	var core_mesh := SphereMesh.new()  # few segments = visible facets
	core_mesh.radius = 0.5
	core_mesh.height = 1.0
	core_mesh.radial_segments = 6
	core_mesh.rings = 3
	_core.mesh = core_mesh
	_core.material_override = _core_mat
	_add(_core)
	var spike_mesh := PrismMesh.new()  # a thin triangle pointing out
	spike_mesh.size = Vector3(0.16, 0.5, 0.05)
	for i in SPIKES:
		var m := MeshInstance3D.new()
		m.mesh = spike_mesh
		m.material_override = _spike_mat
		_add(m)
		_spikes.append(m)
	var shard_mesh := BoxMesh.new()
	shard_mesh.size = Vector3(0.07, 0.07, 0.07)
	for i in SHARDS:
		var m := MeshInstance3D.new()
		m.mesh = shard_mesh
		m.material_override = _spike_mat
		_add(m)
		_shards.append(m)
	_pose()


func _process(delta: float) -> void:
	_t += delta * 60.0 * (clock.visual_scale() if clock != null else 1.0)
	if _t >= lifetime:
		queue_free()
		return
	_pose()


func _pose() -> void:
	var k := clampf(_t / float(lifetime), 0.0, 1.0)
	# Impact star: spikes shoot out fast, then thin away. Alternating lengths.
	var burst := 1.0 - pow(1.0 - minf(k * 2.2, 1.0), 3.0)
	var fade := 1.0 - k
	for i in SPIKES:
		var a := turn + TAU * float(i) / SPIKES
		var long := 1.0 if i % 2 == 0 else 0.6
		var reach := size * long * burst * (1.0 - 0.5 * k)
		var spike := _spikes[i]
		spike.rotation = Vector3(0.0, 0.0, a - PI * 0.5)  # prism points along +y
		spike.scale = Vector3(maxf(fade, 0.05) * size, maxf(reach * 2.0, 0.01), 1.0)
		spike.position = Vector3(cos(a), sin(a), 0.0) * (size * 0.25 + reach * 0.5)
	# Bloom: the core swells, then shrinks.
	var bloom := sin(minf(k * 1.6, 1.0) * PI)
	_core.scale = Vector3.ONE * maxf(size * (0.35 + 0.5 * bloom), 0.01)
	# Shards: fly out after the star, between the spikes.
	for i in SHARDS:
		var a := turn + TAU * (float(i) + 0.5) / SHARDS
		var r := size * (0.3 + 1.1 * k)
		_shards[i].position = Vector3(cos(a), sin(a), 0.0) * r
		_shards[i].rotation = Vector3(k * 6.0, k * 4.0 + i, 0.0)
		_shards[i].visible = k > 0.25
	_core_mat.albedo_color = Color(_core_mat.albedo_color, fade)
	_spike_mat.albedo_color = Color(_spike_mat.albedo_color, fade)


func _add(m: MeshInstance3D) -> void:
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


static func _setup_mat(mat: StandardMaterial3D, c: Color) -> void:
	mat.albedo_color = c
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 2
