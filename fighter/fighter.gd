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
##
## Launched hard (CombatRules.body_hit_min_kb), the fighter is a projectile
## for that launch: the CombatWorld body-hits whoever it flies into (see
## is_body_projectile). A tumbling launch into a wall bounces (Melee) or, fast
## enough, splats (`wall_splat` state: a KO or a drop into a knockdown).
##
## KO: the CombatWorld calls start_ko() when the fighter crosses a blast line
## (or a KillVolume, a splat KO via ko_request, or a trap).
## The fighter then sits in the `ko` state (hidden, untouchable, not moving)
## for rules.respawn_delay frames and respawns at spawn_point with 0% and
## rules.respawn_invincible_frames of invincibility.

signal state_changed(from: StringName, to: StringName)
signal landed(kind: StringName)
## This fighter caught `target` in a grab.
signal grab_started(target: Fighter)
## A move started (any way: input, follow-up, landing, test). For the training
## room's frame data readout; gameplay never listens to it.
signal move_started(move: MoveData)
## Bounced off a surface while tumbling (&"ground", &"wall" or &"ceiling").
## For effects; gameplay never listens to it.
signal bounced(surface: StringName)
## Splatted against a wall (see _wall_splat); `ko` = the splat will KO.
## For effects; gameplay never listens to it.
signal wall_splatted(ko: bool)
## A closed side barrier zapped us (we bounced) or let us through to be KO'd.
## `side` = the barrier's side (-1 left, 1 right).
signal barrier_shocked(side: int, ko: bool)
## A double (air) jump started. For sound and effects only.
signal air_jumped
## Cancelled a meteor smash launch with a jump or up special (Melee).
signal meteor_cancelled

const UNIT := 0.1  # meters per Melee unit
const GROUND_STICK := -1.0  # m/s pushed into the floor so the fighter notices walking off edges

const AIR_STATES := [&"airborne", &"airdodge", &"helpless", &"air_attack", &"hitstun", &"tumble",
		&"shield_break", &"wall_tech", &"ceiling_tech"]
const GROUND_STATES := [&"idle", &"walk", &"dash", &"run", &"run_brake", &"run_turn", &"jumpsquat", &"landing",
		&"shield", &"shield_release", &"shield_stun", &"dizzy", &"spot_dodge", &"roll", &"attack",
		&"hitstun_ground", &"knockdown", &"lying", &"getup", &"getup_roll", &"tech_in_place", &"tech_roll",
		&"grab_hold", &"pummel", &"throw", &"grab_release"]
const LEDGE_STATES := [&"ledge_hang", &"ledge_getup", &"ledge_roll"]
## Held by another fighter: CombatWorld places us, we don't move ourselves.
const HELD_STATES := [&"grabbed"]
## Blast-zone KO: waiting to respawn. Not moving, hidden, untouchable.
const KO_STATES := [&"ko"]
## Stuck in place (a wall splat): no movement, but hittable.
const PINNED_STATES := [&"wall_splat"]
## Damage states. Above the top blast line only these are KO'd (Melee), and
## hits on a fighter still stunned in them count as a combo.
const DAMAGE_STATES := [&"hitstun", &"tumble", &"hitstun_ground", &"wall_splat"]
## States a grab can't catch (Melee: no grabbing knocked-down fighters).
const UNGRABBABLE_STATES := [&"knockdown", &"lying", &"grab_release", &"grabbed"]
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
## Team for hit detection: two fighters on the same team (0 or more) never
## hit or grab each other, so a crowd of enemies doesn't beat itself up.
## -1 = no team: hits and is hit by everyone (the player, training dummies).
@export var team := -1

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
## Grabs. The fighter this one holds, and the one holding it. Finishers read
## grabbed_target (see down_throw_started).
var grabbed_target: Fighter = null
var grabbed_by: Fighter = null
## Held fighter: frames left before breaking free (mashing takes some off).
var grab_timer := 0
## Set in our own tick, resolved by CombatWorld after every fighter ticked:
## a held fighter whose timer ran out, and a thrower on its release frame.
var wants_release := false
var throw_pending := false
## Blast-zone KOs suffered (for the training overlay). Not reset by respawn.
var kos := 0
## Where this fighter comes back after a KO. Defaults to where it was on
## _ready; rooms set it to their spawn marker.
var spawn_point := Vector3.ZERO
## Respawn invincibility frames left: hits and grabs pass through (like
## intangibility, kept apart so move intangibility can't cut it short).
var invincible_frames := 0
## Launched as a projectile (CombatRules.body_hit_min_kb): fighter_id of the
## fighter that launched it (it gets the credit and is never hit), or -1.
## Cleared by the next hit, a KO or a respawn. See is_body_projectile.
var body_launcher_id := -1
## Fighters this launch has already body-hit (one hit per victim per launch).
var body_hit_ids: Array[int] = []
## Set when this fighter must be KO'd away from a blast line (a wall splat
## KO): the side for the KO effect (&"left", &"right", ...). The CombatWorld
## performs the KO after the fighters tick. Empty = none.
var ko_request: StringName = &""
## A down throw started this tick (the finisher request). The CombatWorld
## reads it after the fighters tick: a held enemy at its finish percent next
## to an armed trap or at a ledge gets a finisher instead (CombatWorld,
## _start_finisher). Cleared every tick.
var down_throw_started := false
## Overdrive frames left (a power core boost), set by the RunRoom each tick.
## The stat changes are applied by the room; fighters only show it (jet
## flames, aura). 0 = off.
var power_frames := 0

var _ledge_cooldowns := {}
var _jumpsquat_dodge := false
## Frames left in which a side barrier only blocks us (no zap).
var _zap_cooldown := 0
## Side (-1 / 1) of the barrier whose zap rule just sent us through it; 0 =
## none. CombatWorld only KOs at a barrier we were sent through, so being
## carried past it (held, thrown from a hold) never KOs on its own.
var barrier_ko_side := 0
## Hit in the air by a meteor-range hitbox (CombatRules.meteor_angle_*):
## jump / up special can cancel the launch (see _track_meteor_press).
var _meteor_hit := false
var _mc_jump_lock := 0
var _mc_special_lock := 0
## Btn.JUMP or Btn.SPECIAL when a press this frame meteor cancels; 0 = none.
var _mc_want := 0
## Grabbed out of the air (in hitstun) this airtime: no second air grab
## until we land (CombatRules.air_grab_in_hitstun).
var _air_grabbed := false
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
## Tech input: frames the current tech window stays open, and frames until a
## new shield press may open one (Melee lockout).
var _tech_window_left := 0
var _tech_lockout_left := 0
var _shield_stun_left := 0
var _dizzy_frames := 0
## Direction of a tech roll or getup roll (-1 / 1).
var _roll_side := 1
## Wall splat: x of the wall normal (pointing away from the wall) and
## whether this splat ends in a KO.
var _splat_normal := 1
var _splat_ko := false
## Throw speed factor: victim weight / 100 for weight-dependent throws, else 1.
var _throw_scale := 1.0
## Smash charge: frames charged in the current move, and the buttons whose
## hold keeps charging (attack; attack or grab for a C-stick smash).
var _charge := 0
var _charge_buttons := InputSource.Btn.ATTACK
## The current move was turned around already (reverse_window_end).
var _reversed := false
## Up-special travel direction (unit vector), picked on travel_start.
var _travel_dir := Vector2(0.0, 1.0)
## Landing lag of the helpless fall we're in, if a move set one (-1 = stats').
var _helpless_lag := -1
## Facing an attack should start with (back tilts and smashes turn around).
var _route_facing := 1
## Ids of once_per_airtime moves used since the last landing, ledge grab or hit.
var _air_moves_used: Array[StringName] = []
## The current move connected (hit or shield) at least once: MoveData.hit_slot.
var _move_connected := false
## Still stunned by the last hit (hitstun not over yet, including its last
## frame). Cleared on the first free frame or on landing out of it.
var _stunned := false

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
	apply_body_scale()
	spawn_point = global_position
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
		_track_tech_press(true)
		_track_meteor_press(true)
		_tick_hitlag()
		return
	_since_hitlag += 1
	if _air_grabbed and is_grounded() and grabbed_by == null:
		_air_grabbed = false
	if _zap_cooldown > 0:
		_zap_cooldown -= 1
	_track_tech_press(false)
	_track_meteor_press(false)
	state_frame += 1
	_update_continuation()
	_track_toggles(false)
	if intangible_frames > 0:
		intangible_frames -= 1
	if invincible_frames > 0:
		invincible_frames -= 1
	if platform_drop_timer > 0:
		platform_drop_timer -= 1
	for l in _ledge_cooldowns.keys():
		_ledge_cooldowns[l] -= 1
		if _ledge_cooldowns[l] <= 0:
			_ledge_cooldowns.erase(l)
	_regen_shield()

	down_throw_started = false
	call(&"_tick_" + state)

	if state in LEDGE_STATES or state in HELD_STATES or state in KO_STATES or state in PINNED_STATES:
		velocity = Vector3.ZERO
	else:
		_move()
		_decay_launch()
	_update_visual()


