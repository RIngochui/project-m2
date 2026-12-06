extends SceneTree
## Tests for the fighter's model playback (FighterVisual + FighterAnimMap).
## No real model yet: an AnimationPlayer and Animations are built in code with
## names from docs/ANIMATIONS.md. Each animation moves a "Marker" node along X
## by one unit per frame, so marker.position.x == the animation frame - 1.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/visual_tests.gd
## Exit code is the number of failed cases.

var fighter: Fighter
var visual: FighterVisual
var player: AnimationPlayer
var marker: Node3D
var failures := 0
var results: Array[String] = []


func _initialize() -> void:
	var scene: PackedScene = load("res://fighter/fighter.tscn")
	fighter = scene.instantiate()
	fighter.use_player_input = false
	fighter.world_driven = true  # we set state by hand; nothing ticks it
	root.add_child(fighter)
	visual = FighterVisual.new()
	fighter.add_child(visual)
	var model := Node3D.new()
	visual.add_child(model)
	marker = Node3D.new()
	marker.name = "Marker"
	model.add_child(marker)
	player = AnimationPlayer.new()
	model.add_child(player)
	_run_all.call_deferred()


func _run_all() -> void:
	await process_frame
	_case_no_model_does_nothing()
	_build_library(["idle", "walk", "jab_1", "fall", "jump", "hurt_light", "hurt_heavy", "tumble",
			"landing", "roll_forward", "ftilt", "ledge_hang", "ledge_catch"], {"idle": 61, "walk": 31, "fall": 21,
			"tumble": 21, "ledge_hang": 31})
	visual.attach(fighter, player)
	await _case_one_shot_seeks_frame()
	await _case_one_shot_holds_last_pose()
	await _case_loop_wraps()
	await _case_hitlag_holds_pose()
	await _case_facing_mirrors()
	await _case_split_actions()
	await _case_fallbacks()
	await _case_missing_warned_once()
	await _case_time_math()
	_case_travel_tilt()
	_case_jet_thrust()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

## An animation of `frames` frames at 60 fps, Marker.x going 0 .. frames-1.
func _make_anim(frames: int) -> Animation:
	var a := Animation.new()
	a.length = float(frames - 1) / 60.0
	var tr := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(tr, NodePath("Marker:position"))
	a.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR)
	a.track_insert_key(tr, 0.0, Vector3.ZERO)
	a.track_insert_key(tr, a.length, Vector3(frames - 1, 0, 0))
	return a


func _build_library(names: Array, frames: Dictionary) -> void:
	var lib := AnimationLibrary.new()
	for n in names:
		lib.add_animation(n, _make_anim(frames.get(n, 30)))
	player.add_animation_library("", lib)
	player.root_node = player.get_path_to(marker.get_parent())


func _set_state(state: StringName, frame: int) -> void:
	fighter.state = state
	fighter.state_frame = frame
	fighter.hitlag_frames = 0
	visual.update_pose()


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


## Marker x after the pose: the 0-based frame the model is showing.
func _shown() -> float:
	return snappedf(marker.position.x, 0.01)


# --- Cases ----------------------------------------------------------------------

func _case_no_model_does_nothing() -> void:
	var v := FighterVisual.new()
	fighter.add_child(v)
	v.update_pose()
	_check("No model assigned: visual does nothing", not v.is_physics_processing() and v.action == &"",
		"physics=%s action='%s'" % [v.is_physics_processing(), v.action])
	v.queue_free()


