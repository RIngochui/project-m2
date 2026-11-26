class_name Fighter
extends CharacterBody3D
## Platform-fighter movement on a 2D plane (x = horizontal, y = up, z locked).
##
## Each physics tick (60/s): poll input -> run the current state -> move ->
## react to landing or leaving the ground. Every state is a pair of methods,
## _enter_<name>() (optional) and _tick_<name>(), so adding a state means
## adding two functions. Attacks are data (MoveData in the fighter's Moveset)
## played back by one state, `attack` on the ground and `air_attack` in the
## air, so this list stays short.
##
## Velocity is kept in Melee units per frame (see FighterStats).
##
## Combat: the fighter exposes its active hitboxes and its hurtboxes as plain
## 2D shapes. A CombatWorld in the room ticks every fighter in fighter_id
## order, then resolves hits. A hit adds percent, freezes both fighters in
## hitlag, then launches the target (DI read on the last hitlag frame) into
## hitstun. Launch velocity (`launch_vel`) is kept apart from the fighter's
## own velocity (`vel`, gravity and drift), as in Melee.

signal state_changed(from: StringName, to: StringName)
signal landed(kind: StringName)

const UNIT := 0.1  # meters per Melee unit
const GROUND_STICK := -1.0  # m/s pushed into the floor so the fighter notices walking off edges

const AIR_STATES := [&"airborne", &"airdodge", &"helpless", &"air_attack", &"hitstun", &"tumble"]
const GROUND_STATES := [&"idle", &"walk", &"dash", &"run", &"run_brake", &"run_turn", &"jumpsquat", &"landing",
		&"shield", &"shield_release", &"shield_break", &"spot_dodge", &"roll", &"attack",
		&"hitstun_ground", &"knockdown"]
const LEDGE_STATES := [&"ledge_hang", &"ledge_getup", &"ledge_roll"]
const EDGE_PROBE := 0.3  # meters above and below the feet that _floor_at() looks for ground

@export var stats: FighterStats
@export_enum("Left:-1", "Right:1") var facing := 1
## Player fighters create a PlayerInput on ready. Tests and AI assign `input`
## themselves. Off with no input assigned = a neutral input (a dummy that stands).
@export var use_player_input := true
## The moves this fighter can use, by slot.
@export var moveset: Moveset
## Stable id. CombatWorld resolves hits sorted by it, so results never depend
## on node order. -1 = assigned by the CombatWorld the first time it sees you.
@export var fighter_id := -1
## Placeholder body color when no state color applies. Visual only.
@export var body_color := Color(0.85, 0.85, 0.88)

var input: InputSource
var state: StringName = &"airborne"
var state_frame := 0
var vel := Vector2.ZERO  # units/frame
var jumps_left := 1
var airdodge_available := true
var fastfalling := false
var intangible_frames := 0
var on_platform: Platform = null
var platform_drop_timer := 0
var ledge: Ledge = null
var touched_ground_since_ledge := true
## Shield health, 0..stats.shield_max. Drains while shielding, regenerates otherwise.
var shield_health := 0.0
var history: Array = []  # recent [state, frames] pairs for the debug overlay
## The move being played in attack / air_attack. Frame = state_frame (1 = press).
var current_move: MoveData = null
## Counts every move started; a new use of a move gets fresh hit tracking.
var move_instance := 0
## Record of the last hit this fighter took (see CombatWorld._apply).
var last_hit := {}
## Hits taken (including on the shield) since spawning. For debug and tests.
var hits_taken := 0
## Damage percent. Hits raise it; more percent = more knockback. 0 on respawn.
var percent := 0.0
## Launch velocity from the last hit, units/frame. Separate from `vel`; loses
## rules.launch_decay of its length every frame.
var launch_vel := Vector2.ZERO
## Hitstun frames left, counted down once hitlag ends.
var hitstun_left := 0
## Hitlag (hitstop) frames left. While > 0 the fighter is frozen.
var hitlag_frames := 0
## True once a CombatWorld ticks this fighter (in fighter_id order); its own
## _physics_process then does nothing.
var world_driven := false
## Combat constants. The CombatWorld sets its own; Melee defaults otherwise.
var rules: CombatRules
## Attack toggles (presses and releases) counted in the current jab string,
## and the ones dropped (hitlag, idle continuable time). See _track_toggles.
var jab_toggles := 0
var jab_toggles_dropped := 0

var _ledge_cooldowns := {}
var _jumpsquat_dodge := false
var _landing_lag := 0
var _move_from := Vector3.ZERO
var _move_to := Vector3.ZERO
var _turned := false
var _roll_dir := 1
var _chain_requested := false
## Slot the requested follow-up goes to (decided when it was requested).
var _chain_target: StringName = &""
## Target fighter_id -> hit groups the current move has already hit it with.
var _hit_groups := {}
## Launch waiting for hitlag to end: {kb, angle (world degrees), stay (grounded)}.
var _pending_launch := {}
## Length of the last hitlag and free ticks since it ended (see _buffered).
var _last_hitlag := 0
var _frozen_count := 0
var _since_hitlag := 1000
## Attack held on the previous tick, for toggle counting.
var _attack_was_held := false
## Idle continuable time: the move whose follow-up an attack press still
## starts from idle, and the move frame we've counted up to.
var _continue_move: MoveData = null
var _continue_frame := 0

@onready var _visual: Node3D = get_node_or_null("Visual")
@onready var _body_mat: StandardMaterial3D = _find_body_material()
@onready var _shield_bubble: MeshInstance3D = get_node_or_null("Shield")
@onready var _shield_mat: StandardMaterial3D = _find_shield_material()