## Melee tech input: a shield press opens a tech window of rules.tech_window
## frames, unless another press came within rules.tech_lockout frames (then it
## closes the window: mashing fails). Both timers only run outside hitlag; a
## press frozen in hitlag gets a 1-frame window, except on its last frame.
func _track_tech_press(frozen: bool) -> void:
	if not frozen:
		_tech_window_left = maxi(_tech_window_left - 1, 0)
		_tech_lockout_left = maxi(_tech_lockout_left - 1, 0)
	if not input.pressed(InputSource.Btn.DODGE):
		return
	if _tech_lockout_left > 0:
		_tech_window_left = 0
	else:
		_tech_window_left = rules.tech_window if (not frozen or hitlag_frames == 1) else 1
	_tech_lockout_left = rules.tech_lockout


## Melee meteor cancel input: during a meteor launch (still stunned and moving
## down), a jump or up special press from rules.meteor_cancel_delay frames
## after hitlag, with no lockout running, cancels it. Every press starts that
## button's rules.meteor_cancel_lockout, so pressing early fails.
func _track_meteor_press(frozen: bool) -> void:
	_mc_want = 0
	if not frozen:
		_mc_jump_lock = maxi(_mc_jump_lock - 1, 0)
		_mc_special_lock = maxi(_mc_special_lock - 1, 0)
	if not _meteor_hit:
		return
	if not in_damage_state():
		_meteor_hit = false
		return
	var open := not frozen and _since_hitlag >= rules.meteor_cancel_delay and launch_vel.y < 0.0
	if input.pressed(InputSource.Btn.SPECIAL) and _stick_is_up_special():
		if open and _mc_special_lock == 0 and _move_for(&"special_up") != null:
			_mc_want = InputSource.Btn.SPECIAL
		_mc_special_lock = rules.meteor_cancel_lockout
	elif input.pressed(InputSource.Btn.JUMP):
		if open and _mc_jump_lock == 0 and jumps_left > 0:
			_mc_want = InputSource.Btn.JUMP
		_mc_jump_lock = rules.meteor_cancel_lockout


func _stick_is_up_special() -> bool:
	var s := _stick()
	return s.length() >= stats.walk_threshold and s.y > 0.0 and absf(s.y) >= absf(s.x)


## A meteor cancel press landed this frame: drop the launch and the stun and
## double jump or up special out of it.
func _try_meteor_cancel() -> bool:
	if _mc_want == 0:
		return false
	var kind := _mc_want
	_mc_want = 0
	_meteor_hit = false
	launch_vel = Vector2.ZERO
	vel = Vector2.ZERO
	hitstun_left = 0
	_stunned = false
	change_state(&"airborne")
	meteor_cancelled.emit()
	if kind == InputSource.Btn.SPECIAL:
		_try_special()
		return true
	input.consume(InputSource.Btn.JUMP)
	jumps_left -= 1
	vel.y = stats.double_jump
	vel.x = _stick().x * stats.double_jump_h
	air_jumped.emit()
	return true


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
## ledge grab and ledge roll set it; respawn invincibility and KO too).
func is_intangible() -> bool:
	return intangible_frames > 0 or invincible_frames > 0 or state == &"ko"


## Waiting to respawn after a blast-zone KO.
func is_ko() -> bool:
	return state == &"ko"


## In a damage state (hitstun or tumble, airborne). The top blast line only
## KOs these (Melee).
func in_damage_state() -> bool:
	return state == &"hitstun" or state == &"tumble"


## Still stunned by a hit: can't act before the next hit lands. The training
## combo counter uses it (CombatWorld stores it as the hit record's "combo").
func is_stunned() -> bool:
	return _stunned and state in DAMAGE_STATES


## Hook for combat: one of the current move's hitboxes connected (hit or shield).
func note_connect() -> void:
	_move_connected = true


## True if the once_per_airtime move `id` was used in this airtime.
func air_move_used(id: StringName) -> bool:
	return id in _air_moves_used


## The move a connect switches the current move to (MoveData.hit_slot, its
## "_air" twin in the air), or null.
func hit_follow_up() -> MoveData:
	if current_move == null or current_move.hit_slot == &"":
		return null
	return _move_for(current_move.hit_slot)


## Hook for combat: crossed a blast line. Lets go of everything and waits in
## the `ko` state for rules.respawn_delay frames (see _tick_ko).
func start_ko() -> void:
	barrier_ko_side = 0
	if grabbed_target != null and grabbed_target.grabbed_by == self:
		grabbed_target.release_from_grab(0.0)
	_break_grab_links()
	_release_ledge(false)
	current_move = null
	_continue_move = null
	vel = Vector2.ZERO
	launch_vel = Vector2.ZERO
	velocity = Vector3.ZERO
	hitstun_left = 0
	hitlag_frames = 0
	_pending_launch = {}
	_stunned = false
	fastfalling = false
	on_platform = null
	intangible_frames = 0
	invincible_frames = 0
	_clear_body_launch()
	ko_request = &""
	kos += 1
	change_state(&"ko")
	_update_visual()


## Hook for combat: true while the shield bubble is up and can take hits.
## A front guard (stats.front_guard, the riot shield) is also up in
## stats.guard_states (standing and walking).
func is_shielding() -> bool:
	if state == &"shield" or state == &"shield_stun":
		return true
	return stats.front_guard and state in stats.guard_states and shield_health > 0.0


## True if this fighter and `other` are on the same team (no hits between them).
func same_team(other: Fighter) -> bool:
	return team >= 0 and team == other.team


