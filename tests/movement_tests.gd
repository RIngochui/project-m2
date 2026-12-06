extends SceneTree
## Automated movement tests. Each case puts the fighter somewhere in the test
## room, feeds it a fixed input script, and checks what happened frame by frame.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/movement_tests.gd
## Exit code is the number of failed cases.

var room: Node3D
var fighter: Fighter
var input: ScriptedInput
var samples: Array = []
var transitions: Array = []
var failures := 0
var results: Array[String] = []


func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/test_room.tscn")
	room = scene.instantiate()
	fighter = room.get_node("Fighter")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	fighter.state_changed.connect(func(from, to): transitions.append([from, to, fighter.history[0][1]]))
	root.add_child(room)
	_run_all.call_deferred()


func _run_all() -> void:
	await _case_short_vs_full_hop()
	await _case_double_jump()
	await _case_run()
	await _case_dash_dance()
	await _case_wavedash()
	await _case_fast_fall()
	await _case_platform_land_and_drop()
	await _case_ledge_grab_and_getup()
	await _case_ledge_roll()
	await _case_ledge_dash()
	await _case_ledge_cancel()
	await _case_run_off_no_grab()
	await _case_shield_hold_and_release()
	await _case_shield_break()
	await _case_damage_shield()
	await _case_no_air_shield()
	await _case_shield_after_landing_lag()
	await _case_spot_dodge()
	await _case_spot_dodge_hold_down()
	await _case_forward_roll()
	await _case_back_roll()
	await _case_roll_stops_at_edge()
	await _case_edge_press_not_lost()
	await _case_jump_out_of_shield()
	await _case_wavedash_out_of_shield()
	await _case_wavedash_oos_second_trigger()
	await _case_tap_jump_hops()
	await _case_tap_jump_slow_tilt()
	await _case_tap_jump_off()
	await _case_tap_jump_double_jump()
	await _case_tap_jump_roll_from_run()
	await _case_second_jump_button()
	await _case_record_and_replay()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

func _start_grounded(x: float, facing := 1) -> void:
	input.load_steps([])
	fighter.respawn(Vector3(x, 0.05, 0))
	fighter.facing = facing
	await _frames(12)


func _start_at(pos: Vector3, facing := 1) -> void:
	input.load_steps([])
	fighter.respawn(pos)
	fighter.facing = facing


func _play(steps: Array, frames: int) -> void:
	samples.clear()
	transitions.clear()
	input.load_steps(steps)
	for i in frames:
		await physics_frame
		await process_frame
		samples.append({
			"state": fighter.state,
			"frame": fighter.state_frame,
			"pos": fighter.global_position,
			"vel": fighter.vel,
			"grounded": fighter.is_grounded(),
			"platform": fighter.on_platform != null,
			"fastfall": fighter.fastfalling,
			"intangible": fighter.is_intangible(),
			"facing": fighter.facing,
			"health": fighter.shield_health,
			"bubble": _bubble_scale(),
		})


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


func _max_y() -> float:
	var m := -INF
	for s in samples:
		m = maxf(m, s.pos.y)
	return m


func _visited(state: StringName) -> int:
	for i in samples.size():
		if samples[i].state == state:
			return i
	return -1


## Shield bubble scale if it's showing, else 0.
func _bubble_scale() -> float:
	var b := fighter.get_node_or_null("Shield") as Node3D
	return b.scale.x if b != null and b.visible else 0.0


func _samples_in(state: StringName) -> Array:
	return samples.filter(func(s): return s.state == state)


## Frames the fighter spent in `from` before switching to `to`, or -1.
func _duration(from: StringName, to: StringName) -> int:
	for t in transitions:
		if t[0] == from and t[1] == to:
			return t[2]
	return -1


## True if, for every sample in `state`, intangibility matches the start..end frame window.
func _intangible_window_ok(state: StringName, start: int, end: int) -> bool:
	var ss := _samples_in(state)
	if ss.is_empty():
		return false
	for s in ss:
		if s.intangible != (s.frame >= start and s.frame <= end):
			return false
	return true


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