func _ready() -> void:
	if stats == null:
		stats = FighterStats.new()
	if input == null:
		input = PlayerInput.new() if use_player_input else InputSource.new()
	if rules == null:
		rules = CombatRules.new()
	add_to_group(&"fighters")
	jumps_left = stats.air_jumps
	shield_health = stats.shield_max
	floor_snap_length = 0.25
	floor_stop_on_slope = true
	floor_max_angle = deg_to_rad(50)


func _physics_process(_delta: float) -> void:
	if input == null or world_driven:
		return
	tick()


## One frame of simulation. Public so tests can step it directly.
func tick() -> void:
	input.poll()
	if hitlag_frames > 0:
		_track_toggles(true)
		_tick_hitlag()
		return
	_since_hitlag += 1
	state_frame += 1
	_update_continuation()
	_track_toggles(false)
	if intangible_frames > 0:
		intangible_frames -= 1
	if platform_drop_timer > 0:
		platform_drop_timer -= 1
	for l in _ledge_cooldowns.keys():
		_ledge_cooldowns[l] -= 1
		if _ledge_cooldowns[l] <= 0:
			_ledge_cooldowns.erase(l)
	_regen_shield()

	call(&"_tick_" + state)

	if state in LEDGE_STATES:
		velocity = Vector3.ZERO
	else:
		_move()
		_decay_launch()
	_update_visual()


## Frozen in hitlag: no state, move or timer advances and no movement. Input
## is still polled, so presses reach the buffer (see _buffered) and the stick
## on the last frame is the DI. SDI (stick nudges during hitlag) would go here.
func _tick_hitlag() -> void:
	hitlag_frames -= 1
	_frozen_count += 1
	velocity = Vector3.ZERO
	if hitlag_frames == 0:
		_last_hitlag = _frozen_count
		_frozen_count = 0
		_since_hitlag = -1  # 0 on the first free tick
		if not _pending_launch.is_empty():
			_launch()
	_update_visual()


## input.buffered() with the window stretched over a hitlag that just ended,
## so a press made while frozen still counts on the first free frame(s).
func _buffered(b: int, window: int) -> bool:
	var w := window
	if _since_hitlag < window:
		w += _last_hitlag
	return input.buffered(b, w)


func is_grounded() -> bool:
	return is_on_floor() or on_platform != null


## Hook for combat: hits pass through while true (airdodge, spot dodge, roll,
## ledge grab and ledge roll set it).
func is_intangible() -> bool:
	return intangible_frames > 0


## Hook for combat: true while the shield bubble is up and can take hits.
func is_shielding() -> bool:
	return state == &"shield"


## Hook for combat: a hit on the shield. Lowers shield health; if it reaches 0
## the shield breaks on this fighter's next tick, so the state change still
## happens inside tick(). Shield stun comes with combat.
func damage_shield(amount: float) -> void:
	shield_health = maxf(shield_health - amount, 0.0)


## True while playing a move (attack on the ground, air_attack in the air).
func is_attacking() -> bool:
	return current_move != null and (state == &"attack" or state == &"air_attack")


## Hitboxes of the current move active on this frame, lowest priority first
## (ties keep their order in the move). Hit detection and the hitbox view
## both use this.
func active_hitboxes() -> Array[HitboxData]:
	var out: Array[HitboxData] = []
	if not is_attacking():
		return out
	for h in current_move.hitboxes:
		if state_frame >= h.start and state_frame <= h.end:
			var i := out.size()
			while i > 0 and out[i - 1].priority > h.priority:
				i -= 1
			out.insert(i, h)
	return out


## A hitbox placed in the world: units, x mirrored by facing.
func hitbox_shape(h: HitboxData) -> CombatShape:
	return CombatShape.circle(_units_pos() + Vector2(h.offset.x * facing, h.offset.y), h.radius)


## Hurtboxes placed in the world (units), from stats.hurtboxes.
func hurtbox_shapes() -> Array[CombatShape]:
	var out: Array[CombatShape] = []
	var p := _units_pos()
	for hb in stats.hurtboxes:
		out.append(CombatShape.capsule(p + Vector2(hb.start.x * facing, hb.start.y),
				p + Vector2(hb.end.x * facing, hb.end.y), hb.radius))
	return out


## True if the current move already hit target `id` with hit group `group`.
func has_hit(id: int, group: int) -> bool:
	return _hit_groups.has(id) and group in _hit_groups[id]


func mark_hit(id: int, group: int) -> void:
	if not _hit_groups.has(id):
		_hit_groups[id] = []
	_hit_groups[id].append(group)


## Starts `move` on this tick as move frame 1, on the ground or in the air.
## Normally reached through input (_try_attack) or a follow-up; public so
## tests and AI scripts can play a move directly.
func start_move(move: MoveData) -> void:
	current_move = move
	move_instance += 1
	_hit_groups.clear()
	_chain_requested = false
	_continue_move = null
	change_state(&"air_attack" if state in AIR_STATES else &"attack")
	state_frame = 1
	_apply_move_motion(false)


## Hook for combat: freeze for `frames` of hitlag (attacker and target both).
func start_hitlag(frames: int) -> void:
	hitlag_frames = maxi(hitlag_frames, frames)