## Hook for combat: does a hitbox with world shape `shape`, from an attacker
## standing at `from_x` (units), land on the shield instead of the body?
## A bubble shield blocks whatever touches it. A front guard only blocks hits
## from an attacker in front whose hitbox center is not above stats.guard_top
## (hits from behind or above get through).
func blocks(shape: CombatShape, from_x: float) -> bool:
	if not is_shielding() or not shape.overlaps(shield_shape()):
		return false
	if not stats.front_guard:
		return true
	var me := _units_pos()
	var center := (shape.a + shape.b) * 0.5
	return (from_x - me.x) * facing > 0.0 and center.y - me.y <= stats.guard_top * body_scale()


## Hook for combat: lowers shield health. At 0 the shield breaks: right away
## for a hit (take_shield_hit), or on this fighter's next tick otherwise.
func damage_shield(amount: float) -> void:
	shield_health = maxf(shield_health - amount, 0.0)


## Bubble size as a fraction of stats.shield_radius (also what's drawn).
func shield_scale() -> float:
	return maxf(stats.shield_min_scale, shield_health / stats.shield_max)


## The shield bubble in the world (units). Hitboxes touching it hit the
## shield; ones that only touch a hurtbox outside it poke through.
func shield_shape() -> CombatShape:
	if stats.front_guard:
		# The riot shield: an upright slab in front, full size at any health.
		var p := _units_pos()
		var s := body_scale()
		var x := stats.guard_x * facing * s
		return CombatShape.capsule(p + Vector2(x, stats.guard_bottom * s), p + Vector2(x, stats.guard_top * s),
				stats.guard_radius * s)
	var c := stats.shield_center * body_scale()
	return CombatShape.circle(_units_pos() + Vector2(c.x * facing, c.y),
			stats.shield_radius * body_scale() * shield_scale())


## Hook for combat: a hit landed on the shield (damage already taken off).
## Empty shield: it breaks. Otherwise shieldstun, pushed away from `from_x`.
func take_shield_hit(damage: float, from_x: float, hitlag: int) -> void:
	start_hitlag(hitlag)
	if shield_health <= 0.0:
		change_state(&"shield_break")
		return
	var push := minf((floorf(damage) * rules.shield_push_mult + rules.shield_push_add) * rules.shield_push_factor,
			rules.shield_push_max)
	vel.x = push * (1.0 if global_position.x >= from_x else -1.0)
	_shield_stun_left = Knockback.shield_stun(rules, damage)
	change_state(&"shield_stun")


## Hook for combat: can a grab box catch us right now?
func can_be_grabbed() -> bool:
	var air_ok := rules != null and rules.air_grab_in_hitstun and in_damage_state() and not _air_grabbed
	return (is_grounded() or air_ok) and not is_intangible() and hitlag_frames == 0 and grabbed_by == null \
		and grabbed_target == null and not (state in UNGRABBABLE_STATES)


## Hook for combat: our grab box caught `target`. Both enter the hold.
func start_grab(target: Fighter) -> void:
	grabbed_target = target
	current_move = null
	vel = Vector2.ZERO
	change_state(&"grab_hold")
	target._caught_by(self)
	grab_started.emit(target)


func _caught_by(grabber: Fighter) -> void:
	if not is_grounded():
		_air_grabbed = true
	_release_ledge()
	grabbed_by = grabber
	current_move = null
	_continue_move = null
	vel = Vector2.ZERO
	launch_vel = Vector2.ZERO
	wants_release = false
	grab_timer = floori(rules.grab_base_frames + rules.grab_frames_per_percent * percent)
	change_state(&"grabbed")


## Hook for combat: the hold ends without a throw (timer ran out, or the
## grabber was hit). Slides at `speed` units/frame, then a short release lag.
func release_from_grab(speed: float) -> void:
	grabbed_target = null
	grabbed_by = null
	wants_release = false
	throw_pending = false
	current_move = null
	vel = Vector2(speed, 0.0)
	change_state(&"grab_release")


func _break_grab_links() -> void:
	if grabbed_target != null and grabbed_target.grabbed_by == self:
		grabbed_target.grabbed_by = null
	if grabbed_by != null and grabbed_by.grabbed_target == self:
		grabbed_by.grabbed_target = null
	grabbed_target = null
	grabbed_by = null
	wants_release = false
	throw_pending = false


## True while playing a move (attack on the ground, air_attack in the air).
func is_attacking() -> bool:
	return current_move != null and (state == &"attack" or state == &"air_attack" or state == &"pummel" or state == &"throw")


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


## stats.body_scale (1 without stats).
func body_scale() -> float:
	return stats.body_scale if stats != null else 1.0


## A hitbox placed in the world: units, x mirrored by facing, scaled with the body.
func hitbox_shape(h: HitboxData) -> CombatShape:
	var s := body_scale()
	return CombatShape.circle(_units_pos() + Vector2(h.offset.x * facing, h.offset.y) * s, h.radius * s)


## Hurtboxes placed in the world (units), from stats.hurtboxes, scaled with the body.
func hurtbox_shapes() -> Array[CombatShape]:
	var out: Array[CombatShape] = []
	var p := _units_pos()
	var s := body_scale()
	for hb in stats.hurtboxes:
		out.append(CombatShape.capsule(p + Vector2(hb.start.x * facing, hb.start.y) * s,
				p + Vector2(hb.end.x * facing, hb.end.y) * s, hb.radius * s))
	return out


## Collision capsule size before body_scale (meters). Read from the scene's
## capsule on ready unless set_body_size was called first.
var _base_capsule := Vector2(-1.0, -1.0)


## Sets the unscaled capsule size (height, radius in meters) and applies body_scale.
## Standing height in meters, with body_scale (for UI above the head).
func body_height() -> float:
	var h := _base_capsule.x if _base_capsule.x > 0.0 else 1.8
	return h * body_scale()


func set_body_size(height: float, radius: float) -> void:
	_base_capsule = Vector2(height, radius)
	apply_body_scale()


## Resizes the collision capsule and the visuals for stats.body_scale. Call
## after swapping `stats` for one with a different scale.
func apply_body_scale() -> void:
	var col := get_node_or_null(^"Collision") as CollisionShape3D
	if col != null and col.shape is CapsuleShape3D:
		var cap := col.shape as CapsuleShape3D
		if _base_capsule.x < 0.0:
			_base_capsule = Vector2(cap.height, cap.radius)
		var s := body_scale()
		var shape := CapsuleShape3D.new()  # new shape: the scene's is shared
		shape.height = _base_capsule.x * s
		shape.radius = _base_capsule.y * s
		col.shape = shape
		col.position = Vector3(0.0, shape.height * 0.5, 0.0)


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
## Damage multiplier of the current move: smash charge (1 uncharged, up to
## CombatRules.smash_charge_mult at full charge). CombatWorld scales hits by it.
func damage_scale() -> float:
	var item := stats.damage_dealt_mult if stats != null else 1.0
	if current_move == null or current_move.charge_frame <= 0:
		return item
	return item * (1.0 + (rules.smash_charge_mult - 1.0) * float(_charge) / rules.smash_charge_frames)


## Frames the current smash has charged (for the debug overlay).
func charge_frames() -> int:
	return _charge


