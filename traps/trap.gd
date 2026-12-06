class_name Trap
extends Node3D
## A one-use environmental kill (Sleeping Dogs-style). Hold an enemy that is
## at or past its FighterStats.trap_finish_percent next to the trap (either
## fighter's feet in range) and down throw: instead of the down throw, the
## grabber plays the trap's finisher (a short scripted throw, MoveData
## `finisher`) and on its release frame the trap fires on the held fighter: a
## KO. Below the threshold it's a plain down throw. Then the trap is spent
## until the room re-arms it (R in the test room).
##
## An armed trap also fires on a tumbling fighter that flies into its hazard
## box fast enough (impact_min_speed), credited to whoever launched it.
##
## Gameplay is all here, data and frame driven, run by the room's CombatWorld
## once per tick (step(), in trap_id order). Range and hazard are plain
## rectangles in the gameplay plane (meters), checked against fighter
## positions: no physics. Traps have no collision. Subclasses (ElectricFence,
## VentFan, TrashCompactor) only set data defaults and build placeholder
## visuals, which animate in _process from `state` and `state_frame` and
## never feed back into gameplay.
##
## Firing: the victim takes `damage`, then either
## - absorb: it's pulled to absorb_point and held there, frozen, until the KO
##   ko_delay frames later (the compactor lid slams), or
## - launch: it freezes for victim_hitlag (the shock), then launches with
##   launch_knockback at launch_angle (a projectile, so it plows through
##   other enemies), and is KO'd when it crosses a blast line or after
##   ko_delay frames, whichever comes first (the KO is guaranteed).

## Fired on `victim`, credited to `by` (null = nobody). Effects only.
signal fired(victim: Fighter, by: Fighter)

const ARMED := &"armed"
const ACTIVE := &"active"
const SPENT := &"spent"
const DEFAULT_FINISHER := preload("res://traps/trap_throw.tres")

## Stable order for the CombatWorld (lowest first). Ties sort by position.
@export var trap_id := 0
## Which way the trap faces (the vent fan blows this way).
@export_enum("Left:-1", "Right:1") var facing := 1

@export_group("Range")
## Finisher range: a held fighter can be thrown in if its feet or its
## grabber's feet are in this box.
## Meters, centered on the trap's origin + range_offset (x mirrored by facing).
@export var range_size := Vector2(2.6, 2.6)
@export var range_offset := Vector2(0.0, 1.3)
## Hazard box: an armed trap fires on a tumbling fighter whose body center
## (feet + 0.6 m) enters it. Same convention as the range.
@export var hazard_size := Vector2(1.6, 1.6)
@export var hazard_offset := Vector2(0.0, 0.8)
## A tumbling fighter must be launched at least this fast (units/frame) to
## set the trap off by flying into it.
@export var impact_min_speed := 2.0
## Also kills players (team -1). Off = enemies only (team 0 or more), so a
## trap is the player's weapon and the training dummy is never killed.
@export var kills_players := false

@export_group("Finisher")
## The grabber's scripted throw into the trap (a throw MoveData: its
## throw_release_frame is when the trap fires; its throw_hit is a plain
## throw if the trap was used up meanwhile). Null = trap_throw.tres.
@export var finisher: MoveData
## Percent the victim takes when the trap fires.
@export var damage := 20.0
## Victim freeze (hitlag) when the trap fires, before any launch.
@export var victim_hitlag := 8
## Launch after the freeze, in Melee knockback units (0 = no launch).
@export var launch_knockback := 0.0
## Launch angle, Melee degrees (0 = away along the ground, 90 = up).
@export_range(0, 360) var launch_angle := 45
## Launch along `facing` (the fan) instead of away from the trap's center.
@export var launch_along_facing := false
## Pull the victim into the trap and hold it there until the KO (the compactor).
@export var absorb := false
## Where an absorbed victim's feet are held, meters from the trap's origin.
@export var absorb_point := Vector2(0.0, 0.3)
## Frames from firing to the KO (unless a blast line took it first).
@export var ko_delay := 60
## Frames the trap stays active (shown firing) before it's spent.
@export var active_frames := 60

