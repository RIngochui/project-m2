class_name EnemyInput
extends InputSource
## Enemy AI. Drives an enemy Fighter the way a player would: it moves a
## virtual stick and presses virtual buttons, and the Fighter's own movement
## and combat code does the rest. It never sets a position or a velocity, so
## enemies play by exactly the player's rules (and lose to them the same way).
##
## It decides once per tick, in poll(), from read-only world state: its own
## fighter, its target (position, state, facing, percent) as seen
## archetype.reaction_frames ago, and the ground around it. All randomness
## comes from the RandomNumberGenerator it is given (the room's seeded one),
## so the same seed and the same player inputs replay the same fight.
##
## Modes:
## - wait: no attack token. Keep a spacing distance from the target, drift,
##   switch sides now and then, taunt, shield or spot dodge attacks it sees
##   coming, and ask the AttackDirector for a token (archetype.aggression).
## - approach: holds a token and has picked a move (EnemyMoveChoice). Get in
##   range and press it. Gives the token back after approach_timeout.
## - attack: the move is pressed. The token goes back as soon as the move's
##   last active frame is over (hit or whiff), or a grab's throw ends.
## - shield: holding shield against a threat; may shield grab.
## Whatever the mode, getting hit or KO'd gives the token back. Damage states
## DI and tech, a grabbed enemy mashes, a knocked-down one gets up, an
## off-stage one recovers (double jump, airdodge toward the ledge, getup).

const WAIT := &"wait"
const APPROACH := &"approach"
const ATTACK := &"attack"
const SHIELD := &"shield"
## States the AI can start ground actions (moves, shield, jumps) from.
const GROUND_ACTION_STATES := [&"idle", &"walk", &"dash", &"run", &"run_brake"]
## States that end whatever the AI was doing: the token goes back.
const INTERRUPTED_STATES := [&"hitstun", &"tumble", &"hitstun_ground", &"grabbed", &"knockdown", &"lying",
		&"shield_break", &"dizzy", &"grab_release", &"ledge_hang", &"wall_splat"]
## States a ground move (not a dash attack) can be pressed from.
const STANDING_STATES := [&"idle", &"walk", &"run_brake"]
## Stick values the AI uses.
const TILT := 0.6
const TURN := 0.3
## Frames a pressed attack has to start before the AI gives the token back.
## Longer than the fighter's input buffer, so a stale press can't fire later.
const PRESS_TIMEOUT := 6
## Meters ahead the AI checks for ground before moving (doesn't walk off).
const EDGE_LOOK := 0.8
## Meters down the AI looks for ground before it decides it is off-stage.
const STAGE_PROBE := 40.0
## Off-stage: airdodge toward the ledge once this close to it (meters).
const AIRDODGE_REACH := 3.2

var fighter: Fighter
var archetype: EnemyArchetype
var rng: RandomNumberGenerator
## Null = no crowd limit (every token request succeeds).
var director: AttackDirector
## The fighter this enemy fights (the player).
var target: Fighter

var mode: StringName = WAIT
## The move being approached or played.
var plan: EnemyMoveChoice = null

# This tick's virtual controller.
var _out_stick := Vector2.ZERO
var _out_cstick := Vector2.ZERO
var _out_buttons := 0

## Target snapshots, newest first (see _observe).
var _seen: Array[Dictionary] = []
var _has_token := false
var _wants_token := false
var _cooldown := 0
var _think_left := 0
var _mode_frames := 0
var _wait_distance := 40.0
## Which side of the target the enemy wants to wait on (-1 left, 1 right; 0 = current side).
var _side := 0
var _taunt_left := 0
var _shield_left := 0
var _shield_grab_armed := false
var _reacted_instance := -1
var _hits_seen := 0
var _di_stick := Vector2.ZERO
var _di_hit := -1
var _tech_fall_rolled := false
var _tech_this_fall := false
var _getup_wait := -1
var _ledge_wait := -1
# Attack bookkeeping.
var _instance_at_press := 0
var _attack_press_tick := 0
var _started := false
var _air_frames := 0
var _hop_dir := 1
var _jump_hold := 0
var _pummels_left := 0
var _throw_slot: StringName = &""
var _hold_frames := 0
var _follow_up_pending := false
## A navigation jump is in flight (onto a platform, across a gap): steer to
## _nav_goal (units, the landing surface) and double jump when short.
var _nav_active := false
var _nav_goal := Vector2.ZERO


func _init(f: Fighter = null, arch: EnemyArchetype = null, random: RandomNumberGenerator = null,
		dir: AttackDirector = null) -> void:
	super()
	fighter = f
	archetype = arch
	rng = random
	director = dir
	if arch != null and random != null:
		_wait_distance = rng.randf_range(arch.wait_distance_min, arch.wait_distance_max) * _size()
		_think_left = rng.randi_range(arch.think_min, arch.think_max)