## `as_state` overrides the state (pummel and throw play moves while holding).
func start_move(move: MoveData, as_state: StringName = &"") -> void:
	current_move = move
	move_instance += 1
	_charge = 0
	_charge_buttons = InputSource.Btn.ATTACK
	_reversed = false
	_hit_groups.clear()
	_chain_requested = false
	_continue_move = null
	_move_connected = false
	if as_state == &"":
		as_state = &"air_attack" if state in AIR_STATES else &"attack"
	if as_state == &"air_attack" and move.once_per_airtime and not (move.id in _air_moves_used):
		_air_moves_used.append(move.id)
	change_state(as_state)
	if as_state == &"attack" and not move.usable_in_air and not move.helpless_off_edge:
		_edge_stop()
	state_frame = 1
	_move_intangibility()
	_apply_move_motion(false)
	move_started.emit(move)


## The move's intangible frames (getup attack, throws).
func _move_intangibility() -> void:
	if current_move.intangible_end > 0:
		_intangible_window(current_move.intangible_start, current_move.intangible_end)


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
##
## Jab reset (Melee): a weak hit (damage <= rules.jab_reset_max_damage, no
## tumble) on a knocked-down fighter forces a getup instead.
func take_hit(kb: float, angle: float, dir_x: int, hitlag: int, damage := 0.0) -> void:
	var grounded := is_grounded() and not (state in LEDGE_STATES)
	_air_moves_used.clear()
	_clear_body_launch()  # a new hit is a new launch (CombatWorld may start one)
	if grabbed_target != null and grabbed_target.grabbed_by == self:
		grabbed_target.release_from_grab(float(facing) * stats.grab_release_speed)
	_break_grab_links()
	if (state == &"knockdown" or state == &"lying") and kb < rules.tumble_threshold \
			and damage <= rules.jab_reset_max_damage:
		vel = Vector2.ZERO
		launch_vel = Vector2.ZERO
		facing = -dir_x
		change_state(&"getup")
		start_hitlag(hitlag)
		return
	_release_ledge()
	current_move = null
	_continue_move = null
	vel = Vector2.ZERO
	launch_vel = Vector2.ZERO
	fastfalling = false
	airdodge_available = true
	facing = -dir_x  # face the attacker
	hitstun_left = Knockback.hitstun(rules, kb)
	_stunned = true
	_meteor_hit = not grounded and angle >= rules.meteor_angle_min and angle <= rules.meteor_angle_max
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


## Hook for combat: this fighter was launched hard enough to become a
## projectile (CombatRules.body_hit_min_kb). `launcher_id` gets the credit for
## its body hits and is never hit by it; `skip` are ids it must not hit either
## (whoever it was knocked off of).
func start_body_launch(launcher_id: int, skip: Array[int] = []) -> void:
	body_launcher_id = launcher_id
	body_hit_ids = skip.duplicate()


func _clear_body_launch() -> void:
	body_launcher_id = -1
	body_hit_ids.clear()


## True while this fighter's body hits what it flies into: launched hard
## enough, still in that launch's hitstun or tumble, not frozen, and moving at
## least rules.body_hit_min_speed.
func is_body_projectile() -> bool:
	return body_launcher_id >= 0 and hitlag_frames == 0 and (state == &"tumble" or state == &"hitstun") 		and launch_vel.length() >= rules.body_hit_min_speed


## Hook for combat: this fighter's body hit `target_id`; it slows down to
## rules.body_hit_keep of its launch (reflecting the horizontal part off a
## shield) and freezes in hitlag.
func on_body_hit(target_id: int, hitlag: int, shielded: bool) -> void:
	body_hit_ids.append(target_id)
	launch_vel *= rules.body_hit_keep
	if shielded:
		launch_vel.x = -launch_vel.x
	start_hitlag(hitlag)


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
	barrier_ko_side = 0
	_air_grabbed = false
	_meteor_hit = false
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
	_break_grab_links()
	_tech_window_left = 0
	_tech_lockout_left = 0
	invincible_frames = 0
	_air_moves_used.clear()
	_move_connected = false
	_stunned = false
	_clear_body_launch()
	ko_request = &""
	down_throw_started = false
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

	# Wall and ceiling techs: shield pressed in the window, still in hitstun.
	if (state == &"tumble" or state == &"hitstun") and hitstun_left > 0 and _tech_window_left > 0:
		if is_on_wall():
			_surface_tech(&"wall_tech")
			return
		if is_on_ceiling():
			_surface_tech(&"ceiling_tech")
			return

	# Walls and ceilings stop our stored velocity too. A tumbling launch into
	# them bounces off instead (Melee), or splats on a wall when it's fast
	# enough (rules.wall_splat_min_speed).
	if is_on_wall():
		var n := get_wall_normal()
		if n.x * vel.x < 0.0:
			vel.x = 0.0
		if n.x * launch_vel.x < 0.0:
			if rules.wall_splats and state == &"tumble" and absf(launch_vel.x) >= rules.wall_splat_min_speed:
				_wall_splat(int(signf(n.x)), absf(launch_vel.x))
				return
			if _can_bounce(absf(launch_vel.x)):
				launch_vel = Vector2(-launch_vel.x, launch_vel.y) * rules.surface_bounce_mult
				bounced.emit(&"wall")
			else:
				launch_vel.x = 0.0
	if is_on_ceiling():
		vel.y = minf(vel.y, 0.0)
		if _can_bounce(launch_vel.y):
			launch_vel = Vector2(launch_vel.x, -launch_vel.y) * rules.surface_bounce_mult
			bounced.emit(&"ceiling")
		else:
			launch_vel.y = minf(launch_vel.y, 0.0)

	_resolve_platforms(prev_feet)
	_resolve_barriers()

	var grounded := is_grounded()
	if grounded:
		touched_ground_since_ledge = true
	if state in AIR_STATES and grounded and vel.y + launch_vel.y <= 0.0:
		_land()
	elif state in GROUND_STATES and grounded_before and not grounded:
		_leave_ground()


## Closed side barriers (run arenas) hold us in. In hitstun or tumble they
## zap: a strong enough launch (rules.barrier_ko_speed) or high enough damage
## (rules.barrier_ko_percent) carries us through and CombatWorld KOs us for
## crossing; anything weaker bounces back off with damage and hitlag.
func _resolve_barriers() -> void:
	for b: SideBarrier in get_tree().get_nodes_in_group(&"side_barriers"):
		if b.open or not b.covers(global_position.y):
			continue
		var lim := b.limit_x()
		if (global_position.x - lim) * b.side <= 0.0:
			continue
		if in_damage_state():
			if (global_position.x - b.line_x()) * b.side > 0.0 and barrier_ko_side == b.side:
				continue  # sent through by the zap rule: CombatWorld KOs us this tick
			if _barrier_zap(b):
				continue
		global_position.x = lim
		if vel.x * b.side > 0.0:
			vel.x = 0.0
		if launch_vel.x * b.side > 0.0:
			launch_vel.x = 0.0