## Hook for combat: an unshielded hit. CombatWorld has already added the
## damage and worked out knockback `kb` and the Melee `angle` (361 resolved);
## `dir_x` is the attacker's facing. The fighter enters its damage state now,
## freezes for `hitlag`, and launches when hitlag ends.
##
## Damage state: knockback >= rules.tumble_threshold tumbles. Below it, a
## grounded fighter hit along or into the ground (launch with no upward part)
## stays grounded and slides (Melee); otherwise non-tumble hitstun in the air.
func take_hit(kb: float, angle: float, dir_x: int, hitlag: int) -> void:
	var grounded := is_grounded() and not (state in LEDGE_STATES)
	_release_ledge()
	current_move = null
	_continue_move = null
	vel = Vector2.ZERO
	launch_vel = Vector2.ZERO
	fastfalling = false
	airdodge_available = true
	facing = -dir_x  # face the attacker
	hitstun_left = Knockback.hitstun(rules, kb)
	var world := Knockback.world_angle(angle, dir_x)
	var tumble := kb >= rules.tumble_threshold
	var stay := grounded and not tumble and sin(deg_to_rad(world)) <= 0.000001
	_pending_launch = {"kb": kb, "angle": world, "stay": stay}
	if stay:
		change_state(&"hitstun_ground")
	elif tumble:
		on_platform = null
		change_state(&"tumble")
	else:
		on_platform = null
		change_state(&"hitstun")
	start_hitlag(hitlag)
	if hitlag_frames == 0:
		_launch()


## Sets the launch velocity, applying DI from the stick right now (the last
## hitlag frame). No DI when the hit keeps the fighter on the ground (Melee).
func _launch() -> void:
	var p := _pending_launch
	_pending_launch = {}
	var angle: float = p.angle
	if not p.stay:
		angle = Knockback.apply_di(rules, angle, input.stick())
	launch_vel = Vector2.from_angle(deg_to_rad(angle)) * p.kb * rules.launch_speed
	if p.stay:
		launch_vel.y = 0.0
	last_hit["launch_angle"] = angle
	last_hit["di"] = angle - p.angle


func _decay_launch() -> void:
	var speed := launch_vel.length()
	if speed <= rules.launch_decay:
		launch_vel = Vector2.ZERO
	else:
		launch_vel *= (speed - rules.launch_decay) / speed


func feet_y() -> float:
	return global_position.y


func change_state(s: StringName) -> void:
	var from := state
	history.push_front([from, state_frame])
	if history.size() > 6:
		history.pop_back()
	state = s
	state_frame = 0
	var enter := &"_enter_" + s
	if has_method(enter):
		call(enter)
	state_changed.emit(from, s)


func respawn(at: Vector3) -> void:
	_release_ledge(false)
	global_position = at
	vel = Vector2.ZERO
	velocity = Vector3.ZERO
	on_platform = null
	fastfalling = false
	jumps_left = stats.air_jumps
	airdodge_available = true
	intangible_frames = 0
	shield_health = stats.shield_max
	current_move = null
	_hit_groups.clear()
	last_hit = {}
	hits_taken = 0
	percent = 0.0
	launch_vel = Vector2.ZERO
	hitstun_left = 0
	hitlag_frames = 0
	_pending_launch = {}
	_frozen_count = 0
	_continue_move = null
	jab_toggles = 0
	jab_toggles_dropped = 0
	_attack_was_held = false  # same toggle state for a recording and its replay
	change_state(&"airborne")


# =============================================================================
# Motion and collision
# =============================================================================

func _move() -> void:
	var prev_feet := feet_y()
	var grounded_before := is_grounded()
	var total := vel + launch_vel
	var motion := Vector3(total.x, total.y, 0.0) * UNIT * 60.0
	if state in GROUND_STATES and total.y <= 0.0:
		motion.y = GROUND_STICK
	velocity = motion
	move_and_slide()
	global_position.z = 0.0

	# Walls and ceilings stop our stored velocity too (wall splats come later).
	if is_on_wall():
		var n := get_wall_normal()
		if n.x * vel.x < 0.0:
			vel.x = 0.0
		if n.x * launch_vel.x < 0.0:
			launch_vel.x = 0.0
	if is_on_ceiling():
		vel.y = minf(vel.y, 0.0)
		launch_vel.y = minf(launch_vel.y, 0.0)

	_resolve_platforms(prev_feet)

	var grounded := is_grounded()
	if grounded:
		touched_ground_since_ledge = true
	if state in AIR_STATES and grounded and vel.y + launch_vel.y <= 0.0:
		_land()
	elif state in GROUND_STATES and grounded_before and not grounded:
		_leave_ground()


func _resolve_platforms(prev_feet: float) -> void:
	if vel.y + launch_vel.y > 0.0 or platform_drop_timer > 0:
		on_platform = null
		return
	var x := global_position.x
	# Stay on the platform we're standing on while we're over it.
	if on_platform != null:
		if x >= on_platform.left() and x <= on_platform.right() and not is_on_floor():
			global_position.y = on_platform.top()
			return
		on_platform = null
	if is_on_floor():
		return
	# Land on a platform if our feet crossed its top this frame.
	for p: Platform in get_tree().get_nodes_in_group(&"platforms"):
		if x < p.left() or x > p.right():
			continue
		var top := p.top()
		if prev_feet >= top - 0.01 and feet_y() <= top:
			global_position.y = top
			on_platform = p
			return