# --- Cases ----------------------------------------------------------------------

func _case_short_vs_full_hop() -> void:
	await _start_grounded(0)
	await _play([[1, {"jump": true}]], 70)
	var short_h := _max_y()
	await _start_grounded(0)
	await _play([[12, {"jump": true}]], 70)
	var full_h := _max_y()
	_check("Short hop vs full hop", short_h > 0.5 and full_h > short_h * 1.5,
		"short %.2f m, full %.2f m" % [short_h, full_h])


func _case_double_jump() -> void:
	await _start_grounded(0)
	await _play([[12, {"jump": true}], [16, {}], [1, {"jump": true}]], 90)
	var h := _max_y()
	_check("Double jump goes higher than full hop", h > 4.0, "peak %.2f m" % h)


func _case_run() -> void:
	await _start_grounded(-6)
	await _play([[40, {"x": 1.0}]], 40)
	var last: Dictionary = samples[-1]
	_check("Hold forward: dash into run", last.state == &"run" and last.vel.x > fighter.stats.run_max * 0.95,
		"state %s, speed %.2f" % [last.state, last.vel.x])


func _case_dash_dance() -> void:
	await _start_grounded(0)
	var steps := []
	for i in 4:
		steps.append([6, {"x": 1.0}])
		steps.append([6, {"x": -1.0}])
	await _play(steps, 48)
	var dashes := 0
	var ran := false
	for t in transitions:
		if t[1] == &"dash":
			dashes += 1
		if t[1] == &"run":
			ran = true
	var drift: float = absf(samples[-1].pos.x)
	_check("Dash dance turns instantly", dashes >= 8 and not ran and drift < 1.5,
		"%d dashes, never ran: %s, drift %.2f m" % [dashes, not ran, drift])


func _case_wavedash() -> void:
	await _start_grounded(-4)
	await _play([[1, {"jump": true}], [2, {}], [1, {"x": 1.0, "y": -0.3, "dodge": true}], [3, {"x": 1.0, "y": -0.3}], [40, {}]], 47)
	var land_i := _visited(&"landing")
	var dist: float = samples[-1].pos.x - (-4.0)
	var peak := _max_y()
	_check("Wavedash slides along the ground", land_i >= 0 and land_i < 10 and dist > 1.5 and peak < 0.3,
		"landed frame %d, slide %.2f m, peak height %.2f m" % [land_i, dist, peak])


func _case_fast_fall() -> void:
	await _start_grounded(0)
	await _play([[12, {"jump": true}], [24, {}], [3, {"y": -1.0}], [3, {}]], 42)
	var ff := false
	var speed := 0.0
	for s in samples:
		if s.fastfall:
			ff = true
			speed = -s.vel.y
	_check("Flick down after the peak fast falls", ff and is_equal_approx(speed, fighter.stats.fast_fall),
		"fast falling %s at %.2f units/frame" % [ff, speed])


func _case_platform_land_and_drop() -> void:
	await _start_grounded(-3.8)
	await _play([[12, {"jump": true}], [70, {}]], 82)
	var on_plat: bool = samples[-1].platform
	var y_on: float = samples[-1].pos.y
	await _play([[2, {}], [1, {"y": -1.0}], [60, {}]], 63)
	var y_after: float = samples[-1].pos.y
	_check("Land on a platform, flick down to drop", on_plat and absf(y_on - 2.7) < 0.05 and absf(y_after) < 0.05,
		"on platform %s at y %.2f, after drop y %.2f" % [on_plat, y_on, y_after])


func _case_ledge_grab_and_getup() -> void:
	await _start_at(Vector3(8.5, -0.9, 0), -1)
	await _play([[20, {}]], 20)
	var grabbed := _visited(&"ledge_hang") >= 0
	await _play([[40, {"x": -1.0}]], 50)
	var last: Dictionary = samples[-1]
	_check("Grab ledge, get up onto stage", grabbed and last.grounded and last.pos.x < 8.0,
		"grabbed %s, ended %s at x %.2f" % [grabbed, last.state, last.pos.x])