## Hitting barrier `b` in hitstun. True = KO: we keep going through the line.
## False = zapped: damage, hitlag, and the launch bounces back (the caller
## clamps us inside).
func _barrier_zap(b: SideBarrier) -> bool:
	var speed := maxf(launch_vel.x * b.side, 0.0)
	if speed < rules.barrier_zap_min_speed:
		return false  # a touch, not an impact: just blocked
	var kills := speed >= rules.barrier_ko_speed or percent + rules.barrier_damage >= rules.barrier_ko_percent
	# The rezap cooldown only stops repeated bounce zaps (zap lock); a KO
	# impact always goes through (playtest: a pile of enemies body-hitting
	# each other into the barrier at 999% kept the cooldown alive forever).
	if _zap_cooldown > 0 and not kills:
		return false
	_zap_cooldown = rules.barrier_rezap_frames
	percent = minf(percent + rules.barrier_damage, rules.max_percent)
	if kills:
		barrier_ko_side = b.side
		global_position.x = b.line_x() + b.side * 0.05
		barrier_shocked.emit(b.side, true)
		return true
	launch_vel.x = -launch_vel.x * rules.barrier_bounce_mult
	if vel.x * b.side > 0.0:
		vel.x = -vel.x * rules.barrier_bounce_mult
	start_hitlag(rules.barrier_hitlag)
	barrier_shocked.emit(b.side, false)
	return false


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


## True if a tumbling launch hitting a surface at `speed` (units/frame into
## it) bounces off (Melee). Non-tumble hitstun never bounces.
func _can_bounce(speed: float) -> bool:
	return state == &"tumble" and speed >= rules.bounce_min_speed


## Melee floor bounce: the vertical launch is reflected and cut by
## rules.ground_bounce_mult, the horizontal part kept. Still tumbling with
## the same hitstun (Melee doesn't reduce it); no knockdown, jumps not refreshed.
func _ground_bounce() -> void:
	launch_vel.y = -launch_vel.y * rules.ground_bounce_mult
	vel.y = 0.0
	fastfalling = false
	on_platform = null
	bounced.emit(&"ground")


func _land() -> void:
	# Tumbling into the floor fast enough, with no tech: bounce, don't land.
	if state == &"tumble" and _tech_window_left <= 0 and _can_bounce(-launch_vel.y):
		_ground_bounce()
		return
	var kind := &"normal"
	var next := &"landing"
	var landing_move: MoveData = null
	if state == &"airdodge":
		kind = &"wavedash"
		vel.x *= stats.wavedash_speed_mult
		_landing_lag = stats.wavedash_lag
	elif state == &"helpless":
		kind = &"helpless"
		_landing_lag = _helpless_lag if _helpless_lag >= 0 else stats.helpless_landing_lag
		_helpless_lag = -1
	elif state == &"air_attack":
		# Landing in an autocancel window: normal landing lag. Otherwise the
		# aerial's own (short: our design halves Melee's, like an L-cancel).
		kind = &"aerial"
		var m := current_move
		var auto := (m.autocancel_before > 0 and state_frame <= m.autocancel_before) \
			or (m.autocancel_from > 0 and state_frame >= m.autocancel_from)
		_landing_lag = stats.landing_lag if auto else m.landing_lag
		if m.landing_slot != &"" and moveset != null:
			landing_move = moveset.get_move(m.landing_slot)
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
		kind = &"tumble"
		hitstun_left = 0
		next = &"knockdown"  # missed tech: bounce, then lie down
		if _tech_window_left > 0:
			kind = &"tech"
			_tech_window_left = 0
			launch_vel = Vector2.ZERO
			vel.x = 0.0
			var sx := _stick().x
			if absf(sx) >= stats.tech_roll_stick:
				_roll_side = int(signf(sx))
				next = &"tech_roll"
			else:
				next = &"tech_in_place"
	elif state == &"shield_break":
		kind = &"shield_break"
		next = &"dizzy"
	else:
		_landing_lag = stats.landing_lag
	vel.y = 0.0
	launch_vel.y = 0.0
	fastfalling = false
	jumps_left = stats.air_jumps
	airdodge_available = true
	_air_moves_used.clear()
	_stunned = _stunned and next == &"hitstun_ground"
	if kind == &"aerial" and current_move.land_continue_slot != &"" and moveset != null:
		var g := moveset.get_move(current_move.land_continue_slot)
		if g != null:
			# The ground version picks up on the same frame (same instance,
			# so nothing it already hit gets hit again).
			var f := state_frame
			current_move = g
			change_state(&"attack")
			state_frame = f
			landed.emit(&"special")
			return
	if landing_move != null:
		# The dive kick's landing: a ground move with its own hitbox and lag.
		start_move(landing_move, &"attack")
		landed.emit(&"special")
		return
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
	elif state == &"attack" and current_move != null and current_move.helpless_off_edge:
		_helpless_lag = current_move.helpless_landing_lag
		current_move = null
		change_state(&"helpless")
	elif state == &"attack" and current_move != null and current_move.usable_in_air:
		# A move that works in the air (up special) carries on, same frame.
		var f := state_frame
		change_state(&"air_attack")
		state_frame = f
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


## Melee: jumpsquat and ground attacks stop at an edge instead of sliding off
## (which cancelled them, so a jump or attack pressed at the edge was lost).
## Moves meant to go off (usable in the air, helpless_off_edge) still do.
func _edge_stop() -> void:
	if vel.x != 0.0 and is_grounded() and not _floor_at(vel.x * UNIT):
		vel.x = 0.0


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
	if _try_special():
		return true
	if _buffered(InputSource.Btn.JUMP, stats.input_buffer):
		input.consume(InputSource.Btn.JUMP)
		change_state(&"jumpsquat")
		return true
	if _try_grab():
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
	_edge_stop()


func _tick_jumpsquat() -> void:
	_apply_traction()
	_edge_stop()
	# Melee jump cancel: attack in jumpsquat = up smash, grab = standing grab.
	var us := moveset.get_move(&"usmash") if moveset != null else null
	if us != null and _buffered(InputSource.Btn.ATTACK, 1):
		input.consume(InputSource.Btn.ATTACK)
		_start_fresh(us)
		return
	if _buffered(InputSource.Btn.GRAB, 1) and _try_grab():
		return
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
	if not (state in [&"shield", &"shield_stun", &"shield_break", &"dizzy"]):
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
	if _try_grab():  # attack in shield = shield grab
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


## Shieldstun: the shield stays up and keeps draining; no actions. Slides on
## the pushback. Then back to shield if still held.
func _tick_shield_stun() -> void:
	_apply_traction()
	shield_health = maxf(shield_health - stats.shield_drain, 0.0)
	if shield_health <= 0.0:
		change_state(&"shield_break")
		return
	if _shield_stun_left <= 0:
		if input.held(InputSource.Btn.DODGE):
			change_state(&"shield")
		elif stats.front_guard:
			_end_action()  # the riot shield stays up: no release lag
		else:
			change_state(&"shield_release")
		return
	_shield_stun_left -= 1


## Shield break: pop straight up, fall, then dizzy on landing (Melee).
func _enter_shield_break() -> void:
	shield_health = 0.0
	current_move = null
	launch_vel = Vector2.ZERO
	vel = Vector2(0.0, stats.shield_break_pop)
	on_platform = null


func _tick_shield_break() -> void:
	_apply_gravity()


## Dizzy after a shield break: (400 - percent) + 90 frames (CombatRules),
## no actions, then shield health resets to stats.shield_break_reset.
## (Melee lets mashing shorten this a little; not modelled.)
func _enter_dizzy() -> void:
	vel.x = 0.0
	_dizzy_frames = Knockback.shield_break_stun(rules, percent)


