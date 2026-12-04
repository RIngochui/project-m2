class_name FighterAnimMap
extends RefCounted
## Which animation plays for which fighter state, as data, plus the fallbacks.
## Action names are exactly the ones in `docs/ANIMATIONS.md` (the Blender
## action names). Visual only: nothing in here changes gameplay.
##
## Most states map one to one (STATE_ACTIONS). The split ones are decided in
## `resolve()`:
##   airborne      -> jump / double_jump / ledge_jump (rising), fall, fastfall
##   landing       -> landing, or landing_heavy when the lag is longer than a plain landing
##   roll          -> roll_forward / roll_back (relative to facing)
##   hitstun       -> hurt_light
##   tumble        -> hurt_heavy for its first HURT_HEAVY_FRAMES, then tumble
##   ledge_hang    -> ledge_catch for LEDGE_CATCH_FRAMES, then ledge_hang
##   attack, air_attack, pummel, throw -> the current move's id (jab_1, fair, ...)
##
## Frames are 1-based: state_frame 1 = animation frame 1 = the first game frame
## of the state, as in `docs/ANIMATIONS.md`.

## Actions that repeat. Everything else plays once and holds its last pose.
## The map decides this, not the glTF import settings.
const LOOPS: Array[StringName] = [
	&"idle", &"walk", &"run", &"fall", &"fastfall", &"helpless", &"shield", &"dizzy",
	&"tumble", &"lying", &"grabbed", &"grab_hold", &"ledge_hang", &"jab_rapid",
]

## State -> action when it is a plain one-to-one mapping.
const STATE_ACTIONS := {
	&"idle": &"idle",
	&"walk": &"walk",
	&"dash": &"dash",
	&"run": &"run",
	&"run_brake": &"run_brake",
	&"run_turn": &"run_turn",
	&"jumpsquat": &"jumpsquat",
	&"airdodge": &"airdodge",
	&"helpless": &"helpless",
	&"shield": &"shield",
	&"shield_release": &"shield_release",
	&"shield_stun": &"shield_stun",
	&"shield_break": &"shield_break",
	&"dizzy": &"dizzy",
	&"spot_dodge": &"spot_dodge",
	&"hitstun": &"hurt_light",
	&"hitstun_ground": &"hitstun_ground",
	&"knockdown": &"knockdown",
	&"lying": &"lying",
	&"getup": &"getup",
	&"getup_roll": &"getup_roll",
	&"tech_in_place": &"tech_in_place",
	&"tech_roll": &"tech_roll",
	&"wall_tech": &"wall_tech",
	&"ceiling_tech": &"ceiling_tech",
	&"wall_splat": &"wall_splat",
	&"grabbed": &"grabbed",
	&"grab_hold": &"grab_hold",
	&"grab_release": &"grab_release",
	&"ledge_getup": &"ledge_getup",
	&"ledge_roll": &"ledge_roll",
}

## States that play whatever move the fighter is running (Fighter.current_move.id).
const MOVE_STATES: Array[StringName] = [&"attack", &"air_attack", &"pummel", &"throw"]

## If an action is missing from the model, try these in order, ending at idle.
## Any action not listed here (every attack, for example) goes straight to idle.
const FALLBACKS := {
	&"jump": &"fall",
	&"double_jump": &"jump",
	&"ledge_jump": &"jump",
	&"fastfall": &"fall",
	&"landing_heavy": &"landing",
	&"dash": &"run",
	&"run_brake": &"run",
	&"run_turn": &"run",
	&"helpless": &"fall",
	&"airdodge": &"fall",
	&"shield_release": &"shield",
	&"shield_stun": &"shield",
	&"shield_break": &"hurt_heavy",
	&"roll_back": &"roll_forward",
	&"getup_roll": &"roll_forward",
	&"tech_roll": &"roll_forward",
	&"tech_in_place": &"getup",
	&"wall_tech": &"tech_in_place",
	&"ceiling_tech": &"tech_in_place",
	&"hurt_heavy": &"hurt_light",
	&"tumble": &"hurt_heavy",
	&"wall_splat": &"hurt_heavy",
	&"hitstun_ground": &"hurt_light",
	&"thrown": &"hurt_heavy",
	&"grabbed": &"hurt_light",
	&"grab_release": &"knockdown",
	&"lying": &"knockdown",
	&"ledge_catch": &"ledge_hang",
	&"ledge_getup": &"getup",
	&"ledge_roll": &"roll_forward",
	&"ftilt_up": &"ftilt",
	&"ftilt_down": &"ftilt",
	&"fsmash_up": &"fsmash",
	&"fsmash_down": &"fsmash",
	&"special_neutral_air": &"special_neutral",
	&"special_side_air": &"special_side",
	&"special_side_hit_air": &"special_side_hit",
	&"special_down_air": &"special_down",
	&"special_down_land": &"special_down",
	&"dash_grab": &"grab",
}