func _case_ledge_roll() -> void:
	await _start_at(Vector3(8.5, -0.9, 0), -1)
	await _play([[12, {}], [1, {"dodge": true}], [50, {}]], 63)
	var last: Dictionary = samples[-1]
	_check("Ledge roll lands further in", last.grounded and last.pos.x < 6.5,
		"ended %s at x %.2f" % [last.state, last.pos.x])


func _case_ledge_dash() -> void:
	await _start_at(Vector3(8.5, -0.9, 0), -1)
	# hang, drop, double jump, airdodge toward the stage
	await _play([[10, {}], [1, {"x": 1.0}], [2, {}], [1, {"jump": true}], [9, {}],
		[1, {"x": -1.0, "y": -0.25, "dodge": true}], [40, {}]], 64)
	var waveland := false
	for t in transitions:
		if t[0] == &"airdodge" and t[1] == &"landing":
			waveland = true
	var last: Dictionary = samples[-1]
	_check("Ledge dash: drop, jump, airdodge onto stage", waveland and last.pos.x < 7.0 and last.grounded,
		"wavelanded %s, ended x %.2f" % [waveland, last.pos.x])


func _case_ledge_cancel() -> void:
	await _start_grounded(7.2)
	await _play([[1, {"jump": true}], [2, {}], [1, {"x": 1.0, "y": -0.3, "dodge": true}], [3, {"x": 1.0, "y": -0.3}], [12, {}]], 19)
	var cancelled := false
	var lag_frames := -1
	for t in transitions:
		if t[0] == &"landing" and t[1] == &"airborne":
			cancelled = true
			lag_frames = t[2]
	_check("Wavedash off the edge cancels landing lag", cancelled and lag_frames < fighter.stats.wavedash_lag,
		"left the stage on landing-lag frame %d of %d" % [lag_frames, fighter.stats.wavedash_lag])


func _case_run_off_no_grab() -> void:
	await _start_grounded(5.0)
	await _play([[50, {"x": 1.0}]], 50)
	_check("Running off forward doesn't snap to the ledge", _visited(&"ledge_hang") == -1 and samples[-1].pos.x > 8.5,
		"ended %s at x %.2f" % [samples[-1].state, samples[-1].pos.x])


# --- Shield, spot dodge, roll, out of shield ----------------------------------------

func _case_shield_hold_and_release() -> void:
	var st := fighter.stats
	await _start_grounded(0)
	await _play([[30, {"dodge": true}], [40, {}]], 70)
	var held: Dictionary = samples[29]
	# Frame 0 raises the shield; frames 1..29 drain.
	var expected := st.shield_max - 29 * st.shield_drain
	_check("Hold dodge to shield, health drains",
		samples[0].state == &"shield" and held.state == &"shield" and absf(held.health - expected) <= st.shield_drain + 0.001,
		"frame-0 state %s, health %.2f after 30 frames (expected %.2f)" % [samples[0].state, held.health, expected])
	var lag := _duration(&"shield_release", &"idle")
	var regen: float = samples[-1].health - samples[-2].health
	_check("Release shield: lag, then health regenerates",
		lag == st.shield_release_frames and absf(regen - st.shield_regen) < 0.0001,
		"release lag %d (want %d), regen %.3f/frame" % [lag, st.shield_release_frames, regen])
	# The bubble is also drawn at body_scale.
	var want_scale := maxf(st.shield_min_scale, held.health / st.shield_max) * st.body_scale
	_check("Shield bubble shows while held and shrinks with health",
		absf(held.bubble - want_scale) < 0.001 and held.bubble < st.body_scale and samples[-1].bubble == 0.0,
		"held scale %.3f (want %.3f), after release %.3f" % [held.bubble, want_scale, samples[-1].bubble])