func _tick_dizzy() -> void:
	_apply_traction()
	if state_frame >= _dizzy_frames:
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
	if moveset == null:
		return false
	var c := input.cstick_press()
	if c != Vector2i.ZERO:
		return _try_cstick(c)
	if not _buffered(InputSource.Btn.ATTACK, stats.input_buffer):
		return false
	var continuing := _continue_move != null and state == &"idle"
	_route_facing = facing
	var slot := _follow_up_slot(_continue_move) if continuing else _attack_slot()
	var m := _move_for(slot)
	if m == null:
		return false
	input.consume(InputSource.Btn.ATTACK)
	facing = _route_facing
	if continuing:
		start_move(m)
	else:
		_start_fresh(m)
	return true


## A fresh move from input: new jab string, then the move.
func _start_fresh(m: MoveData) -> void:
	jab_toggles = 0
	jab_toggles_dropped = 0
	start_move(m)


## The usable move in `slot` here: its "_air" variant first when airborne
## (e.g. special_neutral_air), else the slot itself. Null if none.
func _move_for(slot: StringName) -> MoveData:
	if moveset == null or slot == &"":
		return null
	var in_air := state in AIR_STATES
	var m: MoveData = null
	if in_air:
		m = moveset.get_move(StringName(String(slot) + "_air"))
	if m == null:
		m = moveset.get_move(slot)
	if m == null or not (m.usable_in_air if in_air else m.usable_on_ground):
		return null
	if in_air and m.once_per_airtime and m.id in _air_moves_used:
		return null
	return m


## Melee C-stick: a smash that way on the ground (backward turns around), an
## aerial that way in the air. Charges while attack or grab is held.
func _try_cstick(c: Vector2i) -> bool:
	var slot: StringName
	_route_facing = facing
	if state in AIR_STATES:
		slot = _aerial_slot(Vector2(c), false)
	elif c.y > 0:
		slot = &"usmash"
	elif c.y < 0:
		slot = &"dsmash"
	else:
		_route_facing = c.x
		slot = &"fsmash"
	var m := _move_for(slot)
	if m == null:
		return false
	facing = _route_facing
	input.consume(InputSource.Btn.ATTACK)
	_start_fresh(m)
	_charge_buttons = InputSource.Btn.ATTACK | InputSource.Btn.GRAB
	return true


## Specials by stick: up, side, down, or neutral (special button, X / K).
func _try_special() -> bool:
	if moveset == null or not _buffered(InputSource.Btn.SPECIAL, stats.input_buffer):
		return false
	var s := _stick()
	var slot := &"special_neutral"
	if s.length() >= stats.walk_threshold:
		if absf(s.y) >= absf(s.x):
			slot = &"special_up" if s.y > 0.0 else &"special_down"
		else:
			slot = &"special_side"
	var m := _move_for(slot)
	if m == null:
		if _used_this_airtime(slot):
			# Used up: the press does nothing (it must not stay buffered and
			# become a neutral special once the stick is let go).
			input.consume(InputSource.Btn.SPECIAL)
		return false
	input.consume(InputSource.Btn.SPECIAL)
	if input.jump_from_tap():
		input.consume(InputSource.Btn.JUMP)  # up + special with tap jump: no jump
	if slot == &"special_side":
		facing = int(signf(s.x))
	_start_fresh(m)
	return true


## True if `slot` (its "_air" variant first) is a once_per_airtime move
## already used in this airtime.
func _used_this_airtime(slot: StringName) -> bool:
	if moveset == null or not (state in AIR_STATES):
		return false
	var m := moveset.get_move(StringName(String(slot) + "_air"))
	if m == null:
		m = moveset.get_move(slot)
	return m != null and m.once_per_airtime and m.id in _air_moves_used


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
## Sets _route_facing for back tilts and smashes, which turn around.
func _attack_slot() -> StringName:
	var s := _stick()
	var neutral := s.length() < stats.walk_threshold
	if state in AIR_STATES:
		return _aerial_slot(s, neutral)
	# Melee smash input: the stick flicked within smash_input_window frames.
	var w := rules.smash_input_window
	var fx := input.flicked_within(0, w)
	var fy := input.flicked_within(1, w)
	if fy != 0 and (fx == 0 or absf(s.y) >= absf(s.x)):
		return &"usmash" if fy > 0 else &"dsmash"
	if fx != 0:
		_route_facing = fx
		return _angled(&"fsmash", s.y)
	if state == &"dash" or state == &"run":
		return &"dash_attack"
	if neutral:
		return &"jab_1"
	if absf(s.y) > absf(s.x):
		return &"utilt" if s.y > 0.0 else &"dtilt"
	_route_facing = int(signf(s.x))
	return _angled(&"ftilt", s.y)


func _aerial_slot(s: Vector2, neutral: bool) -> StringName:
	if neutral:
		return &"nair"
	if absf(s.y) > absf(s.x):
		return &"uair" if s.y > 0.0 else &"dair"
	return &"fair" if signf(s.x) == facing else &"bair"


## Angled variant of a forward tilt / smash: slot_up, slot or slot_down.
func _angled(slot: StringName, y: float) -> StringName:
	if y >= stats.angled_stick:
		return StringName(String(slot) + "_up")
	if y <= -stats.angled_stick:
		return StringName(String(slot) + "_down")
	return slot


func _tick_attack() -> void:
	if _connect_follow_up():
		return
	if _charging():
		return
	_move_reverse()
	_move_intangibility()
	if _move_step():
		return
	if _apply_travel():
		return
	_apply_move_motion(true)
	if not current_move.usable_in_air and not current_move.helpless_off_edge:
		_edge_stop()


func _tick_air_attack() -> void:
	if _connect_follow_up():
		return
	if _charging():
		return
	_move_reverse()
	_move_intangibility()
	var m := current_move
	if m.ledge_grab_from > 0 and state_frame >= m.ledge_grab_from and _try_ledge_grab(true):
		return
	if _move_step():
		return
	if _apply_travel():
		return
	_check_fast_fall()
	_apply_move_motion(true)


## Melee search-then-hit (MoveData.hit_slot): on the first free frame after
## the move connected, stop dead and play the hit move from frame 1.
func _connect_follow_up() -> bool:
	if not _move_connected:
		return false
	var next := hit_follow_up()
	if next == null:
		return false
	vel = Vector2.ZERO
	fastfalling = false
	start_move(next)
	return true


## Smash charge: while the charge buttons stay held, the move waits on its
## charge frame (up to rules.smash_charge_frames), standing still.
func _charging() -> bool:
	var m := current_move
	if m.charge_frame <= 0 or state_frame != m.charge_frame + 1 or _charge >= rules.smash_charge_frames:
		return false
	var held := false
	for b in InputSource.ALL_BUTTONS:
		if (_charge_buttons & b) != 0 and input.held(b):
			held = true
	if not held:
		return false
	_charge += 1
	state_frame = m.charge_frame
	_apply_traction()
	return true


## Turn the move around on a backward stick inside its reverse window (once).
func _move_reverse() -> void:
	var m := current_move
	if _reversed or m.reverse_window_end <= 0 or state_frame > m.reverse_window_end:
		return
	if _stick().x * facing <= -stats.walk_threshold:
		facing = -facing
		_reversed = true