func _land() -> void:
	var kind := &"normal"
	var next := &"landing"
	if state == &"airdodge":
		kind = &"wavedash"
		vel.x *= stats.wavedash_speed_mult
		_landing_lag = stats.wavedash_lag
	elif state == &"helpless":
		kind = &"helpless"
		_landing_lag = stats.helpless_landing_lag
	elif state == &"air_attack":
		kind = &"aerial"
		_landing_lag = current_move.landing_lag
	elif state == &"hitstun":
		# Melee: landing fast ends hitstun in normal landing lag; landing
		# slowly carries the hitstun on along the ground.
		kind = &"hitstun"
		if hitstun_left > 0 and launch_vel.length() <= rules.hitstun_land_speed:
			next = &"hitstun_ground"
		else:
			hitstun_left = 0
			_landing_lag = stats.landing_lag
	elif state == &"tumble":
		# Missed tech: knockdown. Teching comes in a later milestone.
		kind = &"tumble"
		hitstun_left = 0
		next = &"knockdown"
	else:
		_landing_lag = stats.landing_lag
	vel.y = 0.0
	launch_vel.y = 0.0
	fastfalling = false
	jumps_left = stats.air_jumps
	airdodge_available = true
	change_state(next)
	landed.emit(kind)


## Walked, dashed or slid off an edge. Leaving during landing lag cancels the
## lag entirely: that's the ledge cancel. Sliding off in hitstun keeps the
## hitstun; sliding off while knocked down tumbles.
func _leave_ground() -> void:
	vel.y = 0.0
	on_platform = null
	if state == &"hitstun_ground":
		change_state(&"hitstun")
	elif state == &"knockdown":
		change_state(&"tumble")
	else:
		change_state(&"airborne")


func _apply_traction() -> void:
	var t := stats.traction * (2.0 if absf(vel.x) > stats.walk_max else 1.0)
	vel.x = move_toward(vel.x, 0.0, t)


func _stick() -> Vector2:
	return input.stick()