func _case_one_shot_seeks_frame() -> void:
	fighter.current_move = MoveData.new()
	fighter.current_move.id = &"jab_1"
	_set_state(&"attack", 5)
	await process_frame
	_check("jab_1 on frame 5 shows animation frame 5", visual.action == &"jab_1" and _shown() == 4.0,
		"action=%s shown=%s time=%s" % [visual.action, _shown(), player.current_animation_position])
	_check("Seek time is (frame - 1) / 60", is_equal_approx(player.current_animation_position, 4.0 / 60.0),
		"%s" % player.current_animation_position)
	_set_state(&"attack", 1)
	_check("Frame 1 is the first pose", _shown() == 0.0, "shown=%s" % _shown())
	_set_state(&"attack", 12)
	_check("Pose follows later frames", _shown() == 11.0, "shown=%s" % _shown())
	_set_state(&"attack", 3)
	_check("Frames can go back (seek, not play)", _shown() == 2.0, "shown=%s" % _shown())


func _case_one_shot_holds_last_pose() -> void:
	_set_state(&"attack", 30)
	_set_state(&"attack", 80)
	_check("One-shot past its end holds the last pose", _shown() == 29.0, "shown=%s" % _shown())


func _case_loop_wraps() -> void:
	# idle: 61 frames, last = first, so period 60.
	_set_state(&"idle", 1)
	var first := _shown()
	_set_state(&"idle", 61)
	var wrapped := _shown()
	_set_state(&"idle", 65)
	var later := _shown()
	_check("Loop wraps (frame 61 of a 60 frame loop is frame 1)", first == 0.0 and wrapped == 0.0 and later == 4.0,
		"1->%s 61->%s 65->%s" % [first, wrapped, later])
	_set_state(&"idle", 30)
	_check("Loop mid-frame", _shown() == 29.0, "shown=%s" % _shown())


func _case_hitlag_holds_pose() -> void:
	fighter.current_move.id = &"jab_1"
	_set_state(&"attack", 7)
	var before := _shown()
	fighter.hitlag_frames = 5
	fighter.state_frame = 12  # would be a different pose if not frozen
	visual.update_pose()
	_check("Hitlag holds the pose", before == 6.0 and _shown() == 6.0, "before=%s during=%s" % [before, _shown()])
	fighter.hitlag_frames = 0
	visual.update_pose()
	_check("Pose resumes after hitlag", _shown() == 11.0, "shown=%s" % _shown())


func _case_facing_mirrors() -> void:
	fighter.facing = 1
	_set_state(&"idle", 3)
	var right := visual.scale.x
	fighter.facing = -1
	visual.update_pose()
	var left := visual.scale.x
	fighter.facing = 1
	visual.update_pose()
	var s := fighter.body_scale()  # the model is also scaled by body_scale
	_check("Facing mirrors the model", is_equal_approx(right, s) and is_equal_approx(left, -s)
			and is_equal_approx(visual.scale.x, s),
		"right=%s left=%s back=%s" % [right, left, visual.scale.x])