## The action every chain ends at.
const DEFAULT_ACTION := &"idle"
## Frames of hurt_heavy before a tumble settles into the tumble loop.
const HURT_HEAVY_FRAMES := 10
## Length of double_jump, the frames it plays before holding its last pose.
const JUMP_FRAMES := 20
## Frames of ledge_catch before ledge_hang loops.
const LEDGE_CATCH_FRAMES := 7


## Which action and animation frame to show for the fighter right now.
## `has` is a Callable(StringName) -> bool saying whether the model has that
## animation. `extra` carries visual-side tracking the fighter doesn't store:
## `double_jump_frame` (int, 0 = no double jump playing).
## Returns {action, frame, wanted}: `wanted` is the action the state asked for,
## `action` is what will play after fallbacks (the same if the model has it).
static func resolve(f: Fighter, has: Callable, extra := {}) -> Dictionary:
	var want := _wanted(f, has, extra)
	var action := pick(want.action, has)
	return {"action": action, "frame": maxi(want.frame, 1), "wanted": want.action}


## Follows the fallback chain until `has` says yes. Returns &"" if nothing
## (not even idle) exists.
static func pick(action: StringName, has: Callable) -> StringName:
	var a := action
	for i in 8:
		if has.call(a):
			return a
		if a == DEFAULT_ACTION:
			return &""
		a = FALLBACKS.get(a, DEFAULT_ACTION)
	return &""


static func is_loop(action: StringName) -> bool:
	return action in LOOPS


## Animation time in seconds for a 1-based frame. One-shots hold their last
## pose; loops wrap. `length` is the Animation length. A loop's last frame is a
## copy of its first (Blender loops start and end on the same pose), so its
## period is length * 60 frames.
static func time_for(length: float, frame: int, looping: bool) -> float:
	var t := float(maxi(frame, 1) - 1) / 60.0
	if looping:
		var period := roundi(length * 60.0)
		if period <= 0:
			return 0.0
		return float((maxi(frame, 1) - 1) % period) / 60.0
	return minf(t, length)


static func _wanted(f: Fighter, has: Callable, extra: Dictionary) -> Dictionary:
	var s := f.state
	var frame := f.state_frame
	if s in MOVE_STATES:
		return _move_action(f, s, frame)
	if STATE_ACTIONS.has(s):
		return {"action": STATE_ACTIONS[s], "frame": frame}
	match s:
		&"airborne":
			return _airborne_action(f, frame, extra)
		&"landing":
			var heavy: bool = f.stats != null and int(f.get(&"_landing_lag")) > f.stats.landing_lag
			return {"action": &"landing_heavy" if heavy else &"landing", "frame": frame}
		&"roll":
			var forward: bool = int(f.get(&"_roll_dir")) == f.facing
			return {"action": &"roll_forward" if forward else &"roll_back", "frame": frame}
		&"tumble":
			if frame <= HURT_HEAVY_FRAMES and has.call(&"hurt_heavy"):
				return {"action": &"hurt_heavy", "frame": frame}
			var intro := HURT_HEAVY_FRAMES if has.call(&"hurt_heavy") else 0
			return {"action": &"tumble", "frame": frame - intro}
		&"ledge_hang":
			if frame <= LEDGE_CATCH_FRAMES and has.call(&"ledge_catch"):
				return {"action": &"ledge_catch", "frame": frame}
			var held := LEDGE_CATCH_FRAMES if has.call(&"ledge_catch") else 0
			return {"action": &"ledge_hang", "frame": frame - held}
	return {"action": DEFAULT_ACTION, "frame": frame}


## The move's id is the action name. Throws on heavy victims are slowed by the
## fighter (the move plays over more game frames), so squeeze them back into
## the animation's length.
static func _move_action(f: Fighter, s: StringName, frame: int) -> Dictionary:
	if f.current_move == null:
		return {"action": DEFAULT_ACTION, "frame": frame}
	if s == &"throw":
		var scale := float(f.get(&"_throw_scale"))
		if scale > 0.0 and not is_equal_approx(scale, 1.0):
			frame = maxi(roundi(frame / scale), 1)
	return {"action": f.current_move.id, "frame": frame}


static func _airborne_action(f: Fighter, frame: int, extra: Dictionary) -> Dictionary:
	if f.fastfalling:
		return {"action": &"fastfall", "frame": frame}
	if f.vel.y > 0.0:
		var dj := int(extra.get("double_jump_frame", 0))
		if dj > 0:
			return {"action": &"double_jump", "frame": dj}
		if not f.history.is_empty() and f.history[0][0] in [&"ledge_hang", &"ledge_roll"]:
			return {"action": &"ledge_jump", "frame": frame}
		return {"action": &"jump", "frame": frame}
	return {"action": &"fall", "frame": frame}