func _case_shield_break() -> void:
	var st := fighter.stats
	await _start_grounded(0)
	# Melee break (Phase 2): pop up, land, dizzy for (400 - percent) + 90 frames
	# (490 at 0%), then shield health resets. Longer run than the old fixed stun.
	await _play([[300, {"dodge": true}], [600, {}]], 900)
	var break_at := _duration(&"shield", &"shield_break")
	var stun := _duration(&"dizzy", &"idle")
	var want_stun := Knockback.shield_break_stun(fighter.rules, 0.0)
	var health_after := -1.0
	for i in range(1, samples.size()):
		if samples[i - 1].state == &"dizzy" and samples[i].state != &"dizzy":
			health_after = samples[i].health
			break
	var expected_break := st.shield_max / st.shield_drain
	var popped := _max_y() > 0.5
	_check("Shield breaks at 0, pops up, stuns, resets health",
		break_at >= 0 and absf(break_at - expected_break) <= 2.0 and popped and stun == want_stun
			and absf(health_after - st.shield_break_reset) < 0.01,
		"broke after %d frames (expected ~%.0f), popped %.2f m, dizzy %d (want %d), health after %.2f (want %.1f)"
			% [break_at, expected_break, _max_y(), stun, want_stun, health_after, st.shield_break_reset])


func _case_damage_shield() -> void:
	var st := fighter.stats
	await _start_grounded(0)
	await _play([[5, {"dodge": true}]], 5)
	var before := fighter.shield_health
	fighter.damage_shield(10.0)
	var dropped := absf(fighter.shield_health - (before - 10.0)) < 0.001
	fighter.damage_shield(st.shield_max)
	await _play([[5, {"dodge": true}]], 5)
	_check("damage_shield() lowers health and can break the shield",
		dropped and samples[0].state == &"shield_break",
		"dropped by 10: %s, state after a big hit %s" % [dropped, samples[0].state])


func _case_no_air_shield() -> void:
	await _start_grounded(0)
	await _play([[12, {"jump": true}], [6, {}], [20, {"dodge": true}]], 38)
	_check("Dodge in the air airdodges, never shields",
		_visited(&"airdodge") >= 0 and _visited(&"shield") == -1,
		"airdodge at %d, shield at %d" % [_visited(&"airdodge"), _visited(&"shield")])


func _case_shield_after_landing_lag() -> void:
	var st := fighter.stats
	await _start_grounded(-4)
	await _play([[1, {"jump": true}], [2, {}], [1, {"x": 1.0, "y": -0.3, "dodge": true}],
		[3, {"x": 1.0, "y": -0.3, "dodge": true}], [20, {"dodge": true}]], 27)
	var lag := _duration(&"landing", &"idle")
	var up := _duration(&"idle", &"shield")
	_check("Shield held through a wavedash comes up on the first free frame",
		lag == st.wavedash_lag and up == 0,
		"landing lag %d (want %d), shield after %d idle frames" % [lag, st.wavedash_lag, up])


func _case_spot_dodge() -> void:
	var st := fighter.stats
	await _start_grounded(0)
	await _play([[5, {"dodge": true}], [1, {"dodge": true, "y": -1.0}], [40, {}]], 46)
	var ss := _samples_in(&"spot_dodge")
	var x_min := INF
	var x_max := -INF
	for s in samples:
		x_min = minf(x_min, s.pos.x)
		x_max = maxf(x_max, s.pos.x)
	_check("Shield + down: spot dodge in place",
		_duration(&"shield", &"spot_dodge") >= 0 and ss.size() == st.spot_dodge_frames and x_max - x_min < 0.05,
		"%d frames (want %d), x range %.3f m" % [ss.size(), st.spot_dodge_frames, x_max - x_min])
	_check("Spot dodge intangible on its frame window",
		_intangible_window_ok(&"spot_dodge", st.spot_dodge_intangible_start, st.spot_dodge_intangible_end),
		"window %d-%d" % [st.spot_dodge_intangible_start, st.spot_dodge_intangible_end])