## Decides this tick's inputs, then records them like any InputSource.
func poll() -> void:
	_decide()
	super.poll()


func _read_stick() -> Vector2:
	return _out_stick


func _read_cstick() -> Vector2:
	return _out_cstick


func _read_buttons() -> int:
	return _out_buttons


## True while this enemy holds attack tokens.
func has_token() -> bool:
	return _has_token


# =============================================================================
# Decision
# =============================================================================

func _decide() -> void:
	_out_stick = Vector2.ZERO
	_out_cstick = Vector2.ZERO
	_out_buttons = 0
	if fighter == null or archetype == null or not fighter.is_inside_tree():
		return
	_observe()
	_mode_frames += 1
	_cooldown = maxi(_cooldown - 1, 0)
	_think_left -= 1
	var f := fighter
	if director != null and _has_token and not director.holds(f):
		_has_token = false  # the director dropped it (KO'd, or cleared)
	if f.is_ko():
		_reset_after_interrupt()
		return
	if f.hits_taken != _hits_seen:
		_hits_seen = f.hits_taken
		if not f.last_hit.get("shielded", false):
			_reset_after_interrupt()
		elif mode == SHIELD and rng.randf() < archetype.shield_grab_chance:
			_shield_grab_armed = true
	if f.state in INTERRUPTED_STATES and (_has_token or mode != WAIT):
		_reset_after_interrupt()  # hit, grabbed or knocked out of its plan
	if f.hitlag_frames > 0:
		if f.state in Fighter.DAMAGE_STATES:
			_hold_di()
		elif mode == SHIELD:
			_out_buttons |= Btn.DODGE
		return
	if _damaged_state():
		return
	match f.state:
		&"grab_hold", &"pummel", &"throw":
			_hold_tick()
			return
		&"shield", &"shield_stun":
			if mode != SHIELD and mode != ATTACK:
				_set_mode(WAIT)
			_shield_tick()
			return
	if f.state == &"jumpsquat" and mode != ATTACK:
		if _jump_hold > 0:
			_jump_hold -= 1
			_out_buttons |= Btn.JUMP  # held through jumpsquat: full hop
		_out_stick = Vector2(stick().x, 0.0)
		return
	if f.is_grounded() and f.state != &"jumpsquat":
		_nav_active = false
	if _nav_active and f.state == &"airborne":
		_nav_air()
		return
	if not f.is_grounded() and _offstage():
		_recover()
		return
	match mode:
		ATTACK:
			_attack_tick()
		APPROACH:
			_approach_tick()
		SHIELD:
			_set_mode(WAIT)
			_wait_tick()
		_:
			_wait_tick()


## Remembers what the target looks like this tick. Decisions read the
## snapshot from reaction_frames ago (see _target).
func _observe() -> void:
	var t := target
	var snap := {"valid": false}
	if is_instance_valid(t) and t.is_inside_tree():
		var m := t.current_move if t.is_attacking() else null
		snap = {
			"valid": not t.is_ko(),
			"pos": _units(t.global_position),
			"state": t.state,
			"facing": t.facing,
			"percent": t.percent,
			"attacking": m != null,
			"instance": t.move_instance,
			"airborne": not t.is_grounded(),
		}
	_seen.push_front(snap)
	while _seen.size() > archetype.reaction_frames + 1:
		_seen.pop_back()


## The target as this enemy perceives it (reaction_frames ago).
func _target() -> Dictionary:
	return _seen[mini(archetype.reaction_frames, _seen.size() - 1)]


func _set_mode(m: StringName) -> void:
	mode = m
	_mode_frames = 0


## Hit (not on the shield) or KO'd: drop the token and the plan.
func _reset_after_interrupt() -> void:
	if _has_token or mode == ATTACK or mode == APPROACH:
		_cooldown = maxi(_cooldown, rng.randi_range(archetype.token_cooldown_min, archetype.token_cooldown_max) / 2)
	_drop_token()
	_wants_token = false
	_shield_grab_armed = false
	_follow_up_pending = false
	plan = null
	_nav_active = false
	_set_mode(WAIT)


func _drop_token() -> void:
	if director != null:
		director.release(fighter)
	_has_token = false


func _ask_token() -> bool:
	if director == null:
		_has_token = true
	else:
		_has_token = director.request(fighter, archetype.token_cost)
	return _has_token


## The attack is over: token back, cooldown, wait.
func _finish_attack() -> void:
	_drop_token()
	plan = null
	_throw_slot = &""
	_hold_frames = 0
	_follow_up_pending = false
	_cooldown = rng.randi_range(archetype.token_cooldown_min, archetype.token_cooldown_max)
	_set_mode(WAIT)


# =============================================================================
# Waiting: spacing, taunts, defence, asking for a token
# =============================================================================