## Up-special travel: pick the direction on travel_start (stick, any angle;
## neutral = up), then fly that way until travel_end. True while travelling.
func _apply_travel() -> bool:
	var m := current_move
	if m.travel_start <= 0 or state_frame < m.travel_start or state_frame > m.travel_end:
		return false
	if state_frame == m.travel_start:
		var s := _stick()
		_travel_dir = s.normalized() if s.length() >= stats.walk_threshold else Vector2(0.0, 1.0)  # +y = up
		if absf(_travel_dir.x) > 0.001:
			facing = int(signf(_travel_dir.x))
	vel = _travel_dir * m.travel_speed
	fastfalling = false
	return true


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
	elif state == &"air_attack" and m.ends_helpless:
		_helpless_lag = m.helpless_landing_lag
		change_state(&"helpless")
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
	if _try_meteor_cancel():
		return
	if hitstun_left <= 0:
		_stunned = false
		change_state(&"airborne")
		_tick_airborne()
		return
	hitstun_left -= 1
	_apply_gravity()


## Hitstun along the ground: slides on the launch, friction on our own speed.
func _tick_hitstun_ground() -> void:
	_apply_traction()
	if hitstun_left <= 0:
		_stunned = false
		_end_action()
		return
	hitstun_left -= 1


## Tumble: no control during hitstun. After it, the fighter can drift, fast
## fall, double jump, airdodge, attack or grab a ledge, but landing still means
## a knockdown unless it techs (shield in the tech window) or acted (Melee).
func _tick_tumble() -> void:
	if _try_meteor_cancel():
		return
	if hitstun_left > 0:
		hitstun_left -= 1
		_apply_gravity()
		return
	_stunned = false
	if _try_ledge_grab():
		return
	_check_fast_fall()
	if _air_actions():
		return
	_apply_gravity()
	_apply_air_drift()


## Missed tech: bounce for stats.knockdown_frames (hittable: jab resets), then lie.
func _tick_knockdown() -> void:
	_apply_traction()
	if state_frame >= stats.knockdown_frames:
		change_state(&"lying")


func _enter_lying() -> void:
	launch_vel = Vector2.ZERO


## Lying: stick up = stand, stick left / right = getup roll, attack = getup
## attack (moveset slot getup_attack). Forced to stand after stats.lying_max_frames.
func _tick_lying() -> void:
	_apply_traction()
	var ga := moveset.get_move(&"getup_attack") if moveset != null else null
	if ga != null and _buffered(InputSource.Btn.ATTACK, stats.input_buffer):
		input.consume(InputSource.Btn.ATTACK)
		start_move(ga)
		return
	var s := _stick()
	if s.y >= stats.getup_stick:
		change_state(&"getup")
	elif absf(s.x) >= stats.tech_roll_stick:
		_roll_side = int(signf(s.x))
		change_state(&"getup_roll")
	elif state_frame >= stats.lying_max_frames:
		change_state(&"getup")


func _enter_getup() -> void:
	vel.x = 0.0
	launch_vel = Vector2.ZERO


func _tick_getup() -> void:
	_intangible_window(1, stats.getup_intangible_end)
	if state_frame >= stats.getup_frames:
		_end_action()


func _enter_getup_roll() -> void:
	vel.x = 0.0
	launch_vel = Vector2.ZERO


## Forward (toward facing) or back; back rolls stay intangible longer (Melee).
func _tick_getup_roll() -> void:
	var forward := _roll_side == facing
	_intangible_window(1, stats.getup_roll_forward_intangible_end if forward else stats.getup_roll_back_intangible_end)
	_roll_motion(_roll_side, stats.getup_roll_distance, stats.getup_roll_move_frames)
	if state_frame >= stats.getup_roll_frames:
		_end_action()


func _tick_tech_in_place() -> void:
	_intangible_window(1, stats.tech_intangible_end)
	if state_frame >= stats.tech_frames:
		_end_action()


func _tick_tech_roll() -> void:
	_intangible_window(1, stats.tech_roll_intangible_end)
	_roll_motion(_roll_side, stats.tech_roll_distance, stats.tech_roll_move_frames)
	if state_frame >= stats.tech_roll_frames:
		_end_action()


## Covers `distance` units evenly over frames 1..move_frames, stopping at edges.
func _roll_motion(dir: int, distance: float, move_frames: int) -> void:
	vel.x = 0.0
	if state_frame >= 1 and state_frame <= move_frames:
		var speed := dir * distance / move_frames
		if _floor_at(speed * UNIT):
			vel.x = speed


## Wall / ceiling tech: stop against it, intangible, then fall (no wall-tech jump yet).
func _surface_tech(s: StringName) -> void:
	_tech_window_left = 0
	vel = Vector2.ZERO
	launch_vel = Vector2.ZERO
	hitstun_left = 0
	change_state(s)


## Wall splat: a tumbling launch hit the wall at `speed` units/frame (at least
## rules.wall_splat_min_speed). The fighter sticks to the wall, takes bonus
## damage (speed * rules.wall_splat_damage_per_speed, capped) and freezes in
## that damage's hitlag. Decided now, applied when the splat ends: a KO if the
## percent after the bonus reaches stats.wall_splat_ko_percent, or the speed
## reaches stats.wall_splat_ko_speed (when set); otherwise a drop into tumble
## and a knockdown. `normal_x` points away from the wall.
func _wall_splat(normal_x: int, speed: float) -> void:
	var dmg := minf(speed * rules.wall_splat_damage_per_speed, rules.wall_splat_damage_max)
	percent = minf(percent + dmg, rules.max_percent)
	_splat_normal = normal_x
	_splat_ko = percent >= stats.wall_splat_ko_percent 		or (stats.wall_splat_ko_speed > 0.0 and speed >= stats.wall_splat_ko_speed)
	launch_vel = Vector2.ZERO
	vel = Vector2.ZERO
	velocity = Vector3.ZERO
	hitstun_left = 0
	fastfalling = false
	facing = normal_x  # back to the wall
	last_hit["splat_damage"] = dmg
	last_hit["splat_speed"] = speed
	change_state(&"wall_splat")
	start_hitlag(Knockback.hitlag(rules, dmg))
	wall_splatted.emit(_splat_ko)


## Stuck to the wall for rules.wall_splat_frames (hittable). Then a KO
## (ko_request, carried out by the CombatWorld with the KO effect at the
## wall), or a drop: tumble with rules.wall_splat_drop_stun hitstun, pushed
## slightly off the wall, landing in a knockdown unless it techs.
func _tick_wall_splat() -> void:
	vel = Vector2.ZERO
	launch_vel = Vector2.ZERO
	if state_frame < rules.wall_splat_frames:
		return
	if _splat_ko:
		ko_request = &"left" if _splat_normal > 0 else &"right"
		return
	hitstun_left = rules.wall_splat_drop_stun
	_stunned = true
	vel = Vector2(_splat_normal * rules.wall_splat_drop_push, 0.0)
	change_state(&"tumble")


## True if the wall splat in progress ends in a KO (for AI and debug).
func splat_will_ko() -> bool:
	return state == &"wall_splat" and _splat_ko


func _tick_wall_tech() -> void:
	vel = Vector2.ZERO
	_intangible_window(1, stats.wall_tech_intangible_end)
	if state_frame >= stats.wall_tech_frames:
		change_state(&"airborne")


func _tick_ceiling_tech() -> void:
	vel = Vector2.ZERO
	_intangible_window(1, stats.ceiling_tech_intangible_end)
	if state_frame >= stats.ceiling_tech_frames:
		change_state(&"airborne")


# =============================================================================
# Grabs (CombatWorld catches, places the held fighter, throws and releases)
# =============================================================================