func _case_spot_dodge_hold_down() -> void:
	await _start_grounded(0)
	await _play([[4, {"y": -1.0}], [1, {"y": -1.0, "dodge": true}], [35, {}]], 40)
	_check("Holding down and pressing shield spot dodges", _visited(&"spot_dodge") >= 0,
		"spot dodge at sample %d" % _visited(&"spot_dodge"))


func _roll_case(name: String, start_facing: int, flick: float) -> void:
	var st := fighter.stats
	await _start_grounded(0, start_facing)
	await _play([[5, {"dodge": true}], [1, {"dodge": true, "x": flick}], [45, {}]], 51)
	var rs := _samples_in(&"roll")
	var dist: float = samples[-1].pos.x - samples[0].pos.x
	var want := flick * st.roll_distance * Fighter.UNIT
	var end_facing: int = samples[-1].facing
	_check(name + " moves its distance and faces away",
		rs.size() == st.roll_frames and absf(dist - want) < 0.05 and end_facing == -int(flick) and samples[-1].grounded,
		"%d frames (want %d), moved %.2f m (want %.2f), facing %d" % [rs.size(), st.roll_frames, dist, want, end_facing])
	_check(name + " intangible on its frame window",
		_intangible_window_ok(&"roll", st.roll_intangible_start, st.roll_intangible_end),
		"window %d-%d" % [st.roll_intangible_start, st.roll_intangible_end])


func _case_forward_roll() -> void:
	await _roll_case("Forward roll", 1, 1.0)


func _case_back_roll() -> void:
	await _roll_case("Back roll", 1, -1.0)


func _case_roll_stops_at_edge() -> void:
	await _start_grounded(7.0, -1)
	await _play([[5, {"dodge": true}], [1, {"dodge": true, "x": 1.0}], [45, {}]], 51)
	var always_grounded := true
	for s in samples:
		always_grounded = always_grounded and s.grounded
	var last: Dictionary = samples[-1]
	_check("Back roll toward the edge stops on the stage",
		_visited(&"roll") >= 0 and always_grounded and last.state == &"idle" and last.pos.x <= 8.0 and last.pos.x > 7.5,
		"grounded throughout %s, ended %s at x %.2f (edge 8.0)" % [always_grounded, last.state, last.pos.x])


## Playtest ("falling off I get buffered a little"): a jump pressed on the
## last frames before running off the edge started a jumpsquat that slid off
## and was cancelled: no jump at all. Melee: jumpsquat and ground attacks stop
## at the edge, so the press is never lost.
func _case_edge_press_not_lost() -> void:
	await _start_grounded(4.0)
	await _play([[1, {"x": 1.0}], [60, {"x": 1.0}]], 60)
	var off := -1
	for i in samples.size():
		if not samples[i].grounded:
			off = i
			break
	var jumps := []
	for back in [0, 1, 2, 3]:
		var press: int = off - back  # sample index = frame - 1: press on the last ground frames
		await _start_grounded(4.0)
		await _play([[1, {"x": 1.0}], [press - 1, {"x": 1.0}], [1, {"x": 1.0, "jump": true}], [40, {"x": 1.0}]], press + 40)
		jumps.append(_visited(&"jumpsquat") >= 0 and _max_y() > 1.0)
	await _start_grounded(4.0)
	await _play([[1, {"x": 1.0}], [off - 3, {"x": 1.0}], [1, {"x": 1.0, "attack": true}], [60, {}]], off + 60)
	var stayed := true
	for s in samples:
		if s.state == &"attack":
			stayed = stayed and s.grounded
	var last: Dictionary = samples[-1]
	_check("Edge: a jump pressed on the last ground frames still jumps; a dash attack stops at the edge",
		off > 0 and not jumps.has(false) and _visited(&"attack") >= 0 and stayed and last.grounded,
		"run left ground on sample %d; jumped when pressed 0-3 frames before: %s; dash attack stayed on %s, ended %s at x %.2f"
			% [off, jumps, stayed, last.state, last.pos.x])