func _wait_tick() -> void:
	if _has_token:
		_drop_token()  # waiting never holds a token
	var t := _target()
	if not t.valid:
		if director != null:
			director.cancel(fighter)
		_wants_token = false
		return
	if _react_to_threat(t):
		return
	if _think_left <= 0:
		_rethink(t)
	if _taunt_left > 0:
		_taunt_left -= 1
		_face(_dir_to(t))
		return
	if _navigate(t):
		return
	if _wants_token and _cooldown <= 0 and _can_act_on_ground():
		if _ask_token():
			_wants_token = false
			plan = _pick_move(t)
			if plan == null:
				_finish_attack()
			else:
				_set_mode(APPROACH)
				_approach_tick()
				return
	_space(t)


## New spacing distance, side switch, taunt and aggression rolls.
func _rethink(t: Dictionary) -> void:
	var a := archetype
	_think_left = rng.randi_range(a.think_min, a.think_max)
	_wait_distance = rng.randf_range(a.wait_distance_min, a.wait_distance_max) * _size()
	if rng.randf() < a.side_switch_chance:
		_side = -_current_side(t)
	if rng.randf() < a.taunt_chance:
		_taunt_left = a.taunt_frames
	if not _wants_token and _cooldown <= 0 and rng.randf() < a.aggression:
		_wants_token = true


## A target attack seen within threat_range: shield or spot dodge it (rolled
## once per attack).
func _react_to_threat(t: Dictionary) -> bool:
	if not t.attacking or t.instance == _reacted_instance:
		return false
	if absf(t.pos.x - _pos().x) > archetype.threat_range * _size() or not (fighter.state in GROUND_ACTION_STATES):
		return false
	_reacted_instance = t.instance
	var r := rng.randf()
	if r < archetype.spot_dodge_chance:
		_out_buttons |= Btn.DODGE
		_out_stick = Vector2(0.0, -1.0)
		return true
	if r < archetype.spot_dodge_chance + archetype.shield_chance:
		_shield_left = rng.randi_range(archetype.shield_frames_min, archetype.shield_frames_max)
		_set_mode(SHIELD)
		_out_buttons |= Btn.DODGE
		return true
	return false


## Hold shield; when the time is up let go. After blocking a hit it may
## shield grab (attack while shielding), if a token is free.
func _shield_tick() -> void:
	var f := fighter
	_shield_left -= 1
	if mode == ATTACK:
		_attack_tick()
		return
	if _shield_grab_armed and f.state == &"shield":
		var t := _target()
		var grab := _choice_for(&"grab")
		if t.valid and grab != null and absf(t.pos.x - _pos().x) <= (grab.range_max * _size()) and _ask_token():
			_shield_grab_armed = false
			plan = grab
			_press_now()
			_out_buttons |= Btn.DODGE | Btn.ATTACK
			return
	if mode == SHIELD and (_shield_left > 0 or f.state == &"shield_stun"):
		_out_buttons |= Btn.DODGE
		return
	if director != null:
		director.cancel(f)
	_shield_grab_armed = false
	_set_mode(WAIT)


## Keep _wait_distance from the target on our side (or the side we switch
## to), away from the other waiting enemies' spots, without walking off.
func _space(t: Dictionary) -> void:
	var me := _pos()
	var side := _side if _side != 0 else _current_side(t)
	var want: float = t.pos.x + side * _wait_distance
	want = _avoid_crowd(want, side)
	if not _ground_under(want * Fighter.UNIT):
		_side = -side  # no floor there: try the other side next time
		want = me.x
	var dx := want - me.x
	var to_target := _dir_to(t)
	if absf(dx) <= archetype.spacing_tolerance:
		_side = 0
		_stand_facing(to_target)
		return
	var dir := int(signf(dx))
	if dir != to_target and not archetype.retreats:
		_stand_facing(to_target)  # never turn its back on the target
		return
	# Crossing over the target: hop over instead of walking through.
	if dir == to_target and absf(t.pos.x - me.x) < 12.0 and _side != 0 and fighter.state in GROUND_ACTION_STATES:
		_jump(dir, true)
		return
	_move(dir, absf(dx))


## A spot `want` that isn't within crowd_gap of another waiting enemy's
## position (pushed further out on `side`).
func _avoid_crowd(want: float, side: int) -> float:
	var x := want
	for other in fighter.get_tree().get_nodes_in_group(&"fighters"):
		var o := other as Fighter
		if o == null or o == fighter or not fighter.same_team(o) or o.is_ko():
			continue
		var ox := o.global_position.x / Fighter.UNIT
		if absf(ox - x) < archetype.crowd_gap * _size() and o.fighter_id < fighter.fighter_id:
			x = ox + side * archetype.crowd_gap * _size()
	return x


# =============================================================================
# Attacking
# =============================================================================

