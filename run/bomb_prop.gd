class_name BombProp
extends Node3D
## The bomb in a defusal arena: a box truck full of charges wired to a timer
## (assets/models/bomb_truck.glb, built by tools/blender/make_bomb_truck.py
## from assets/concepts/bomb/). Visual only; RunRoom owns the timer and sets
## `frames_left` / `state` / `fuse` / `blast_radius` each tick.
##
## The states follow the concept sheet: the side doors swing open on the
## cargo when the fight starts (armed, green timer), the last 10 seconds turn
## the timer red, glow the cargo and shake the truck, the fuse grows a
## cracked glowing core (charge-up), then a white flash, a spiky blast out to
## `blast_radius`, smoke and debris, and the burnt wreck stays behind. The
## effects are faceted shapes built here (docs/STYLE.md: effects are made in
## Godot). Animation runs on the render clock and index-based hashes: no
## randomness, nothing read back by gameplay.

const TRUCK := preload("res://assets/models/bomb_truck.glb")
## Truck size (the model is a full-size 5.3 m truck; this keeps it from
## crowding small floor blocks next to 1.75 m enemies).
const TRUCK_SCALE := 0.85
## The truck sits this far behind the prop (meters, z), so its near side is
## just behind the floor's back edge and the fight plane stays clear.
const TRUCK_Z := -1.1
## Timer screen and cargo centre in truck space (make_bomb_truck.py SCREEN,
## converted to Godot axes).
const SCREEN := Vector3(-0.46, 2.2, -0.78)
const CARGO := Vector3(-0.9, 1.9, -0.2)
## How far the side doors swing open (degrees): folded back along the sides,
## so they don't hide the cargo from an angle or poke into the fight plane.
const DOOR_OPEN := 155.0
## The fireball stops growing at this radius (m); past it the blast is a
## see-through shock sphere out to the room's reach.
const FIREBALL_MAX := 4.5
## Concrete pad under the truck (the floor is only 2 m deep).
const PAD_COLOR := Color(0.33, 0.33, 0.34)
const RED := Color(1.0, 0.18, 0.12)
const GREEN := Color(0.3, 1.0, 0.45)
const SMOKE_COLOR := Color(0.55, 0.6, 0.65)
const DEBRIS_COLOR := Color(0.42, 0.36, 0.32)
const BLAST_YELLOW := Color(1.0, 0.85, 0.3)
const BLAST_ORANGE := Color(1.0, 0.52, 0.18)
## Smoke columns rising from the wreck (truck space) and puffs per column.
const SMOKE_SOURCES := [Vector3(-1.4, 2.4, 0.0), Vector3(1.5, 2.0, 0.1)]
const COLUMN_PUFFS := 7
const COLUMN_PERIOD := 3.2
const BURST_PUFFS := 12
const DEBRIS := 20

## Frames left on the timer (set by the room).
var frames_left := 0
## &"armed", &"defused", &"fuse", &"blast" or &"exploded".
var state: StringName = &"armed"
## 0..1 through the fuse.
var fuse := 0.0
## Blast front radius in meters (world), set by the room.
var blast_radius := 0.0

var _truck: Node3D
var _parts: Array[MeshInstance3D] = []  # everything but the wreck
var _wreck: Node3D
var _door_rear: Node3D
var _door_front: Node3D
var _cargo: MeshInstance3D
var _beacon_mat: StandardMaterial3D
var _readout: Label3D
var _glow: StandardMaterial3D
var _cargo_glow: StandardMaterial3D
var _charge: Node3D
var _flash: MeshInstance3D
var _flash_mat: StandardMaterial3D
var _burst: MeshInstance3D
var _burst_mat: StandardMaterial3D
var _shock: MeshInstance3D
var _shock_mat: StandardMaterial3D
var _puffs: Array[MeshInstance3D] = []
var _debris: Array[MeshInstance3D] = []
var _debris_vel: Array[Vector3] = []
var _door := 0.0
var _t := 0.0
var _blast_t := -1.0
var _fade := 1.0