func _case_jump_out_of_shield() -> void:
	await _start_grounded(0)
	await _play([[1, {"dodge": true}], [12, {"jump": true}], [60, {}]], 73)
	var full_h := _max_y()
	var full_ok := _duration(&"shield", &"jumpsquat") >= 0 and _visited(&"airdodge") == -1
	await _start_grounded(0)
	await _play([[6, {"dodge": true}], [1, {"dodge": true, "jump": true}], [70, {"dodge": true}]], 77)
	var short_h := _max_y()
	var short_ok := _duration(&"shield", &"jumpsquat") >= 0 and _visited(&"airdodge") == -1
	_check("Jump out of shield: short and full hop leave the ground",
		full_ok and short_ok and short_h > 0.5 and full_h > short_h * 1.5,
		"full hop OoS %s peak %.2f m, short hop OoS %s peak %.2f m" % [full_ok, full_h, short_ok, short_h])


func _case_wavedash_out_of_shield() -> void:
	await _start_grounded(-4)
	await _play([[6, {"dodge": true}], [1, {"jump": true}], [2, {}], [1, {"x": 1.0, "y": -0.3, "dodge": true}],
		[3, {"x": 1.0, "y": -0.3}], [40, {}]], 53)
	var land_i := _visited(&"landing")
	var dist: float = samples[-1].pos.x - (-4.0)
	var peak := _max_y()
	var from_shield: bool = samples[0].state == &"shield" and _duration(&"shield", &"jumpsquat") >= 0
	_check("Wavedash out of shield slides along the ground",
		from_shield and _duration(&"airdodge", &"landing") >= 0 and land_i >= 0 and land_i < 16 and dist > 1.5 and peak < 0.3,
		"from shield %s, landed sample %d, slide %.2f m, peak %.2f m" % [from_shield, land_i, dist, peak])


# --- Input: second buttons and tap jump ------------------------------------------

func _case_wavedash_oos_second_trigger() -> void:
	# Melee style: hold R to shield, press jump, press L without letting go of R.
	await _start_grounded(-4)
	await _play([[6, {"dodge": true}], [1, {"dodge": true, "jump": true}], [2, {"dodge": true}],
		[1, {"x": 1.0, "y": -0.3, "dodge": true, "dodge2": true}],
		[3, {"x": 1.0, "y": -0.3, "dodge": true, "dodge2": true}], [40, {}]], 53)
	var dist: float = samples[-1].pos.x - (-4.0)
	var ok := _duration(&"shield", &"jumpsquat") >= 0 and _duration(&"airdodge", &"landing") >= 0 		and dist > 1.5 and _max_y() < 0.3
	_check("Wavedash out of shield: hold R, jump, press L", ok,
		"airdodged %s, slide %.2f m, peak %.2f m" % [_visited(&"airdodge") >= 0, dist, _max_y()])


func _case_tap_jump_hops() -> void:
	input.tap_jump = true
	await _start_grounded(0)
	await _play([[30, {"y": 1.0}], [40, {}]], 70)
	var full_h := _max_y()
	await _start_grounded(0)
	await _play([[1, {"y": 1.0}]], 70)
	var short_h := _max_y()
	input.tap_jump = false
	_check("Tap jump: flick up and hold = full hop, flick and release = short hop",
		absf(full_h - 3.25) < 0.05 and absf(short_h - 1.36) < 0.05,
		"full %.2f m (want 3.25), short %.2f m (want 1.36)" % [full_h, short_h])


func _case_tap_jump_slow_tilt() -> void:
	input.tap_jump = true
	await _start_grounded(0)
	await _play([[2, {"y": 0.4}], [2, {"y": 0.55}], [2, {"y": 0.7}], [30, {"y": 1.0}]], 36)
	input.tap_jump = false
	_check("Tap jump: a slow tilt up doesn't jump", _visited(&"jumpsquat") == -1 and _max_y() < 0.1,
		"jumpsquat at %d, peak %.2f m" % [_visited(&"jumpsquat"), _max_y()])