## True if there is ground under the fighter's center after moving dx meters.
## A one-way platform is checked against its bounds (no physics); solid ground
## with a short ray down. Used to stop rolls at edges.
func _floor_at(dx: float) -> bool:
	var x := global_position.x + dx
	if on_platform != null:
		return x >= on_platform.left() and x <= on_platform.right()
	var from := global_position + Vector3(dx, EDGE_PROBE, 0.0)
	var to := global_position + Vector3(dx, -EDGE_PROBE, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Call every frame of a state: makes the fighter intangible on state frames
## start..end inclusive.
func _intangible_window(start: int, end: int) -> void:
	if state_frame == start:
		intangible_frames = end - start + 1


## Back to idle, acting on this same frame (no dead frame between actions).
func _end_action() -> void:
	change_state(&"idle")
	_tick_idle()


# =============================================================================
# Ground states
# =============================================================================

## Actions available from most grounded states. Returns true if it changed state.
func _ground_actions() -> bool:
	if _buffered(InputSource.Btn.JUMP, stats.input_buffer):
		input.consume(InputSource.Btn.JUMP)
		change_state(&"jumpsquat")
		return true
	if _try_attack():
		return true
	if input.held(InputSource.Btn.DODGE) and (state != &"dash" or stats.shield_from_dash):
		change_state(&"shield")
		_shield_options()  # spot dodge / roll on the shield's first frame
		return true
	if on_platform != null and input.flick_y() == -1:
		platform_drop_timer = stats.platform_drop_frames
		on_platform = null
		vel.y = -0.5
		change_state(&"airborne")
		return true
	return false


func _tick_idle() -> void:
	_apply_traction()
	_idle_actions()


## Everything idle can start. Returns true if it changed state. Also used at
## an attack's IASA frame.
func _idle_actions() -> bool:
	if _ground_actions():
		return true
	var fx := input.flick_x()
	if fx != 0:
		facing = fx
		change_state(&"dash")
		return true
	var sx := _stick().x
	if absf(sx) >= stats.walk_threshold:
		facing = int(signf(sx))
		change_state(&"walk")
		return true
	return false


func _tick_walk() -> void:
	if _ground_actions():
		return
	var fx := input.flick_x()
	if fx != 0:
		facing = fx
		change_state(&"dash")
		return
	var sx := _stick().x
	if absf(sx) < stats.walk_threshold:
		change_state(&"idle")
		return
	facing = int(signf(sx))
	var target := sx * stats.walk_max
	if absf(vel.x) > absf(target) and signf(vel.x) == signf(target):
		_apply_traction()
	else:
		vel.x = move_toward(vel.x, target, stats.walk_accel)


func _enter_dash() -> void:
	var carried := vel.x * facing
	vel.x = facing * maxf(stats.dash_initial, carried)


func _tick_dash() -> void:
	if _ground_actions():
		return
	var fx := input.flick_x()
	if fx == -facing:
		facing = fx  # dash dance: instant turn during the initial dash
		change_state(&"dash")
		return
	var sx := _stick().x
	if absf(sx) >= stats.walk_threshold and signf(sx) == facing:
		vel.x = move_toward(vel.x, facing * stats.run_max, stats.dash_accel)
	else:
		_apply_traction()
	if state_frame >= stats.dash_frames:
		if absf(sx) >= stats.run_hold_threshold and signf(sx) == facing:
			change_state(&"run")
		elif absf(sx) >= stats.run_hold_threshold:
			facing = -facing
			change_state(&"dash")
		else:
			change_state(&"idle")


func _tick_run() -> void:
	if _ground_actions():
		return
	var sx := _stick().x
	if absf(sx) < stats.walk_threshold:
		change_state(&"run_brake")
		return
	if signf(sx) != facing and absf(sx) >= stats.run_hold_threshold:
		change_state(&"run_turn")
		return
	vel.x = move_toward(vel.x, facing * stats.run_max, stats.run_accel)


func _tick_run_brake() -> void:
	_apply_traction()
	if _ground_actions():
		return
	var sx := _stick().x
	if signf(sx) == -facing and absf(sx) >= stats.run_hold_threshold:
		change_state(&"run_turn")
		return
	if state_frame >= stats.run_brake_frames or is_zero_approx(vel.x):
		change_state(&"idle")


func _enter_run_turn() -> void:
	_turned = false


## Skid, flip around once the momentum dies, then accelerate the other way.
func _tick_run_turn() -> void:
	if _ground_actions():
		return
	if not _turned:
		vel.x = move_toward(vel.x, 0.0, stats.traction * 2.0)
		if is_zero_approx(vel.x) or state_frame * 2 >= stats.run_turn_frames:
			facing = -facing
			_turned = true
	else:
		vel.x = move_toward(vel.x, facing * stats.run_max, stats.run_accel)
	if state_frame >= stats.run_turn_frames:
		var sx := _stick().x
		if signf(sx) == facing and absf(sx) >= stats.walk_threshold:
			change_state(&"run")
		else:
			change_state(&"run_brake")


func _enter_jumpsquat() -> void:
	_jumpsquat_dodge = false


func _tick_jumpsquat() -> void:
	_apply_traction()
	if _buffered(InputSource.Btn.DODGE, stats.input_buffer):
		_jumpsquat_dodge = true
	if state_frame < stats.jump_squat:
		return
	if _jumpsquat_dodge:
		# Airdodge out of jumpsquat replaces the jump. Angled down, it hits the
		# ground next frame: a wavedash.
		_start_airdodge()
		return
	# Release jump before jumpsquat ends = short hop.
	var full := input.held(InputSource.Btn.JUMP)
	vel.y = stats.full_hop if full else stats.short_hop
	vel.x = clampf(vel.x * stats.jump_h_ground_mult + _stick().x * stats.jump_h_stick,
			-stats.jump_h_max, stats.jump_h_max)
	on_platform = null
	change_state(&"airborne")


func _tick_landing() -> void:
	_apply_traction()
	if state_frame >= _landing_lag:
		_end_action()


# =============================================================================
# Shield, spot dodge, roll
# =============================================================================

## Shield health regenerates whenever the shield isn't up (and isn't broken).
func _regen_shield() -> void:
	if state != &"shield" and state != &"shield_break":
		shield_health = minf(shield_health + stats.shield_regen, stats.shield_max)


func _enter_shield() -> void:
	# The press that raised the shield must not also count as an airdodge
	# press if we jump out of shield right away.
	input.consume(InputSource.Btn.DODGE)


func _tick_shield() -> void:
	_apply_traction()
	shield_health = maxf(shield_health - stats.shield_drain, 0.0)
	if shield_health <= 0.0:
		change_state(&"shield_break")
		return
	if _shield_options():
		return
	if not input.held(InputSource.Btn.DODGE):
		change_state(&"shield_release")


## Out-of-shield options. Returns true if it changed state.
func _shield_options() -> bool:
	if _buffered(InputSource.Btn.JUMP, stats.input_buffer):
		input.consume(InputSource.Btn.JUMP)
		change_state(&"jumpsquat")  # jump out of shield; wavedash OoS from here
		return true
	if _stick().y <= -stats.spot_dodge_stick:  # held down or flicked down
		change_state(&"spot_dodge")
		return true
	var fx := input.flick_x()
	if fx != 0:
		_roll_dir = fx
		change_state(&"roll")
		return true
	return false


func _tick_shield_release() -> void:
	_apply_traction()
	if state_frame >= stats.shield_release_frames:
		_end_action()


func _enter_shield_break() -> void:
	shield_health = 0.0
	vel.x = 0.0  # stand still while stunned so the stun can't slide off an edge


## Stunned. Combat will replace the fixed length with Melee's percent-based one.
func _tick_shield_break() -> void:
	if state_frame >= stats.shield_break_frames:
		shield_health = stats.shield_break_reset
		_end_action()


func _enter_spot_dodge() -> void:
	vel.x = 0.0


func _tick_spot_dodge() -> void:
	_intangible_window(stats.spot_dodge_intangible_start, stats.spot_dodge_intangible_end)
	if state_frame >= stats.spot_dodge_frames:
		_end_action()


func _enter_roll() -> void:
	vel.x = 0.0


## Covers roll_distance evenly over frames 1..roll_move_frames, stopping at
## edges (and at walls, through move_and_slide). Ends facing away from the
## roll direction, as in Melee.
func _tick_roll() -> void:
	_intangible_window(stats.roll_intangible_start, stats.roll_intangible_end)
	vel.x = 0.0
	if state_frame <= stats.roll_move_frames:
		var speed := _roll_dir * stats.roll_distance / stats.roll_move_frames
		if _floor_at(speed * UNIT):
			vel.x = speed
	if state_frame >= stats.roll_frames:
		facing = -_roll_dir
		_end_action()


# =============================================================================
# Attacks (one state per place, any move from data)
# =============================================================================

## Starts the move for the current stick and state if attack was pressed
## (within the input buffer) and that slot has a usable move. Empty slots do
## nothing, so the press stays buffered for whatever comes next.
##
## During idle continuable time the press continues the jab string instead
## (and keeps its toggle count); any other press starts a fresh string.
func _try_attack() -> bool:
	if moveset == null or not _buffered(InputSource.Btn.ATTACK, stats.input_buffer):
		return false
	var continuing := _continue_move != null and state == &"idle"
	var slot := _follow_up_slot(_continue_move) if continuing else _attack_slot()
	var m := moveset.get_move(slot)
	var in_air := state in AIR_STATES
	if m == null or not (m.usable_in_air if in_air else m.usable_on_ground):
		return false
	input.consume(InputSource.Btn.ATTACK)
	if not continuing:
		jab_toggles = 0
		jab_toggles_dropped = 0
	start_move(m)
	return true


## The follow-up of `m`: toggle_chain_slot once enough attack toggles were
## counted in this string (Melee rapid jab), else chain_slot (third hit).
func _follow_up_slot(m: MoveData) -> StringName:
	if m.toggle_chain_slot != &"" and jab_toggles >= m.toggle_chain_count:
		return m.toggle_chain_slot
	return m.chain_slot


## Melee A toggles: every press and every release of attack during a jab
## string, read from the InputSource's held state each tick. The press that
## starts the string isn't one (it happens before the move starts). Toggles
## while frozen in hitlag, or past the move's last frame (idle continuable
## time), are dropped. Outside a string they're ignored.
func _track_toggles(frozen: bool) -> void:
	var held := input.held(InputSource.Btn.ATTACK)
	if held == _attack_was_held:
		return
	_attack_was_held = held
	var in_move := is_attacking() and state_frame <= current_move.total_frames
	if in_move and not frozen:
		jab_toggles += 1
	elif is_attacking() or _continue_move != null:
		jab_toggles_dropped += 1


## Idle continuable time: counts the move's frames on past its end while the
## fighter stays idle, and ends it after chain_window_end or on any other state.
func _update_continuation() -> void:
	if _continue_move == null:
		return
	_continue_frame += 1
	if state != &"idle" or _continue_frame > _continue_move.chain_window_end:
		_continue_move = null


## Frames of idle continuable time left (0 = none). For the debug overlay.
func continue_frames_left() -> int:
	if _continue_move == null:
		return 0
	return _continue_move.chain_window_end - _continue_frame + 1


## Which moveset slot an attack press means right now. Adding a move is data
## plus a slot: fill the slot in the moveset and this routes to it.
## Stick under walk_threshold counts as neutral.
func _attack_slot() -> StringName:
	var s := _stick()
	var neutral := s.length() < stats.walk_threshold
	if state in AIR_STATES:
		if neutral:
			return &"nair"
		if absf(s.y) > absf(s.x):
			return &"uair" if s.y > 0.0 else &"dair"
		return &"fair" if signf(s.x) == facing else &"bair"
	if state == &"dash" or state == &"run":
		return &"dash_attack"
	# A flick on the press frame = smash attack.
	if input.flick_y() == 1:
		return &"usmash"
	if input.flick_y() == -1:
		return &"dsmash"
	if input.flick_x() != 0:
		return &"fsmash"
	if neutral:
		return &"jab_1"
	if absf(s.y) > absf(s.x):
		return &"utilt" if s.y > 0.0 else &"dtilt"
	return &"ftilt"


func _tick_attack() -> void:
	if _move_step():
		return
	_apply_move_motion(true)


func _tick_air_attack() -> void:
	if _move_step():
		return
	_check_fast_fall()
	_apply_move_motion(true)


## Follow-ups, end of move and IASA. Returns true if the fighter left the move.
func _move_step() -> bool:
	var m := current_move
	if _chain_ready(m):
		var next := moveset.get_move(_chain_target) if moveset != null else null
		if next != null:
			start_move(next)
			return true
	if state_frame > m.total_frames:
		_finish_move(m)
		return true
	if m.iasa > 0 and state_frame >= m.iasa:
		if state == &"attack":
			return _idle_actions()
		return _air_actions()
	return false


## Tracks attack presses (or holds) inside the chain window; true once the
## follow-up should start. Which follow-up is decided by the press itself
## (toggles counted up to and including it), so a release after the third
## press can't turn a third hit into the rapid jab; a later press in the
## window decides again. Window frames past total_frames are handled from
## idle instead (idle continuable time, see _finish_move).
func _chain_ready(m: MoveData) -> bool:
	if m.chain_slot == &"":
		return false
	if state_frame >= m.chain_window_start and state_frame <= mini(m.chain_window_end, m.total_frames):
		if _buffered(InputSource.Btn.ATTACK, 1):
			input.consume(InputSource.Btn.ATTACK)
			_chain_requested = true
			_chain_target = _follow_up_slot(m)
		elif m.chain_on_hold and input.held(InputSource.Btn.ATTACK) and not _chain_requested:
			_chain_requested = true
			_chain_target = _follow_up_slot(m)
	return _chain_requested and state_frame >= m.chain_frame


func _finish_move(m: MoveData) -> void:
	var next := moveset.get_move(m.end_slot) if moveset != null and m.end_slot != &"" else null
	if next != null:
		start_move(next)
	elif state == &"air_attack":
		change_state(&"airborne")
		_tick_airborne()
	else:
		if m.chain_slot != &"" and m.chain_window_end > m.total_frames:
			# Idle continuable time: idle from now, but a press until
			# chain_window_end still continues the string.
			_continue_move = m
			_continue_frame = state_frame
		_end_action()


## Movement windows from the move. A non-additive window replaces normal
## physics (friction on the ground, gravity and drift in the air) on its
## frames; additive ones add on top. `default_physics` off = only the windows
## (the press frame, which already ran the previous state's physics).
func _apply_move_motion(default_physics: bool) -> void:
	var replaced := false
	for w in current_move.motion:
		if not w.additive and state_frame >= w.start and state_frame <= w.end:
			vel = Vector2(w.velocity.x * facing, w.velocity.y)
			replaced = true
	if default_physics and not replaced:
		if state == &"air_attack":
			_apply_gravity()
			_apply_air_drift()
		else:
			_apply_traction()
	for w in current_move.motion:
		if w.additive and state_frame >= w.start and state_frame <= w.end:
			vel += Vector2(w.velocity.x * facing, w.velocity.y)


## Position in units in the gameplay plane (feet).
func _units_pos() -> Vector2:
	return Vector2(global_position.x, global_position.y) / UNIT


# =============================================================================
# Damage states (entered through take_hit)
# =============================================================================

## Non-tumble hitstun in the air: falls under gravity, no drift or actions
## (Melee), then free.
func _tick_hitstun() -> void:
	if hitstun_left <= 0:
		change_state(&"airborne")
		_tick_airborne()
		return
	hitstun_left -= 1
	_apply_gravity()


## Hitstun along the ground: slides on the launch, friction on our own speed.
func _tick_hitstun_ground() -> void:
	_apply_traction()
	if hitstun_left <= 0:
		_end_action()
		return
	hitstun_left -= 1


## Tumble: no control during hitstun. After it, the fighter can drift, fast
## fall, double jump, airdodge, attack or grab a ledge, but landing still means
## a knockdown unless it acted (Melee). Teching comes later.
func _tick_tumble() -> void:
	if hitstun_left > 0:
		hitstun_left -= 1
		_apply_gravity()
		return
	if _try_ledge_grab():
		return
	_check_fast_fall()
	if _air_actions():
		return
	_apply_gravity()
	_apply_air_drift()


## Missed-tech placeholder: lie down for stats.knockdown_frames, then stand.
## Tech, getup attack and getup rolls replace this in the teching milestone.
func _tick_knockdown() -> void:
	_apply_traction()
	if state_frame >= stats.knockdown_frames:
		_end_action()


# =============================================================================
# Air states
# =============================================================================

func _apply_gravity() -> void:
	if fastfalling:
		vel.y = -stats.fast_fall
	else:
		vel.y = maxf(vel.y - stats.gravity, -stats.max_fall)


func _apply_air_drift(mult := 1.0) -> void:
	var sx := _stick().x
	if absf(sx) >= stats.walk_threshold:
		var target := sx * stats.air_max * mult
		if absf(vel.x) > absf(target) and signf(vel.x) == signf(target):
			vel.x = move_toward(vel.x, target, stats.air_friction)
		else:
			vel.x = move_toward(vel.x, target, stats.air_accel * mult)
	else:
		vel.x = move_toward(vel.x, 0.0, stats.air_friction)


func _tick_airborne() -> void:
	if _try_ledge_grab():
		return
	_check_fast_fall()
	if _air_actions():
		return
	_apply_gravity()
	_apply_air_drift()


func _check_fast_fall() -> void:
	if not fastfalling and vel.y <= 0.0 and input.flick_y() == -1:
		fastfalling = true


## Double jump, airdodge or aerial. Returns true if it acted (a double jump
## stays airborne and skips gravity this frame).
func _air_actions() -> bool:
	if jumps_left > 0 and _buffered(InputSource.Btn.JUMP, stats.input_buffer):
		input.consume(InputSource.Btn.JUMP)
		if state != &"airborne":
			change_state(&"airborne")
		jumps_left -= 1
		vel.y = stats.double_jump
		vel.x = _stick().x * stats.double_jump_h
		fastfalling = false
		return true
	if airdodge_available and _buffered(InputSource.Btn.DODGE, stats.input_buffer):
		_start_airdodge()
		return true
	return _try_attack()


func _start_airdodge() -> void:
	input.consume(InputSource.Btn.DODGE)
	airdodge_available = false
	fastfalling = false
	var s := _stick()
	var dir := s.normalized() if s.length() > 0.3 else Vector2.ZERO
	vel = dir * stats.airdodge_speed
	on_platform = null
	change_state(&"airdodge")


func _tick_airdodge() -> void:
	_intangible_window(stats.airdodge_intangible_start, stats.airdodge_intangible_end)
	if state_frame <= stats.airdodge_move_frames:
		vel *= stats.airdodge_decay
	else:
		_apply_gravity()
		vel.x = move_toward(vel.x, 0.0, stats.air_friction)
	if state_frame >= stats.airdodge_total:
		change_state(&"helpless" if stats.airdodge_helpless else &"airborne")


func _tick_helpless() -> void:
	if _try_ledge_grab():
		return
	_apply_gravity()
	_apply_air_drift(0.6)


# =============================================================================
# Ledge states
# =============================================================================

func _try_ledge_grab() -> bool:
	if vel.y > 0.0:
		return false
	var pos := global_position
	for l: Ledge in get_tree().get_nodes_in_group(&"ledges"):
		if _ledge_cooldowns.has(l):
			continue
		if l.occupied_by != null and l.occupied_by != self:
			continue
		var lp := l.global_position
		var outward := (pos.x - lp.x) * l.facing_out
		var dy := lp.y - pos.y
		# Facing the stage, or already out recovering. Running off forward
		# doesn't snap to the ledge, so you can still drop past it.
		var facing_ok := facing == -l.facing_out or outward >= 0.3
		if facing_ok and outward >= -0.3 and outward <= 0.9 and dy >= 0.4 and dy <= 2.0:
			_grab_ledge(l)
			return true
	return false


func _grab_ledge(l: Ledge) -> void:
	ledge = l
	l.occupied_by = self
	facing = -l.facing_out
	vel = Vector2.ZERO
	fastfalling = false
	jumps_left = stats.air_jumps
	airdodge_available = true
	intangible_frames = stats.ledge_intangible if touched_ground_since_ledge else 0
	touched_ground_since_ledge = false
	global_position = _hang_position(l)
	change_state(&"ledge_hang")


func _hang_position(l: Ledge) -> Vector3:
	return l.global_position + Vector3(l.facing_out * 0.4, -1.4, 0.0)


func _release_ledge(cooldown := true) -> void:
	if ledge == null:
		return
	if ledge.occupied_by == self:
		ledge.occupied_by = null
	if cooldown:
		_ledge_cooldowns[ledge] = stats.ledge_regrab_cooldown
	ledge = null


func _tick_ledge_hang() -> void:
	if state_frame < stats.ledge_catch:
		return
	var s := _stick()
	var toward_stage := -ledge.facing_out
	# Tap jump (stick up) on the ledge is a getup, not a ledge jump.
	if _buffered(InputSource.Btn.JUMP, stats.input_buffer) and not input.jump_from_tap():
		input.consume(InputSource.Btn.JUMP)
		_release_ledge()
		vel = Vector2(toward_stage * 0.6, stats.ledge_jump)
		change_state(&"airborne")
	elif _buffered(InputSource.Btn.DODGE, stats.input_buffer):
		input.consume(InputSource.Btn.DODGE)
		change_state(&"ledge_roll")
	elif s.x * toward_stage >= 0.5 or s.y >= 0.5:
		change_state(&"ledge_getup")
	elif s.x * toward_stage <= -0.5 or s.y <= -0.5 or state_frame >= stats.ledge_hang_max:
		# Drop. Double jump and airdodge are still available: drop, jump,
		# airdodge onto the stage = ledge dash.
		_release_ledge()
		vel = Vector2.ZERO
		change_state(&"airborne")


func _enter_ledge_getup() -> void:
	_start_ledge_climb(stats.ledge_getup_distance)


func _enter_ledge_roll() -> void:
	_start_ledge_climb(stats.ledge_roll_distance)
	intangible_frames = stats.ledge_roll_frames - 8


func _start_ledge_climb(distance: float) -> void:
	_move_from = global_position
	var lp := ledge.global_position
	_move_to = Vector3(lp.x - ledge.facing_out * distance, lp.y + 0.02, 0.0)


func _tick_ledge_getup() -> void:
	_tick_ledge_climb(stats.ledge_getup_frames)


func _tick_ledge_roll() -> void:
	_tick_ledge_climb(stats.ledge_roll_frames)


## Rise to ledge height in the first half, then move onto the stage.
func _tick_ledge_climb(frames: int) -> void:
	var t := clampf(float(state_frame) / frames, 0.0, 1.0)
	var mid := Vector3(_move_from.x, _move_to.y, 0.0)
	if t < 0.5:
		global_position = _move_from.lerp(mid, t * 2.0)
	else:
		global_position = mid.lerp(_move_to, (t - 0.5) * 2.0)
	if state_frame >= frames:
		_release_ledge(false)
		vel = Vector2.ZERO
		change_state(&"idle")


# =============================================================================
# Visuals (placeholder until Blender models arrive)
# =============================================================================

const STATE_COLORS := {
	&"airdodge": Color(0.35, 0.6, 1.0),
	&"landing": Color(1.0, 0.35, 0.3),
	&"jumpsquat": Color(1.0, 0.75, 0.3),
	&"ledge_hang": Color(1.0, 0.9, 0.3),
	&"ledge_getup": Color(1.0, 0.9, 0.3),
	&"ledge_roll": Color(1.0, 0.9, 0.3),
	&"helpless": Color(0.5, 0.5, 0.5),
	&"dash": Color(0.5, 1.0, 0.6),
	&"run": Color(0.4, 0.85, 0.5),
	&"shield_release": Color(0.55, 0.7, 0.9),
	&"shield_break": Color(0.75, 0.35, 1.0),
	&"attack": Color(1.0, 0.55, 0.45),
	&"air_attack": Color(1.0, 0.55, 0.45),
	&"hitstun": Color(1.0, 0.2, 0.2),
	&"hitstun_ground": Color(1.0, 0.2, 0.2),
	&"tumble": Color(0.85, 0.15, 0.45),
	&"knockdown": Color(0.45, 0.3, 0.3),
}
const HITLAG_COLOR := Color(1.0, 1.0, 1.0)
const SHIELD_FULL_COLOR := Color(0.35, 0.75, 1.0, 0.35)
const SHIELD_LOW_COLOR := Color(1.0, 0.3, 0.25, 0.45)


func _find_body_material() -> StandardMaterial3D:
	var body := get_node_or_null("Visual/Body") as MeshInstance3D
	if body == null:
		return null
	var mat := StandardMaterial3D.new()
	body.material_override = mat
	return mat


## Each fighter gets its own bubble material so tinting one doesn't tint all.
func _find_shield_material() -> StandardMaterial3D:
	if _shield_bubble == null:
		return null
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield_bubble.material_override = mat
	return mat


func _update_visual() -> void:
	if _visual:
		_visual.scale.x = facing
	if _shield_bubble:
		_shield_bubble.visible = is_shielding()
		var health := shield_health / stats.shield_max
		_shield_bubble.scale = Vector3.ONE * maxf(stats.shield_min_scale, health)
		if _shield_mat:
			_shield_mat.albedo_color = SHIELD_LOW_COLOR.lerp(SHIELD_FULL_COLOR, health)
	if _body_mat:
		var c: Color = STATE_COLORS.get(state, body_color)
		if is_intangible():
			c = c.lerp(Color.WHITE, 0.6)
		if fastfalling:
			c = c.darkened(0.3)
		if hitlag_frames > 0:
			c = c.lerp(HITLAG_COLOR, 0.5)
		_body_mat.albedo_color = c