## &"armed", &"active" or &"spent".
var state: StringName = ARMED
## Frames since the state started (counted in step(), so physics-synced).
var state_frame := 0
## The fighter being killed, until its KO.
var victim: Fighter = null
## fighter_id credited with the kill (-1 = none).
var credit_id := -1
var _ko_left := -1


func _ready() -> void:
	add_to_group(&"traps")
	if finisher == null:
		finisher = DEFAULT_FINISHER


func is_armed() -> bool:
	return state == ARMED


## Back to armed (room reset). Any victim in progress is let go.
func rearm() -> void:
	state = ARMED
	state_frame = 0
	victim = null
	credit_id = -1
	_ko_left = -1


## Finisher range in world meters.
func range_rect() -> Rect2:
	return _box(range_offset, range_size)


## Hazard box in world meters.
func hazard_rect() -> Rect2:
	return _box(hazard_offset, hazard_size)


func _box(offset: Vector2, size: Vector2) -> Rect2:
	var c := Vector2(global_position.x + offset.x * facing, global_position.y + offset.y)
	return Rect2(c - size * 0.5, size)


## True if the trap may kill `f` at all (enemies; players only with kills_players).
func can_fire(f: Fighter) -> bool:
	return is_armed() and f != null and not f.is_ko() and (f.team >= 0 or kills_players)


## True if `f` is hurt enough to be finished by a trap: at or past its
## trap_finish_percent (negative = never).
static func finishable(f: Fighter) -> bool:
	var at := f.stats.trap_finish_percent if f.stats != null else -1.0
	return at >= 0.0 and f.percent >= at


## True if `f`, held by `by` (may be null), can be thrown into this trap now:
## armed, killable, at its finish percent, and its feet (or the grabber's) in
## range.
func can_take(f: Fighter, by: Fighter = null) -> bool:
	if not can_fire(f) or not finishable(f):
		return false
	var r := range_rect()
	if r.has_point(Vector2(f.global_position.x, f.global_position.y)):
		return true
	return by != null and r.has_point(Vector2(by.global_position.x, by.global_position.y))


## Fires on `v`, credited to `by` (may be null). Called by the CombatWorld on
## a finisher's release frame and by step() on an impact.
func fire(v: Fighter, by: Fighter, world: CombatWorld) -> void:
	state = ACTIVE
	state_frame = 0
	victim = v
	credit_id = by.fighter_id if by != null else -1
	_ko_left = ko_delay
	var dir := facing if launch_along_facing else (1 if v.global_position.x >= global_position.x else -1)
	var h := HitboxData.new()
	h.damage = damage
	h.angle = launch_angle
	h.base_knockback = launch_knockback
	h.knockback_growth = 0.0
	var hitlag := ko_delay + 2 if absorb else victim_hitlag
	v.last_hit = {
		"tick": world.tick, "attacker": credit_id, "move": StringName("trap_" + String(name).to_snake_case()),
		"move_frame": 0, "priority": 0, "group": 0, "damage": damage, "shielded": false, "hitlag": hitlag,
		"kb": launch_knockback, "hitstun": Knockback.hitstun(world.rules, launch_knockback),
		"angle": float(launch_angle), "launch_angle": Knockback.world_angle(launch_angle, dir), "di": 0.0,
		"combo": v.is_stunned() or v.grabbed_by != null, "env": true, "trap": true,
	}
	v.percent = minf(v.percent + damage, world.rules.max_percent)
	if absorb:
		v.global_position = _absorb_world()
		v.take_hit(0.0, 90.0, dir, hitlag, damage)  # frozen in place until the KO
	else:
		v.take_hit(launch_knockback, float(launch_angle), dir, hitlag, damage)
		if by != null and launch_knockback >= world.rules.body_hit_min_kb:
			v.start_body_launch(by.fighter_id)
	v.hits_taken += 1
	world.hit_landed.emit(by if by != null else v, v, h, false)
	fired.emit(v, by)


## One tick, run by the CombatWorld after hits: the victim's countdown (and
## its hold, when absorbing), impacts while armed, and active -> spent.
func step(world: CombatWorld, fighters: Array[Fighter]) -> void:
	state_frame += 1
	_tick_victim(world)
	if state == ARMED:
		_check_impacts(world, fighters)
	elif state == ACTIVE and victim == null and state_frame >= active_frames:
		state = SPENT
		state_frame = 0