## Weighted pick among the moves whose height window fits the target.
func _pick_move(t: Dictionary) -> EnemyMoveChoice:
	var dy: float = t.pos.y - _pos().y
	var fits: Array[EnemyMoveChoice] = []
	var total := 0.0
	for c in archetype.moves:
		if c.weight > 0.0 and dy >= (c.height_min * _size()) and dy <= (c.height_max * _size()) and fighter.moveset.get_move(c.slot) != null:
			fits.append(c)
			total += c.weight
	if fits.is_empty():
		return null
	var r := rng.randf() * total
	for c in fits:
		r -= c.weight
		if r <= 0.0:
			return c
	return fits[-1]


func _choice_for(slot: StringName) -> EnemyMoveChoice:
	for c in archetype.moves:
		if c.slot == slot:
			return c
	if fighter.moveset != null and fighter.moveset.get_move(slot) != null:
		var c := EnemyMoveChoice.new()
		c.slot = slot
		return c
	return null


func _approach_tick() -> void:
	var t := _target()
	if not t.valid or _mode_frames > archetype.approach_timeout:
		_finish_attack()
		return
	var p := plan
	var me := _pos()
	var dist := absf(t.pos.x - me.x)
	var dir := _dir_to(t)
	var dy: float = t.pos.y - me.y
	if dy < (p.height_min * _size()) or dy > (p.height_max * _size()):
		if not _navigate(t):
			_stand_facing(dir)
		return
	if dist < (p.range_min * _size()):
		if archetype.retreats:
			_move(-dir, (p.range_min * _size()) - dist)
		else:
			var closer := _closer_move(dist, dy)
			if closer != null:
				plan = closer
			_stand_facing(dir)
		return
	match p.approach:
		EnemyMoveChoice.Approach.RUN:
			if dist <= (p.range_max * _size()) and fighter.state in [&"dash", &"run"] and fighter.facing == dir \
					and not _recent_flick():
				_out_stick = Vector2(dir, 0.0)
				_press_now()
				_press_slot(p.slot, dir)
			else:
				_run(dir)
		EnemyMoveChoice.Approach.HOP:
			if dist <= (p.range_max * _size()) and fighter.state in GROUND_ACTION_STATES:
				_press_now()
				_hop_dir = dir
				_jump(dir, false)
			else:
				_move(dir, dist - (p.range_max * _size()))
		_:
			if dist > (p.range_max * _size()):
				_move(dir, dist - (p.range_max * _size()))
			elif fighter.state in [&"dash", &"run"]:
				pass  # brake first: attacking from a dash would be a dash attack
			elif fighter.facing != dir:
				_face(dir)
			elif fighter.state in STANDING_STATES and not _recent_flick():
				_press_now()
				_press_slot(p.slot, dir)


## A move that works at distance `dist` without backing off (weighted pick).
func _closer_move(dist: float, dy: float) -> EnemyMoveChoice:
	var fits: Array[EnemyMoveChoice] = []
	var total := 0.0
	for c in archetype.moves:
		if c.weight > 0.0 and (c.range_min * _size()) <= dist and dist <= (c.range_max * _size()) and dy >= (c.height_min * _size()) \
				and dy <= (c.height_max * _size()) and c.approach == EnemyMoveChoice.Approach.GROUND:
			fits.append(c)
			total += c.weight
	var r := rng.randf() * total
	for c in fits:
		r -= c.weight
		if r <= 0.0:
			return c
	return null


## Marks the press: the move should start this tick (or soon, for hops).
func _press_now() -> void:
	_instance_at_press = fighter.move_instance
	_attack_press_tick = tick
	_started = false
	_air_frames = 0
	_set_mode(ATTACK)


## The virtual inputs that start `slot` (see Fighter._attack_slot).
func _press_slot(slot: StringName, dir: int) -> void:
	match slot:
		&"jab_1", &"nair":
			_out_stick = Vector2.ZERO
			_out_buttons |= Btn.ATTACK
		&"ftilt":
			_out_stick = Vector2(dir * TILT, 0.0)
			_out_buttons |= Btn.ATTACK
		&"utilt":
			_out_stick = Vector2(0.0, TILT)
			_out_buttons |= Btn.ATTACK
		&"dtilt":
			_out_stick = Vector2(0.0, -TILT)
			_out_buttons |= Btn.ATTACK
		&"fsmash":
			_out_cstick = Vector2(dir, 0.0)
		&"usmash", &"uair":
			_out_cstick = Vector2(0.0, 1.0)
		&"dsmash", &"dair":
			_out_cstick = Vector2(0.0, -1.0)
		&"fair":
			_out_cstick = Vector2(fighter.facing, 0.0)
		&"bair":
			_out_cstick = Vector2(-fighter.facing, 0.0)
		&"grab", &"dash_grab":
			_out_buttons |= Btn.GRAB
		_:
			_out_buttons |= Btn.ATTACK  # dash_attack and anything else: attack as is


