class_name EnemyLook
extends Node3D
## Placeholder look for an enemy without a Blender model: the capsule
## resized to the enemy's height and coloured by type (grunts white and
## orange, the elite dark red), an accent visor, the riot shield slab while
## the elite's front guard is up, and a glow on the weapon hand during an
## attack's wind-up (startup frames) so attacks read before they hit. With a
## model (EnemyArchetype.model_scene) the capsule is hidden and the shield slab
## isn't built; the wind-up glow stays as the attack telegraph.
##
## Visual only: it reads the fighter in _process and never writes gameplay
## state. It sits under the fighter's Visual node, so it mirrors with facing.

var fighter: Fighter
var _guard: MeshInstance3D
var _windup: MeshInstance3D


## Builds the look on a freshly spawned enemy.
static func dress(f: Fighter, a: EnemyArchetype) -> EnemyLook:
	var visual := f.get_node_or_null(^"Visual") as Node3D
	if visual == null:
		return null
	var h := a.height
	var r := radius_for(h)
	var body := visual.get_node_or_null(^"Body") as MeshInstance3D
	if body != null:
		var capsule := CapsuleMesh.new()
		capsule.radius = r
		capsule.height = h
		body.mesh = capsule
		body.position = Vector3(0.0, h * 0.5, 0.0)
	var nose := visual.get_node_or_null(^"Nose") as MeshInstance3D
	if nose != null:
		var visor := BoxMesh.new()
		visor.size = Vector3(0.12, h * 0.06, r * 1.3)
		nose.mesh = visor
		nose.position = Vector3(r * 0.95, h * 0.8, 0.0)
		nose.material_override = _flat(a.accent_color, true)
	var look := EnemyLook.new()
	look.name = "EnemyLook"
	look.fighter = f
	visual.add_child(look)
	look._build(a, r)
	return look


## Capsule radius for an enemy of height `h` meters.
static func radius_for(h: float) -> float:
	return h * 0.22


func _build(a: EnemyArchetype, r: float) -> void:
	var s := fighter.stats
	if s.front_guard and a.model_scene == null:  # a model carries its own riot shield
		_guard = MeshInstance3D.new()
		var slab := BoxMesh.new()
		var top := (s.guard_top + s.guard_radius) * Fighter.UNIT
		var bottom := maxf(s.guard_bottom - s.guard_radius, 0.0) * Fighter.UNIT
		slab.size = Vector3(0.1, top - bottom, 0.9)
		_guard.mesh = slab
		_guard.position = Vector3(s.guard_x * Fighter.UNIT, (top + bottom) * 0.5, 0.0)
		_guard.material_override = _flat(Color(0.58, 0.6, 0.61), false)
		add_child(_guard)
	_windup = MeshInstance3D.new()
	var glow := SphereMesh.new()
	glow.radius = r * 0.45
	glow.height = r * 0.9
	_windup.mesh = glow
	_windup.position = Vector3(r * 1.4, a.height * 0.62, 0.0)
	_windup.material_override = _flat(a.windup_color, true)
	_windup.visible = false
	add_child(_windup)


func _process(_delta: float) -> void:
	if fighter == null:
		return
	if _guard != null:
		_guard.visible = fighter.is_shielding()
	_windup.visible = _in_windup()


## Attacking and before the move's first active frame.
func _in_windup() -> bool:
	if not fighter.is_attacking() or fighter.current_move.hitboxes.is_empty():
		return false
	var first := 1 << 30
	for hb in fighter.current_move.hitboxes:
		first = mini(first, hb.start)
	return fighter.state_frame < first


static func _flat(c: Color, glow: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if glow:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.5
	return m