func _case_split_actions() -> void:
	fighter.facing = 1
	# jump vs fall by vertical velocity
	fighter.fastfalling = false
	fighter.vel = Vector2(0, 2.0)
	_set_state(&"airborne", 3)
	var rising := visual.action
	fighter.vel = Vector2(0, -1.0)
	_set_state(&"airborne", 3)
	var falling := visual.action
	_check("airborne: rising = jump, falling = fall", rising == &"jump" and falling == &"fall",
		"rising=%s falling=%s" % [rising, falling])
	# tumble: hurt_heavy first, then the tumble loop
	_set_state(&"tumble", 4)
	var early := visual.action
	_set_state(&"tumble", 30)
	var late := visual.action
	_check("tumble: hurt_heavy first, then tumble", early == &"hurt_heavy" and late == &"tumble",
		"early=%s late=%s" % [early, late])
	_set_state(&"hitstun", 4)
	_check("hitstun (not tumbling) = hurt_light", visual.action == &"hurt_light", "action=%s" % visual.action)
	# wall_splat has its own action; without it the model shows hurt_heavy
	_set_state(&"wall_splat", 6)
	var splat_wanted: StringName = FighterAnimMap.resolve(fighter, player.has_animation).wanted
	var with_splat := FighterAnimMap.pick(&"wall_splat", func(n): return n == &"wall_splat" or n == &"idle")
	_check("wall_splat: wants wall_splat, falls back to hurt_heavy", splat_wanted == &"wall_splat"
			and visual.action == &"hurt_heavy" and with_splat == &"wall_splat",
		"wanted=%s shown=%s with it=%s" % [splat_wanted, visual.action, with_splat])
	# roll direction relative to facing
	fighter.set(&"_roll_dir", 1)
	_set_state(&"roll", 4)
	_check("roll toward facing = roll_forward", visual.action == &"roll_forward", "action=%s" % visual.action)
	# ledge catch then hang
	_set_state(&"ledge_hang", 3)
	var catching := visual.action
	_set_state(&"ledge_hang", 20)
	_check("ledge_hang: catch first, then hang loop", catching == &"ledge_catch" and visual.action == &"ledge_hang",
		"%s then %s" % [catching, visual.action])
	# heavy landing needs the lag to be longer than a plain landing
	fighter.set(&"_landing_lag", fighter.stats.landing_lag)
	_set_state(&"landing", 2)
	var plain: StringName = FighterAnimMap.resolve(fighter, player.has_animation).wanted
	fighter.set(&"_landing_lag", fighter.stats.landing_lag + 6)
	var heavy: StringName = FighterAnimMap.resolve(fighter, player.has_animation).wanted
	_check("landing vs landing_heavy by lag", plain == &"landing" and heavy == &"landing_heavy",
		"plain=%s heavy=%s" % [plain, heavy])


func _case_fallbacks() -> void:
	fighter.vel = Vector2(0, -1.0)
	fighter.fastfalling = true
	_set_state(&"airborne", 8)
	var ff := visual.action
	fighter.fastfalling = false
	fighter.current_move.id = &"fsmash_up"
	_set_state(&"attack", 5)
	var attack := visual.action
	fighter.current_move.id = &"ftilt_up"
	_set_state(&"attack", 5)
	var angled := visual.action
	_set_state(&"dizzy", 5)
	_check("Missing animations fall back (fastfall>fall, attack>idle, ftilt_up>ftilt, other>idle)",
		ff == &"fall" and attack == &"idle" and angled == &"ftilt" and visual.action == &"idle",
		"fastfall=%s fsmash_up=%s ftilt_up=%s dizzy=%s" % [ff, attack, angled, visual.action])
	_check("Fallback keeps the frame", _shown() == 4.0 or visual.action == &"idle", "shown=%s" % _shown())
	var none := FighterAnimMap.pick(&"jab_1", func(_n): return false)
	_check("Nothing at all available gives no action", none == &"", "got '%s'" % none)


func _case_missing_warned_once() -> void:
	var seen: Array = []
	visual.animation_missing.connect(func(a): seen.append(a))
	visual.missing.clear()
	fighter.current_move.id = &"dair"
	for i in 5:
		_set_state(&"attack", 3 + i)
	_check("Missing animation reported once, not every frame", seen == [&"dair"] and visual.missing_actions() == [&"dair"],
		"seen=%s" % [seen])


func _case_time_math() -> void:
	var ok := is_equal_approx(FighterAnimMap.time_for(0.5, 1, false), 0.0) \
			and is_equal_approx(FighterAnimMap.time_for(0.5, 16, false), 0.25) \
			and is_equal_approx(FighterAnimMap.time_for(0.5, 99, false), 0.5) \
			and is_equal_approx(FighterAnimMap.time_for(1.0, 61, true), 0.0) \
			and is_equal_approx(FighterAnimMap.time_for(1.0, 91, true), 0.5) \
			and FighterAnimMap.time_for(0.0, 9, true) == 0.0
	_check("time_for: one-shot clamps, loops wrap", ok, "")