## The pressed move plays out. The token goes back once its last active
## frame is over (the hitbox can't connect any more), whatever it hit.
func _attack_tick() -> void:
	var f := fighter
	if f.is_attacking() and f.move_instance != _instance_at_press:
		_started = true
		if _move_resolved():
			_end_of_attack()
		elif plan != null and plan.approach == EnemyMoveChoice.Approach.HOP:
			_out_stick = Vector2(_hop_dir * TILT, 0.0)  # keep drifting in
		return
	if _started:
		_end_of_attack()
		return
	# Not started yet: a hop waiting for its aerial, or a press not taken.
	if plan != null and plan.approach == EnemyMoveChoice.Approach.HOP:
		_hop_tick()
		return
	if tick - _attack_press_tick > PRESS_TIMEOUT:
		_finish_attack()


func _hop_tick() -> void:
	var f := fighter
	if f.state == &"jumpsquat":
		_out_stick = Vector2(_hop_dir * 0.8, 0.0)  # jump released: short hop
		return
	if f.state == &"airborne":
		_air_frames += 1
		_out_stick = Vector2(_hop_dir * TILT, 0.0)
		if _air_frames >= plan.air_frame:
			_press_slot(plan.slot, _hop_dir)
		return
	if tick - _attack_press_tick > PRESS_TIMEOUT + f.stats.jump_squat or f.state == &"landing":
		_finish_attack()


## True once the current move's last hitbox frame has run (this tick moves
## past it unless frozen in hitlag).
func _move_resolved() -> bool:
	var f := fighter
	var last := 0
	for h in f.current_move.hitboxes:
		last = maxi(last, h.end)
	return f.hitlag_frames == 0 and f.state_frame >= last


func _end_of_attack() -> void:
	if _follow_up_pending and archetype.dthrow_follow_up != &"":
		_follow_up_pending = false
		var c := _choice_for(archetype.dthrow_follow_up)
		if c != null:
			plan = c  # keep the token: the follow-up is part of the same attack
			_set_mode(APPROACH)
			return
	_finish_attack()


## Holding a grabbed target: pummel a few times, then throw.
func _hold_tick() -> void:
	var f := fighter
	if f.state == &"throw" or f.state == &"pummel":
		_hold_frames = 0
		return
	if _hold_frames == 0 and _throw_slot == &"":
		_pummels_left = rng.randi_range(0, archetype.pummels_max) if f.moveset.get_move(&"pummel") != null else 0
		_throw_slot = _pick_throw()
	_hold_frames += 1
	if _hold_frames < 6:
		return  # a beat before each pummel or the throw, so it reads
	if _pummels_left > 0:
		_pummels_left -= 1
		_out_buttons |= Btn.ATTACK
		_hold_frames = 0
		return
	var slot := _throw_slot
	_throw_slot = &""
	_hold_frames = 0
	_follow_up_pending = slot == &"dthrow"
	match slot:
		&"fthrow":
			_out_stick = Vector2(f.facing, 0.0)
		&"bthrow":
			_out_stick = Vector2(-f.facing, 0.0)
		&"uthrow":
			_out_stick = Vector2(0.0, 1.0)
		_:
			_out_stick = Vector2(0.0, -1.0)


func _pick_throw() -> StringName:
	var total := 0.0
	var options: Array[StringName] = []
	for slot in archetype.throw_weights:
		if fighter.moveset.get_move(slot) != null and archetype.throw_weights[slot] > 0.0:
			options.append(slot)
			total += archetype.throw_weights[slot]
	if options.is_empty():
		return &"fthrow"
	var r := rng.randf() * total
	var pick := options[-1]
	for slot in options:
		r -= archetype.throw_weights[slot]
		if r <= 0.0:
			pick = slot
			break
	if archetype.throw_toward_edge and (pick == &"fthrow" or pick == &"bthrow"):
		var edge := _nearer_edge_dir()
		pick = &"fthrow" if edge == fighter.facing else &"bthrow"
	return pick


## -1 or 1: the direction of the nearer end of the floor under us.
func _nearer_edge_dir() -> int:
	var x := fighter.global_position.x
	var left := x
	var right := x
	var step := 0.5
	for i in 80:
		if _ground_under(left - step):
			left -= step
		if _ground_under(right + step):
			right += step
	return -1 if x - left < right - x else 1


# =============================================================================
# Hit, grabbed, knocked down, off-stage
# =============================================================================

## Damage, knockdown, grabbed and ledge states. True if one handled the tick.
func _damaged_state() -> bool:
	var f := fighter
	match f.state:
		&"hitstun", &"hitstun_ground":
			_tech_check()
			return true
		&"tumble":
			_tech_check()
			if f.hitstun_left <= 0 and _offstage():
				_recover()
			return true
		&"knockdown":
			_getup_wait = -1
			return true
		&"lying":
			_getup()
			return true
		&"grabbed":
			if rng.randf() < archetype.mash_chance and not held(Btn.JUMP):
				_out_buttons |= Btn.JUMP
			return true
		&"ledge_hang":
			_ledge_tick()
			return true
		&"ledge_getup", &"ledge_roll", &"getup", &"getup_roll", &"tech_in_place", &"tech_roll", \
				&"grab_release", &"dizzy", &"shield_break", &"wall_tech", &"ceiling_tech", &"wall_splat":
			return true
	_tech_fall_rolled = false
	_ledge_wait = -1
	return false