## Grab button, or attack while shielding / holding shield (Melee shield grab).
## From a dash or run: dash grab.
func _try_grab() -> bool:
	if moveset == null:
		return false
	var by_attack := input.held(InputSource.Btn.DODGE) and _buffered(InputSource.Btn.ATTACK, stats.input_buffer)
	if not (by_attack or _buffered(InputSource.Btn.GRAB, stats.input_buffer)):
		return false
	var m := moveset.get_move(&"dash_grab" if state == &"dash" or state == &"run" else &"grab")
	if m == null:
		return false
	input.consume(InputSource.Btn.GRAB)
	input.consume(InputSource.Btn.ATTACK)
	start_move(m)
	return true


func _holding() -> bool:
	return grabbed_target != null and grabbed_target.grabbed_by == self


## Holding: attack = pummel, stick = throw that way (a down throw may become a
## trap or ledge finisher, see down_throw_started).
func _tick_grab_hold() -> void:
	_apply_traction()
	if not _holding():
		grabbed_target = null
		_end_action()
		return
	if _buffered(InputSource.Btn.GRAB, 1):
		input.consume(InputSource.Btn.GRAB)  # grab again while holding does nothing (and isn't buffered on)
	var pm := moveset.get_move(&"pummel") if moveset != null else null
	if pm != null and _buffered(InputSource.Btn.ATTACK, stats.input_buffer):
		input.consume(InputSource.Btn.ATTACK)
		start_move(pm, &"pummel")
		return
	var slot := _throw_slot()
	var m := moveset.get_move(slot) if moveset != null and slot != &"" else null
	if m != null:
		_throw_scale = grabbed_target.stats.weight / 100.0 if m.weight_scaled_speed else 1.0
		start_move(m, &"throw")
		down_throw_started = slot == &"dthrow"


## Hook for traps: plays `move` (a trap finisher) as a throw toward `dir`
## (-1 / 1). The held fighter stays held until the move's release frame; the
## CombatWorld then hands it to the trap instead of a throw launch.
func start_trap_throw(move: MoveData, dir: int) -> void:
	facing = dir
	_throw_scale = 1.0
	start_move(move, &"throw")


func _throw_slot() -> StringName:
	var s := _stick()
	if s.length() < stats.walk_threshold:
		return &""
	if absf(s.y) > absf(s.x):
		return &"uthrow" if s.y > 0.0 else &"dthrow"
	return &"fthrow" if signf(s.x) == facing else &"bthrow"


func _tick_pummel() -> void:
	_apply_traction()
	if not _holding():
		grabbed_target = null
		_end_action()
	elif state_frame > current_move.total_frames:
		change_state(&"grab_hold")


## Throw frames scaled by the victim's weight for weight-dependent throws.
func _throw_frame(f: int) -> int:
	return ceili(f * _throw_scale)


func _tick_throw() -> void:
	_apply_traction()
	_move_intangibility()
	if _holding() and state_frame == _throw_frame(current_move.throw_release_frame):
		throw_pending = true
	if state_frame > _throw_frame(current_move.total_frames):
		grabbed_target = null
		_end_action()


## Held: frozen in place by CombatWorld. Each tick takes a frame off the hold,
## each mash input (any button press or stick flick) rules.grab_mash_frames more.
func _tick_grabbed() -> void:
	vel = Vector2.ZERO
	if grabbed_by == null:
		_end_action()
		return
	grab_timer -= 1 + _mash_inputs() * int(rules.grab_mash_frames)
	if grab_timer <= 0:
		wants_release = true


func _mash_inputs() -> int:
	var n := 0
	for b in InputSource.ALL_BUTTONS:
		if input.pressed(b):
			n += 1
	if input.flick_x() != 0:
		n += 1
	if input.flick_y() != 0:
		n += 1
	return n


func _tick_grab_release() -> void:
	_apply_traction()
	if state_frame >= stats.grab_release_frames:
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
	if _try_special():
		return true
	if jumps_left > 0 and _buffered(InputSource.Btn.JUMP, stats.input_buffer):
		input.consume(InputSource.Btn.JUMP)
		if state != &"airborne":
			change_state(&"airborne")
		jumps_left -= 1
		vel.y = stats.double_jump
		vel.x = _stick().x * stats.double_jump_h
		fastfalling = false
		air_jumped.emit()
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


## Helpless (special fall): drift (reduced), fast fall and ledge grabs only,
## until landing.
func _tick_helpless() -> void:
	if _try_ledge_grab():
		return
	_check_fast_fall()
	_apply_gravity()
	_apply_air_drift(stats.helpless_drift_mult)


# =============================================================================
# Ledge states
# =============================================================================

## `rising` also allows it while moving up (up special travel).
func _try_ledge_grab(rising := false) -> bool:
	if vel.y > 0.0 and not rising:
		return false
	var pos := global_position
	for l: Ledge in get_tree().get_nodes_in_group(&"ledges"):
		if _ledge_cooldowns.has(l):
			continue
		if l.occupied_by != null and l.occupied_by != self:
			continue
		var lp := l.global_position
		var s := body_scale()
		var outward := (pos.x - lp.x) * l.facing_out / s
		var dy := (lp.y - pos.y) / s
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
	_air_moves_used.clear()
	intangible_frames = stats.ledge_intangible if touched_ground_since_ledge else 0
	touched_ground_since_ledge = false
	global_position = _hang_position(l)
	change_state(&"ledge_hang")


func _hang_position(l: Ledge) -> Vector3:
	return l.global_position + Vector3(l.facing_out * 0.4, -1.4, 0.0) * body_scale()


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
# KO
# =============================================================================

## Waiting off-screen after a blast-zone KO; respawns at spawn_point with 0%
## and respawn invincibility after rules.respawn_delay frames.
func _tick_ko() -> void:
	vel = Vector2.ZERO
	if state_frame >= rules.respawn_delay:
		respawn(spawn_point)
		invincible_frames = rules.respawn_invincible_frames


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
	&"lying": Color(0.45, 0.3, 0.3),
	&"getup": Color(0.6, 0.6, 0.9),
	&"getup_roll": Color(0.6, 0.6, 0.9),
	&"tech_in_place": Color(0.3, 1.0, 1.0),
	&"tech_roll": Color(0.3, 1.0, 1.0),
	&"wall_tech": Color(0.3, 1.0, 1.0),
	&"ceiling_tech": Color(0.3, 1.0, 1.0),
	&"shield_stun": Color(0.55, 0.7, 0.9),
	&"dizzy": Color(0.75, 0.35, 1.0),
	&"grab_hold": Color(0.95, 0.8, 0.4),
	&"pummel": Color(0.95, 0.8, 0.4),
	&"throw": Color(0.95, 0.8, 0.4),
	&"grabbed": Color(0.8, 0.5, 0.2),
	&"grab_release": Color(0.7, 0.7, 0.5),
	&"wall_splat": Color(1.0, 0.45, 0.1),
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
		var vs := body_scale()
		_visual.scale = Vector3(facing * vs, vs, vs)
		_visual.visible = state != &"ko"
	if _shield_bubble:
		_shield_bubble.visible = is_shielding() and not stats.front_guard
		var health := shield_health / stats.shield_max
		var bs := body_scale()
		_shield_bubble.scale = Vector3.ONE * shield_scale() * bs
		_shield_bubble.position = Vector3(stats.shield_center.x * facing, stats.shield_center.y, 0.0) * bs * UNIT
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