## Up special travel: the model tilts so the dash pose points along the aim
## (Fighter._travel_dir), only between the move's travel_start and travel_end.
func _case_travel_tilt() -> void:
	var m := MoveData.new()
	m.id = &"special_up"
	m.travel_start = 43
	m.travel_end = 72
	fighter.current_move = m
	var base := deg_to_rad(visual.travel_pose_angle)
	fighter.facing = 1
	fighter.set(&"_travel_dir", Vector2(0.0, 1.0))
	_set_state(&"air_attack", 30)
	var before := visual.rotation.z
	_set_state(&"air_attack", 50)
	var up := visual.rotation.z
	_check("Before travel_start the model is upright", is_zero_approx(before), "rot=%.3f" % before)
	_check("Aiming straight up tilts the dash pose up (90 - pose angle)", is_equal_approx(up, PI / 2.0 - base),
		"rot=%.3f want %.3f" % [up, PI / 2.0 - base])
	# The model's hips (model space) stay where they'd be untilted (scaled by body_scale).
	var hips := Vector3(0.0, visual.travel_pivot_height, 0.0)
	var hips_want := hips * fighter.body_scale()
	_check("Tilt turns around the pivot (hips), not the feet", (visual.transform * hips).is_equal_approx(hips_want),
		"pivot -> %s, want %s" % [visual.transform * hips, hips_want])
	fighter.set(&"_travel_dir", Vector2(1.0, 0.0))
	_set_state(&"air_attack", 60)
	var fwd := visual.rotation.z
	fighter.facing = -1
	fighter.set(&"_travel_dir", Vector2(-0.7071, -0.7071))
	_set_state(&"air_attack", 60)
	var down_left := visual.rotation.z
	# Facing left the model is mirrored, so a downward tilt is a positive rotation.
	var want := -(deg_to_rad(-45.0) - base)
	_check("Sideways and diagonal aims tilt by aim angle minus pose angle, mirrored by facing",
		is_equal_approx(fwd, -base) and is_equal_approx(down_left, want),
		"fwd=%.3f want %.3f, down-left=%.3f want %.3f" % [fwd, -base, down_left, want])
	_set_state(&"air_attack", 80)
	_check("After travel_end the model is upright again", is_zero_approx(visual.rotation.z) and
		visual.position.is_zero_approx(), "rot=%.3f pos=%s" % [visual.rotation.z, visual.position])
	fighter.facing = 1


## Jetpack flames (visual): off outside specials, mild thrust in a special,
## full boost while the special moves fast; Jax's model has the bone.
func _case_jet_thrust() -> void:
	var ms: Moveset = fighter.moveset
	var saved_move := fighter.current_move
	var saved_vel := fighter.vel
	var got := []
	fighter.state = &"idle"
	fighter.current_move = null
	got.append(JetFlames.thrust(fighter))
	fighter.state = &"attack"
	fighter.current_move = ms.get_move(&"ftilt")
	got.append(JetFlames.thrust(fighter))
	fighter.current_move = ms.get_move(&"special_side")
	fighter.vel = Vector2.ZERO
	got.append(JetFlames.thrust(fighter))
	fighter.state = &"air_attack"
	fighter.current_move = ms.get_move(&"special_side_air")
	fighter.vel = Vector2(2.2, 0.0)
	got.append(JetFlames.thrust(fighter))
	fighter.current_move = saved_move
	fighter.vel = saved_vel
	fighter.state = &"idle"
	var jax: Node = (load("res://assets/models/jax.glb") as PackedScene).instantiate()
	var flames := JetFlames.attach_to(jax, fighter)
	var grunt: Node = (load("res://assets/models/grunt.glb") as PackedScene).instantiate()
	var none := JetFlames.attach_to(grunt, fighter)
	_check("Jet flames: off idle and in a tilt, thrust in a special, boost while it dashes; only on Jax's jetpack bone",
		got == [0.0, 0.0, JetFlames.THRUST, JetFlames.BOOST] and flames != null and none == null,
		"thrust idle/ftilt/side special still/side special dashing %s, on Jax %s, on grunt %s"
			% [got, flames != null, none != null])
	jax.free()
	grunt.free()