## Survival DI: on a hit, maybe hold the stick perpendicular to the launch,
## on the side pointing back toward the stage (makes the launch steeper).
func _hold_di() -> void:
	var f := fighter
	if _di_hit != f.hits_taken:
		_di_hit = f.hits_taken
		_di_stick = Vector2.ZERO
		if rng.randf() < archetype.di_chance:
			var a := deg_to_rad(float(f.last_hit.get("launch_angle", 45.0)))
			var launch := Vector2.from_angle(a)
			var perp := Vector2(-launch.y, launch.x)
			# Lean against the horizontal part of the launch (toward the stage).
			if absf(launch.x) > 0.2 and signf(perp.x) == signf(launch.x):
				perp = -perp
			_di_stick = perp
	_out_stick = _di_stick


## Tumbling toward the ground: maybe tech (shield a few frames before landing).
func _tech_check() -> void:
	var f := fighter
	if f.state != &"tumble":
		return
	if not _tech_fall_rolled:
		_tech_fall_rolled = true
		_tech_this_fall = rng.randf() < archetype.tech_chance
	if not _tech_this_fall:
		return
	var fall := -(f.vel.y + f.launch_vel.y) * Fighter.UNIT
	if fall <= 0.0:
		return
	var floor_y := _floor_below()
	if is_nan(floor_y):
		return
	if (f.global_position.y - floor_y) / fall <= 6.0:
		_tech_this_fall = false
		_out_buttons |= Btn.DODGE


func _getup() -> void:
	if _getup_wait < 0:
		_getup_wait = rng.randi_range(archetype.getup_delay_min, archetype.getup_delay_max)
	if fighter.state_frame < _getup_wait:
		return
	_getup_wait = -1
	var r := rng.randf()
	if r < 0.5:
		_out_stick = Vector2(0.0, 1.0)
	else:
		_out_stick = Vector2(-1.0 if r < 0.75 else 1.0, 0.0)


func _ledge_tick() -> void:
	var f := fighter
	if f.ledge == null:
		return
	if _ledge_wait < 0:
		_ledge_wait = rng.randi_range(archetype.getup_delay_min, archetype.getup_delay_max)
	if f.state_frame < maxi(_ledge_wait, f.stats.ledge_catch):
		return
	_out_stick = Vector2(-f.ledge.facing_out, 0.0)  # getup


## Off-stage: drift toward the nearest ledge, double jump when below it,
## then airdodge toward it once close enough. Ledge grabs are automatic.
func _recover() -> void:
	var f := fighter
	var l := _nearest_ledge()
	if l == null:
		return
	var lp := l.global_position
	var pos := f.global_position
	var inward := -l.facing_out
	var dx := lp.x - pos.x
	var dir := int(signf(dx)) if absf(dx) > 0.2 else inward
	_out_stick = Vector2(dir, 0.0)
	if not (f.state == &"airborne" or (f.state == &"tumble" and f.hitstun_left <= 0)):
		return
	var below := pos.y < lp.y - 0.3
	if f.jumps_left > 0 and f.vel.y <= 0.0 and (below or absf(dx) > 4.0) and not held(Btn.JUMP):
		_out_buttons |= Btn.JUMP
		return
	var to_ledge := Vector2(lp.x - pos.x, lp.y - pos.y)
	if f.jumps_left == 0 and f.airdodge_available and f.vel.y < 0.0 and below \
			and to_ledge.length() <= AIRDODGE_REACH:
		_out_stick = to_ledge.normalized()
		_out_buttons |= Btn.DODGE


# =============================================================================
# Navigation: platforms above, drops below, gaps
# =============================================================================

## Gets to the target's level when it stands above or below us (archetype
## nav_height): jump onto a surface toward it, drop through a platform, or
## walk toward it (edges are jumped by _move). True if it drove the stick.
func _navigate(t: Dictionary) -> bool:
	var f := fighter
	if not _can_act_on_ground() or t.airborne:
		return false
	var me := _pos()
	var dy: float = t.pos.y - me.y
	var h := archetype.nav_height * _size()
	if absf(dy) <= h:
		return false
	var dir := _dir_to(t)
	if dy > 0.0:
		var land := _find_landing(dir, t.pos)
		if land.is_empty() and absf(t.pos.x - me.x) < archetype.nav_reach:
			land = _find_landing(-dir, t.pos)
		if not land.is_empty():
			_nav_start(land.at)
			return true
		_move(dir, absf(t.pos.x - me.x))
		return true
	# Below us: drop through the platform if there's floor under it, else head
	# toward the target (the edge is jumped or walked off by _move).
	if f.on_platform != null and absf(t.pos.x - me.x) < archetype.nav_reach and _floor_under_platform():
		if stick(0).y > -SMASH_START_MAX and stick(1).y > -SMASH_START_MAX:
			_out_stick = Vector2(0.0, -1.0)  # a flick down drops through
		return true
	_move(dir, absf(t.pos.x - me.x))
	return true