func _ready() -> void:
	_build_pad()
	_truck = TRUCK.instantiate()
	_truck.position.z = TRUCK_Z
	_truck.scale = Vector3.ONE * TRUCK_SCALE
	add_child(_truck)
	if DisplayServer.get_name() != "headless":
		FighterVisual.new().apply_toon(_truck)  # same toon + outline as the fighters
	_door_rear = _truck.find_child("DoorRear", true, false)
	_door_front = _truck.find_child("DoorFront", true, false)
	_cargo = _truck.find_child("Cargo", true, false)
	_wreck = _truck.find_child("Wreck", true, false)
	_wreck.visible = false
	for n in _truck.find_children("*", "MeshInstance3D", true, false):
		if n != _wreck:
			_parts.append(n)
	var beacon := _truck.find_child("Beacon", true, false) as MeshInstance3D
	var src := beacon.get_active_material(0)
	_beacon_mat = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
	beacon.set_surface_override_material(0, _beacon_mat)
	_glow = _emissive(Color(1, 1, 1), Color(1.0, 0.95, 0.8))
	_cargo_glow = _emissive(Color(0, 0, 0), Color(1.0, 0.45, 0.15))
	_cargo_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD  # adds glow, keeps the crates' colours
	_readout = Label3D.new()
	_readout.font_size = 80
	_readout.pixel_size = 0.005
	_readout.outline_size = 0
	_readout.modulate = GREEN
	_readout.position = SCREEN
	_truck.add_child(_readout)
	_build_effects()


func _build_pad() -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(5.6, 1.2, 1.9)
	mi.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = PAD_COLOR
	mi.material_override = m
	mi.position = Vector3(0, -0.62, TRUCK_Z - 0.05)
	add_child(mi)