func _tick_victim(world: CombatWorld) -> void:
	if victim == null:
		return
	if not is_instance_valid(victim) or victim.is_ko():
		victim = null
		return
	if absorb:
		victim.global_position = _absorb_world()
	_ko_left -= 1
	if _ko_left > 0:
		return
	var v := victim
	victim = null
	world.ko(v, v.global_position + Vector3(0.0, 0.7, 0.0), _ko_side(v))


## Which way the KO effect reads: up out of an absorbing trap, else the way
## the victim is flying.
func _ko_side(v: Fighter) -> StringName:
	if absorb:
		return &"bottom"
	var lv := v.launch_vel
	if absf(lv.y) > absf(lv.x) * 2.0:
		return &"top" if lv.y > 0.0 else &"bottom"
	return &"right" if lv.x >= 0.0 else &"left"


## An armed trap fires on the first (lowest id) tumbling, killable fighter
## flying into its hazard box at impact_min_speed or more, unless another
## trap is already killing it.
func _check_impacts(world: CombatWorld, fighters: Array[Fighter]) -> void:
	var box := hazard_rect()
	var doomed: Array[Fighter] = []
	for t in world.traps_sorted():
		if is_instance_valid(t.victim):
			doomed.append(t.victim)
	for f in fighters:
		if not can_fire(f) or f.state != &"tumble" or f.hitlag_frames > 0 or f in doomed:
			continue
		if f.launch_vel.length() < impact_min_speed:
			continue
		if not box.has_point(Vector2(f.global_position.x, f.global_position.y + 0.6)):
			continue
		var by_id: int = f.body_launcher_id if f.body_launcher_id >= 0 else int(f.last_hit.get("attacker", -1))
		fire(f, world.fighter_by_id(by_id), world)
		return


func _absorb_world() -> Vector3:
	return Vector3(global_position.x + absorb_point.x * facing, global_position.y + absorb_point.y, 0.0)


## Visual helper: a fighter is holding a finishable fighter in this armed
## trap's range right now (so a down throw would fire it). Read-only.
func finisher_ready() -> bool:
	if not is_armed() or not is_inside_tree():
		return false
	for n in get_tree().get_nodes_in_group(&"fighters"):
		var f := n as Fighter
		if f != null and f.grabbed_target != null and f.grabbed_target.grabbed_by == f \
				and f.state == &"grab_hold" and can_take(f.grabbed_target, f):
			return true
	return false


# --- Placeholder visuals (used by subclasses; visual only) ----------------------------------

## Hazard stripe colors (docs/STYLE.md: yellow/orange hazard stripes).
const STRIPE_YELLOW := Color("F5C518")
const STRIPE_ORANGE := Color("E08A2E")
const STRIPE_DARK := Color("2B2A28")
## Status lamp: armed (yellow), finisher ready (white-hot), spent (dark).
const LAMP_ARMED := Color("FEF97B")
const LAMP_SPENT := Color("3A3936")


## A flat-colored box under `parent` (meters). `glow` > 0 makes it emissive.
static func block(parent: Node3D, size: Vector3, pos: Vector3, color: Color, glow := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = glow
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## A row of `count` alternating stripe blocks, `width` wide, centered at `pos`.
static func hazard_band(parent: Node3D, width: float, height: float, pos: Vector3, count := 8) -> void:
	var w := width / count
	for i in count:
		var c := STRIPE_YELLOW if i % 2 == 0 else STRIPE_DARK
		block(parent, Vector3(w, height, 0.02), pos + Vector3(-width * 0.5 + w * (i + 0.5), 0.0, 0.0), c)


## Sets a lamp block's color from the trap's state (visual only).
func update_lamp(lamp: MeshInstance3D) -> void:
	if lamp == null:
		return
	var mat := lamp.material_override as StandardMaterial3D
	var c := LAMP_SPENT
	var glow := 0.0
	if state == ARMED:
		c = LAMP_ARMED
		glow = 1.0
		if finisher_ready():
			c = Color.WHITE
			glow = 4.0
	elif state == ACTIVE:
		c = STRIPE_ORANGE
		glow = 3.0
	mat.albedo_color = c
	mat.emission_enabled = glow > 0.0
	mat.emission = c
	mat.emission_energy_multiplier = glow