## At an edge going `dir`: jump to the first floor in reach beyond the gap.
func _cross_gap(dir: int) -> void:
	if not _can_act_on_ground():
		return
	var land := _find_landing(dir, Vector2.INF)
	if not land.is_empty():
		_nav_start(land.at)


func _nav_start(goal: Vector2) -> void:
	_nav_active = true
	_nav_goal = goal
	var dx := goal.x - _pos().x
	_jump(int(signf(dx)) if absf(dx) > 2.0 else 0, true)


## In the air on a navigation jump: drift to the goal, double jump when
## falling short of it; give it up to recovery if it's out of reach.
func _nav_air() -> void:
	var f := fighter
	var me := _pos()
	var dx := _nav_goal.x - me.x
	var dir := int(signf(dx))
	_out_stick = Vector2(clampf(dx / 6.0, -1.0, 1.0), 0.0)
	var short := me.y < _nav_goal.y + 4.0 and (absf(dx) > 4.0 or me.y < _nav_goal.y)
	if f.jumps_left > 0 and f.vel.y <= 0.0 and short and not held(Btn.JUMP):
		_out_buttons |= Btn.JUMP
		_out_stick = Vector2(dir, 0.0)
	elif f.jumps_left == 0 and f.vel.y < 0.0 and me.y < _nav_goal.y - 4.0:
		_nav_active = false  # fell short: recovery takes over


## The landing for a jump toward `dir`: scans ahead up to nav_reach for a floor
## top (platform or solid) between nav_drop below and nav_rise above our feet,
## skipping the floor we stand on. With a target (`toward` not INF), it picks
## the landing nearest the target's height that is above us; otherwise the
## first floor past the gap. Returns {at: Vector2 units} or {}.
func _find_landing(dir: int, toward: Vector2) -> Dictionary:
	var me := _pos()
	var up := toward != Vector2.INF
	var best := {}
	var best_score := INF
	var step := 3.0
	var gap_seen := false
	var k := 0
	while k * step <= archetype.nav_reach:
		var x := me.x + dir * k * step
		k += 1
		var tops := _floor_tops(x, me.y + archetype.nav_rise, me.y - archetype.nav_drop)
		if up:
			for top in tops:
				if top <= me.y + 2.0 or top > toward.y + 2.0:
					continue
				var score: float = absf(toward.y - top) + absf(toward.x - x) * 0.2
				if score < best_score:
					best_score = score
					best = {"at": Vector2(x + dir * 4.0, top)}
			continue
		# Across a gap: past the end of the floor we stand on, the first floor.
		var on_ours := false
		for top in tops:
			if absf(top - me.y) < 3.0:
				on_ours = true
		if not gap_seen:
			gap_seen = not on_ours
			continue
		if not tops.is_empty():
			return {"at": Vector2(x + dir * 6.0, tops.max())}
	return best


## Floor tops (units) at x between y_hi and y_lo (units): platforms covering x
## and the top of solid ground found by a ray down.
func _floor_tops(x: float, y_hi: float, y_lo: float) -> Array[float]:
	var out: Array[float] = []
	var xm := x * Fighter.UNIT
	for p: Platform in fighter.get_tree().get_nodes_in_group(&"platforms"):
		var top := p.top() / Fighter.UNIT
		if xm >= p.left() and xm <= p.right() and top <= y_hi and top >= y_lo:
			out.append(top)
	var from := Vector3(xm, y_hi * Fighter.UNIT, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, Vector3(xm, y_lo * Fighter.UNIT, 0.0),
			fighter.collision_mask, [fighter.get_rid()])
	var hit := fighter.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		out.append((hit.position as Vector3).y / Fighter.UNIT)
	return out


## True if solid ground or another platform lies under our platform.
func _floor_under_platform() -> bool:
	var me := _pos()
	for top in _floor_tops(me.x, me.y - 2.0, me.y - archetype.nav_drop * 2.0):
		return true
	return false


# =============================================================================
# Movement through the virtual stick
# =============================================================================

## Walk or run `dir` (toward a spot `dist` units away), never off an edge:
## at an edge it jumps the gap if a landing is in reach.
func _move(dir: int, dist: float) -> void:
	if not _ground_under(fighter.global_position.x + dir * EDGE_LOOK):
		_cross_gap(dir)
		return
	if dist > archetype.run_distance:
		_run(dir)
	else:
		_walk(dir)