func _emissive(albedo: Color, emission: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = emission
	return m


func _fx_mat(c: Color, unshaded: bool, vertex_color := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = vertex_color
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


func _fx(mesh: Mesh, mat: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	parent.add_child(mi)
	return mi


func _build_effects() -> void:
	# 1. Charge-up: a glowing core inside a red shell with cracks (missing faces).
	_charge = Node3D.new()
	_charge.position = CARGO
	_charge.visible = false
	_truck.add_child(_charge)
	var core := _fx(_flat_mesh(_ico(1)), _fx_mat(Color(1.0, 0.92, 0.55), true), _charge)
	core.scale = Vector3.ONE * 0.86
	core.visible = true
	var shell := _ico(1)
	var cracked := PackedVector3Array()
	for i in shell.size() / 3:
		if i % 3 != 0 and i % 7 != 2:
			cracked.append_array(shell.slice(i * 3, i * 3 + 3))
	var shell_mat := _fx_mat(Color(0.85, 0.28, 0.16), false)
	shell_mat.emission_enabled = true
	shell_mat.emission = Color(0.6, 0.15, 0.05)
	_fx(_flat_mesh(cracked), shell_mat, _charge).visible = true
	# 2. White flash.
	_flash_mat = _fx_mat(Color(1, 1, 1), true)
	_flash = _fx(_flat_mesh(_ico(2)), _flash_mat)
	_flash.position = Vector3(0, 1, 0)
	# 3. Expanding blast: an orange ball covered in yellow/orange spikes.
	_burst_mat = _fx_mat(Color(1, 1, 1, 0.9), true, true)
	_burst = _fx(_burst_mesh(), _burst_mat)
	_burst.position = Vector3(0, 1, 0)
	_shock_mat = _fx_mat(Color(1.0, 0.8, 0.45, 0.3), true)
	_shock = _fx(_flat_mesh(_ico(2)), _shock_mat)
	_shock.position = Vector3(0, 1, 0)
	# 4. Smoke puffs (burst + columns) and 5. debris shards.
	var puff := _flat_mesh(_ico(1))
	for i in BURST_PUFFS + COLUMN_PUFFS * SMOKE_SOURCES.size():
		_puffs.append(_fx(puff, _fx_mat(SMOKE_COLOR, false)))
	var shard := _flat_mesh(_tetra())
	for i in DEBRIS:
		var d := _fx(shard, _fx_mat(DEBRIS_COLOR.lerp(Color(0.2, 0.2, 0.22), _h(i, 9)), false))
		d.scale = Vector3.ONE * lerpf(0.12, 0.26, _h(i, 3))
		_debris.append(d)
		_debris_vel.append(Vector3.ZERO)


## Visual update; the render clock only drives looks.
func _process(delta: float) -> void:
	if _truck == null:
		return
	_t += delta
	_door = move_toward(_door, 1.0, delta * 2.0)
	var swing := deg_to_rad(DOOR_OPEN) * ease(_door, -2.0)
	_door_rear.rotation.y = -swing
	_door_front.rotation.y = swing
	var shake := 0.0
	match state:
		&"defused":
			_show_readout("SAFE", GREEN)
			_set_beacon(GREEN, true)
			_cargo.material_overlay = null
		&"fuse":
			_show_readout("0:00", RED if fmod(_t * 8.0, 1.0) < 0.5 else Color(1, 1, 1))
			_set_beacon(Color(1, 1, 1), fmod(_t * 14.0, 1.0) < 0.5)
			_glow.emission_energy_multiplier = 0.3 + fuse * 5.0
			for p in _parts:
				p.material_overlay = _glow
			_charge.visible = true
			var pulse := 1.0 + 0.08 * sin(_t * 40.0)
			_charge.scale = Vector3.ONE * lerpf(0.25, 1.15, fuse) * pulse
			_charge.rotation.y = _t * 2.0
			shake = 0.03 + 0.06 * fuse
		&"blast", &"exploded":
			_blast_update(delta)
		_:
			var s := ceili(frames_left / 60.0)
			var last := s <= 10
			_show_readout("%d:%02d" % [s / 60, s % 60], RED if last else GREEN)
			_set_beacon(RED, fmod(_t * (6.0 if last else 2.0), 1.0) < 0.5)
			if last:
				_cargo_glow.emission_energy_multiplier = 0.25 + 0.6 * (0.5 + 0.5 * sin(_t * 12.0))
				_cargo.material_overlay = _cargo_glow
				shake = 0.015
	_truck.position = Vector3(sin(_t * 53.0) * shake, absf(sin(_t * 61.0)) * shake * 0.5, TRUCK_Z)


func _show_readout(text: String, c: Color) -> void:
	_readout.text = text
	_readout.modulate = c


func _set_beacon(c: Color, on: bool) -> void:
	_beacon_mat.albedo_color = c if on else c.darkened(0.7)
	_beacon_mat.emission_enabled = on
	_beacon_mat.emission = c
	_beacon_mat.emission_energy_multiplier = 3.0


# --- Blast ----------------------------------------------------------------------

func _blast_update(delta: float) -> void:
	if _blast_t < 0.0:
		_blast_start()
	_blast_t += delta
	# White flash: a quick ball that swells and fades.
	var ft := _blast_t / 0.22
	_flash.visible = ft < 1.0
	if _flash.visible:
		_flash.scale = Vector3.ONE * lerpf(1.0, 4.5, ft)
		_flash_mat.albedo_color = Color(1, 1, 1, 1.0 - ft * ft)
	# Spiky fireball (capped), and a see-through shock sphere at the room's
	# blast radius; both fade once it's done.
	var r := maxf(blast_radius, 0.01) / maxf(scale.x, 0.01)
	_burst.visible = blast_radius > 0.0 and _fade > 0.0
	_burst.scale = Vector3.ONE * minf(r, FIREBALL_MAX) / 1.4
	_burst.rotation.y = _blast_t * 0.6
	_shock.visible = _burst.visible and r > FIREBALL_MAX
	_shock.scale = Vector3.ONE * r
	if state == &"exploded":
		_fade = maxf(_fade - delta * 2.5, 0.0)
	_burst_mat.albedo_color = Color(1, 1, 1, 0.95 * _fade)
	_shock_mat.albedo_color.a = 0.28 * _fade
	_smoke_update()
	_debris_update(delta)


func _blast_start() -> void:
	_blast_t = 0.0
	for p in _parts:
		p.visible = false
	_readout.visible = false
	_charge.visible = false
	_wreck.visible = true
	_truck.position = Vector3(0, 0, TRUCK_Z)
	for i in DEBRIS:
		var dir := Vector3(_h(i, 1) * 2.0 - 1.0, 0.35 + _h(i, 2), (_h(i, 4) * 2.0 - 1.0) * 0.4).normalized()
		_debris[i].position = Vector3(CARGO.x * 0.5, 1.2, TRUCK_Z * 0.5)
		_debris[i].visible = true
		_debris_vel[i] = dir * lerpf(5.0, 11.0, _h(i, 5))


func _smoke_update() -> void:
	# Burst: big puffs pushed out from the blast, fading over 2.5 s.
	var bt := clampf(_blast_t / 2.5, 0.0, 1.0)
	for i in BURST_PUFFS:
		var p := _puffs[i]
		var dir := Vector3(_h(i, 11) * 2.0 - 1.0, 0.2 + _h(i, 12) * 0.8, (_h(i, 13) * 2.0 - 1.0) * 0.3).normalized()
		p.visible = bt < 1.0
		p.position = Vector3(0, 1, TRUCK_Z * 0.5) + dir * lerpf(1.2, 4.5, ease(bt, 0.4))
		p.scale = Vector3.ONE * lerpf(0.9, 2.2, bt) * lerpf(0.7, 1.2, _h(i, 14))
		(p.material_override as StandardMaterial3D).albedo_color.a = 0.85 * (1.0 - bt)
	# Columns: puffs rising from the wreck on a loop, after the burst clears a bit.
	for c in SMOKE_SOURCES.size():
		var src: Vector3 = SMOKE_SOURCES[c] * TRUCK_SCALE + Vector3(0, 0, TRUCK_Z)
		for k in COLUMN_PUFFS:
			var p := _puffs[BURST_PUFFS + c * COLUMN_PUFFS + k]
			var age := (_blast_t - 0.6) / COLUMN_PERIOD - float(k) / COLUMN_PUFFS
			p.visible = age >= 0.0  # puffs start one after another, then loop
			var life := fmod(maxf(age, 0.0), 1.0)
			p.position = src + Vector3(life * 0.9, life * 3.2, 0.0)
			p.scale = Vector3.ONE * lerpf(0.3, 1.25, life)
			p.rotation.y = life * 2.0 + k
			var a := minf(life / 0.15, 1.0) * (1.0 - life)
			(p.material_override as StandardMaterial3D).albedo_color.a = 0.75 * a


func _debris_update(delta: float) -> void:
	for i in DEBRIS:
		var d := _debris[i]
		if not d.visible:
			continue
		if _debris_vel[i] != Vector3.ZERO:
			_debris_vel[i].y -= 18.0 * delta
			d.position += _debris_vel[i] * delta
			d.rotation += Vector3(7.0, 5.0, 3.0) * (0.5 + _h(i, 6)) * delta
			if d.position.y <= 0.05 and _debris_vel[i].y < 0.0:
				d.position.y = 0.05
				_debris_vel[i] = Vector3.ZERO
		var shrink := clampf((_blast_t - 2.5 - _h(i, 7)) / 0.5, 0.0, 1.0)
		d.scale = Vector3.ONE * lerpf(0.12, 0.26, _h(i, 3)) * (1.0 - shrink)
		d.visible = shrink < 1.0


# --- Faceted meshes -------------------------------------------------------------

## A fixed pseudo-random number in 0..1 for item `i`, channel `k` (no RNG).
static func _h(i: int, k: int) -> float:
	var x := sin(float(i) * 12.9898 + float(k) * 78.233) * 43758.5453
	return x - floorf(x)


## Unit icosphere as a flat triangle list, `subdiv` midpoint splits.
static func _ico(subdiv: int) -> PackedVector3Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var f := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4],
		[11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var tris := PackedVector3Array()
	for tri in f:
		tris.append_array([v[tri[0]].normalized(), v[tri[1]].normalized(), v[tri[2]].normalized()])
	for s in subdiv:
		var out := PackedVector3Array()
		for i in tris.size() / 3:
			var a := tris[i * 3]
			var b := tris[i * 3 + 1]
			var c := tris[i * 3 + 2]
			var ab := ((a + b) * 0.5).normalized()
			var bc := ((b + c) * 0.5).normalized()
			var ca := ((c + a) * 0.5).normalized()
			out.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		tris = out
	return tris


static func _tetra() -> PackedVector3Array:
	var a := Vector3(0, 1, 0)
	var b := Vector3(-0.9, -0.5, 0.5)
	var c := Vector3(0.9, -0.5, 0.5)
	var d := Vector3(0, -0.4, -0.9)
	return PackedVector3Array([a, b, c, a, c, d, a, d, b, b, d, c])


## The blast: a ball with a spike on every face, yellow and orange in turn.
static func _burst_mesh() -> ArrayMesh:
	var base := _ico(1)
	var tris := PackedVector3Array()
	var cols := PackedColorArray()
	for i in base.size() / 3:
		var a := base[i * 3]
		var b := base[i * 3 + 1]
		var c := base[i * 3 + 2]
		var col := BLAST_YELLOW if i % 2 == 0 else BLAST_ORANGE
		tris.append_array([a, b, c])
		cols.append_array([BLAST_ORANGE, BLAST_ORANGE, BLAST_ORANGE])
		var mid := (a + b + c) / 3.0
		var tip := mid.normalized() * (1.3 + 0.25 * float(i % 3))
		var a2 := mid.lerp(a, 0.85)
		var b2 := mid.lerp(b, 0.85)
		var c2 := mid.lerp(c, 0.85)
		tris.append_array([a2, b2, tip, b2, c2, tip, c2, a2, tip])
		for k in 9:
			cols.append(col)
	return _flat_mesh(tris, cols)


## Flat-shaded mesh from a triangle list (normals face away from the origin).
static func _flat_mesh(tris: PackedVector3Array, cols := PackedColorArray()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in tris.size() / 3:
		var a := tris[i * 3]
		var b := tris[i * 3 + 1]
		var c := tris[i * 3 + 2]
		var n := (b - a).cross(c - a).normalized()
		if n.dot(a + b + c) < 0.0:
			n = -n
		for k in 3:
			st.set_normal(n)
			if not cols.is_empty():
				st.set_color(cols[i * 3 + k])
			st.add_vertex(tris[i * 3 + k])
	return st.commit()