func _case_tap_jump_off() -> void:
	await _start_grounded(0)
	await _play([[20, {"y": 1.0}]], 30)
	_check("Tap jump off: flick up doesn't jump", _visited(&"jumpsquat") == -1,
		"jumpsquat at %d" % _visited(&"jumpsquat"))


func _case_tap_jump_double_jump() -> void:
	input.tap_jump = true
	await _start_grounded(0)
	await _play([[12, {"jump": true}], [16, {}], [1, {"y": 1.0}], [60, {}]], 90)
	input.tap_jump = false
	_check("Tap jump: flick up in the air double jumps", _max_y() > 4.0, "peak %.2f m" % _max_y())


func _case_tap_jump_roll_from_run() -> void:
	# Run left, then roll the stick along the rim from left to up over 6
	# frames (15 degrees a frame), the way a thumb does it.
	input.tap_jump = true
	await _start_grounded(4, -1)
	var steps: Array = [[25, {"x": -1.0}]]
	for i in range(1, 7):
		var a := deg_to_rad(180.0 - 15.0 * i)
		steps.append([1, {"x": cos(a), "y": sin(a)}])
	steps.append([30, {"y": 1.0}])
	await _play(steps, 61)
	input.tap_jump = false
	_check("Tap jump: rolling the stick from run to up jumps", _visited(&"jumpsquat") >= 0 and _max_y() > 1.0,
		"jumpsquat at %d, peak %.2f m" % [_visited(&"jumpsquat"), _max_y()])


func _case_second_jump_button() -> void:
	# Hold X through a full hop, press Y for the double jump.
	await _start_grounded(0)
	await _play([[28, {"jump": true}], [10, {"jump": true, "jump2": true}], [50, {}]], 88)
	_check("Second jump button double jumps while the first is held", _max_y() > 4.0,
		"peak %.2f m" % _max_y())


# --- Input recorder ---------------------------------------------------------------

func _case_record_and_replay() -> void:
	# A mix of everything: dash, wavedash out of shield (second trigger), tap
	# jump double jump, fast fall, shield, roll.
	var steps := [[6, {}], [8, {"x": 1.0}], [4, {}], [6, {"dodge": true}], [1, {"dodge": true, "jump": true}],
		[2, {"dodge": true}], [4, {"x": -1.0, "y": -0.3, "dodge": true, "dodge2": true}], [20, {}],
		[12, {"jump": true}], [10, {}], [1, {"y": 1.0}], [24, {}], [3, {"y": -1.0}], [30, {}],
		[8, {"dodge": true}], [2, {"x": 1.0, "dodge": true}], [40, {}]]
	var frames := 180
	await _start_grounded(-2)
	var start := fighter.global_position
	var recorder := InputRecorder.new(input)
	recorder.tap_jump = true
	fighter.input = recorder
	fighter.respawn(start)
	recorder.begin(start, fighter.facing)
	await _play(steps, frames)
	recorder.recording = false
	var recorded := samples.duplicate()
	var recorded_transitions := transitions.duplicate()

	# Round-trip through JSON, like the real file.
	var data: Dictionary = JSON.parse_string(JSON.stringify(recorder.to_dict()))
	var replay := ReplayInput.new(data)
	fighter.facing = -1  # must be restored by the replay
	fighter.input = replay
	fighter.respawn(replay.start_position())
	fighter.facing = replay.start_facing()
	await _play([], frames)
	fighter.input = input

	var mismatch := -1
	for i in frames:
		var a: Dictionary = recorded[i]
		var b: Dictionary = samples[i]
		if a.state != b.state or a.frame != b.frame or a.pos.distance_to(b.pos) > 0.0001:
			mismatch = i
			break
	var visited := PackedStringArray()
	for st in [&"dash", &"airdodge", &"shield", &"roll"]:
		if recorded_transitions.any(func(t): return t[1] == st):
			visited.append(st)
	_check("Recorded inputs replay frame for frame", mismatch == -1 and visited.size() == 4 		and recorder.frames.size() == frames,
		"first mismatch at %d, %d frames logged, covered %s" % [mismatch, recorder.frames.size(), ", ".join(visited)])