func _walk(dir: int) -> void:
	if fighter.state in [&"dash", &"run"] and fighter.facing == dir:
		_out_stick = Vector2(dir, 0.0)  # already running that way: keep going
		return
	_out_stick = Vector2(dir * archetype.walk_stick, 0.0)


## Dash and run: a flick (from near neutral) starts the dash, then hold.
func _run(dir: int) -> void:
	if not _ground_under(fighter.global_position.x + dir * EDGE_LOOK):
		_cross_gap(dir)
		return
	var f := fighter
	if (f.state == &"dash" or f.state == &"run") and f.facing == dir:
		_out_stick = Vector2(dir, 0.0)
	elif _can_flick(dir):
		_out_stick = Vector2(dir, 0.0)
	# else: neutral for a frame so the next push is a flick


## True if pushing the stick fully `dir` now counts as a flick (it was near
## neutral or the other way within the last SMASH_WINDOW frames).
func _can_flick(dir: int) -> bool:
	for i in SMASH_WINDOW:
		var x := stick(i).x
		if absf(x) <= SMASH_START_MAX or signf(x) != dir:
			return true
	return false


## True if the stick was flicked recently enough that an attack pressed now
## would read as a smash input (Fighter._attack_slot).
func _recent_flick() -> bool:
	var w := fighter.rules.smash_input_window if fighter.rules != null else 3
	return flicked_within(0, w) != 0 or flicked_within(1, w) != 0


## Stand still facing `dir` (one frame of walk turns around).
func _stand_facing(dir: int) -> void:
	if fighter.state in [&"dash", &"run"]:
		return  # let go: brake
	_face(dir)


func _face(dir: int) -> void:
	if fighter.facing != dir and fighter.state in STANDING_STATES:
		_out_stick = Vector2(dir * TURN, 0.0)


## Jump toward `dir`. `full` holds the button through jumpsquat (full hop).
func _jump(dir: int, full: bool) -> void:
	_out_stick = Vector2(dir * 0.8, 0.0)
	if not held(Btn.JUMP):
		_out_buttons |= Btn.JUMP
	_jump_hold = fighter.stats.jump_squat if full else 0


func _can_act_on_ground() -> bool:
	return fighter.state in GROUND_ACTION_STATES and fighter.is_grounded()


# =============================================================================
# World queries (read-only)
# =============================================================================

func _pos() -> Vector2:
	return _units(fighter.global_position)


static func _units(p: Vector3) -> Vector2:
	return Vector2(p.x, p.y) / Fighter.UNIT


func _dir_to(t: Dictionary) -> int:
	var dx: float = t.pos.x - _pos().x
	if absf(dx) < 0.5:
		return fighter.facing
	return int(signf(dx))


## Which side of the target we're on now.
func _current_side(t: Dictionary) -> int:
	return 1 if _pos().x >= t.pos.x else -1


## True if there is floor (solid ground or a platform) under world x within
## a step of our feet.
func _ground_under(x: float) -> bool:
	var y := fighter.global_position.y
	for p: Platform in fighter.get_tree().get_nodes_in_group(&"platforms"):
		if x >= p.left() and x <= p.right() and absf(p.top() - y) < 0.3:
			return true
	return _ray_down(Vector3(x, y + 0.3, 0.0), 1.5)


## True if nothing (no solid ground or platform) is below us: off-stage.
func _offstage() -> bool:
	return is_nan(_floor_below())


## Height (meters) of the first floor below the feet, or NAN.
func _floor_below() -> float:
	var pos := fighter.global_position
	var best := NAN
	for p: Platform in fighter.get_tree().get_nodes_in_group(&"platforms"):
		if pos.x >= p.left() and pos.x <= p.right() and p.top() <= pos.y + 0.05:
			best = p.top() if is_nan(best) else maxf(best, p.top())
	var from := pos + Vector3(0.0, 0.3, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -STAGE_PROBE, 0.0),
			fighter.collision_mask, [fighter.get_rid()])
	var hit := fighter.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var y: float = (hit.position as Vector3).y
		best = y if is_nan(best) else maxf(best, y)
	return best


func _ray_down(from: Vector3, depth: float) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -depth, 0.0),
			fighter.collision_mask, [fighter.get_rid()])
	return not fighter.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _nearest_ledge() -> Ledge:
	var best: Ledge = null
	var best_d := INF
	for l: Ledge in fighter.get_tree().get_nodes_in_group(&"ledges"):
		var d := l.global_position.distance_to(fighter.global_position)
		if d < best_d:
			best_d = d
			best = l
	return best


## The fighter's body_scale. Archetype distances (move ranges, spacing, crowd
## gap, threat range) are authored for scale 1 and grow with the body, since
## its hitboxes and hurtboxes do.
func _size() -> float:
	return fighter.body_scale() if fighter != null else 1.0
