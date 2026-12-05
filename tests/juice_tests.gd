extends SceneTree
## Juice and camera tests: the slow motion tick gate (frame-counted, same
## fight tick for tick), slow motion on a cleared wave, screen shake (a fixed
## pattern), hit sparks and the KO flash wired to gameplay signals, effects
## never changing gameplay, the fight camera's framing math, and blast lines
## derived from the room's camera bounds.
##
## Same harness as environment_tests.gd: the real test room, the player on a
## ScriptedInput. Slow motion is off in tests unless a case turns it on.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/juice_tests.gd
## Exit code is the number of failed cases.

const BATON := preload("res://enemies/archetypes/baton_grunt.tres")

var room: Node3D
var fighter: Fighter
var dummy: Fighter
var world: CombatWorld
var input: ScriptedInput
var failures := 0
var results: Array[String] = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_case_gate_pattern()
	_case_gate_off_by_default()
	_case_shake_pattern()
	_case_blast_from_bounds()
	_case_framing_alone_and_radius()
	_case_framing_fits_enemies()
	_case_framing_caps_and_bounds()
	_case_ko_effect_on_screen()
	await _case_room_blast_lines()
	await _case_room_slow_motion_off_in_tests()
	await _case_wave_clear_slow_motion()
	await _case_not_last_enemy_no_slow_motion()
	await _case_slow_motion_same_fight()
	await _case_hit_feedback()
	await _case_splat_and_trap_shake()
	_case_sound_files()
	await _case_sounds_in_a_fight()
	await _case_effects_never_change_gameplay()
	await _case_room_camera_stays_in_bounds()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

func _new_room(seed := 1, bounds := Rect2()) -> void:
	await process_frame
	if room != null:
		root.remove_child(room)
		room.free()
	room = (load("res://scenes/test_room.tscn") as PackedScene).instantiate()
	room.room_seed = seed
	if bounds.has_area():
		room.camera_bounds = bounds
	fighter = room.get_node("Fighter")
	dummy = room.get_node("Dummy")
	world = room.get_node("CombatWorld")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	dummy.input = ScriptedInput.new()
	root.add_child(room)
	fighter.global_position = Vector3(0, 0, 0)
	fighter.facing = 1
	dummy.global_position = Vector3(-15, 3.0, 0)
	dummy.spawn_point = dummy.global_position
	await _frames(12)


## An enemy of `arch` standing still (no AI) at x, facing `face`.
func _still(arch: EnemyArchetype, x: float, face := -1) -> Fighter:
	var e: Fighter = room.spawn_enemy(arch, Vector3(x, 0.0, 0.0))
	e.input = ScriptedInput.new()
	e.facing = face
	return e


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


## A still grunt at x 1 with `percent`, then the player's forward smash (C-stick).
func _smash_grunt(percent: float) -> Fighter:
	var e := _still(BATON, 1.0)
	await _frames(15)
	e.percent = percent
	input.load_steps([[1, {}], [1, {"cx": 1.0}], [500, {}]])
	return e


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


## A FightCamera (not in a tree) with the test room's defaults.
static func _cam(bounds := Rect2(-24.0, -10.0, 48.0, 24.0)) -> FightCamera:
	var c := FightCamera.new()
	c.fov = 50.0
	c.bounds = bounds
	return c


static func _view(g: Vector3, cam: FightCamera, aspect: float) -> Rect2:
	var half := FightCamera.view_half(g.z, cam.fov, aspect)
	return Rect2(Vector2(g.x, g.y) - half, half * 2.0)


static func _inside(inner: Rect2, outer: Rect2, eps := 0.001) -> bool:
	return inner.position.x >= outer.position.x - eps and inner.position.y >= outer.position.y - eps \
		and inner.end.x <= outer.end.x + eps and inner.end.y <= outer.end.y + eps


# --- Slow motion gate (pure) ---------------------------------------------------------------

func _case_gate_pattern() -> void:
	var g := SlowMotion.new()
	g.enabled = true
	g.start(9, 3)
	var runs := ""
	var scales: Array = []
	for i in 12:
		scales.append(snappedf(g.visual_scale(), 0.01))
		runs += "T" if g.advance() else "."
	var a0 := g.alpha(0.5)
	g.start(6, 2)
	g.advance()  # tick
	var a1 := g.alpha(0.5)  # 0 frames since the tick + half a frame, of 2
	g.advance()  # skip
	var a2 := g.alpha(0.5)
	_check("Slow motion gate: one tick every `factor` physics frames for `frames` frames, then every frame",
		runs == "T..T..T..TTT" and g.skipped == 7 and scales[0] == 0.33 and scales[11] == 1.0 and a0 == 1.0
			and is_equal_approx(a1, 0.25) and is_equal_approx(a2, 0.75),
		"pattern %s, skipped %d, visual scale %s -> %s, alpha %.2f / %.2f / %.2f" % [runs, g.skipped, scales[0],
			scales[11], a0, a1, a2])


func _case_gate_off_by_default() -> void:
	var g := SlowMotion.new()
	g.start(60, 3)
	var all := true
	for i in 10:
		all = all and g.advance()
	_check("Slow motion gate is off until enabled (start does nothing)", all and not g.is_active(), "")


# --- Screen shake (pure) ---------------------------------------------------------------------

func _case_shake_pattern() -> void:
	var a := ScreenShake.new()
	var b := ScreenShake.new()
	var oa: Array = []
	var ob: Array = []
	for s in [a, b]:
		s.add(0.4, 20, Vector2.RIGHT)
	for i in 25:
		oa.append(a.offset())
		ob.append(b.offset())
		a.step()
		b.step()
	var peak := 0.0
	for o: Vector2 in oa:
		peak = maxf(peak, o.length())
	var weak := ScreenShake.new()
	weak.add(0.5, 10)
	weak.step()
	weak.add(0.1, 30)  # weaker: only extends
	var kept := is_equal_approx(weak.strength, 0.5) and weak.length == 31
	weak.add(0.9, 5)  # stronger: replaces
	var replaced := is_equal_approx(weak.strength, 0.9) and weak.frame == 0
	_check("Screen shake: fixed pattern (same adds = same offsets), fades to zero, stronger replaces",
		oa == ob and peak > 0.1 and peak <= 0.4 * 1.2 and oa[24] == Vector2.ZERO and kept and replaced
			and ScreenShake.pattern(0.3, 7, 0.9, Vector2.ZERO) == ScreenShake.pattern(0.3, 7, 0.9, Vector2.ZERO),
		"peak %.3f m, end %s, weaker kept %s, stronger replaced %s" % [peak, oa[24], kept, replaced])


# --- Blast lines and camera framing (pure) ----------------------------------------------------

func _case_blast_from_bounds() -> void:
	var z := BlastZones.from_bounds(Rect2(-24.0, -10.0, 48.0, 24.0), 4.0)
	var r := z.rect()
	_check("Blast lines = camera bounds + margin (test room: -28/28/-14/18, unchanged)",
		z.left == -28.0 and z.right == 28.0 and z.bottom == -14.0 and z.top == 18.0 and z.top_needs_damage_state
			and r == Rect2(-28.0, -14.0, 56.0, 32.0),
		"left %.1f right %.1f bottom %.1f top %.1f" % [z.left, z.right, z.bottom, z.top])


func _case_framing_alone_and_radius() -> void:
	var c := _cam()
	var aspect := 16.0 / 9.0
	var none: Array[Vector2] = []
	var far: Array[Vector2] = [Vector2(30.0, 0.0)]
	var alone := c.framing(Vector2.ZERO, none, aspect)
	var with_far := c.framing(Vector2.ZERO, far, aspect)
	_check("Camera alone: closest zoom, centered on you; enemies past frame_radius are ignored",
		is_equal_approx(alone.z, c.min_distance) and is_equal_approx(alone.x, 0.0) and alone.y > 0.8
			and alone == with_far,
		"alone %s, with a far enemy %s" % [alone, with_far])
	c.free()


func _case_framing_fits_enemies() -> void:
	var c := _cam()
	var aspect := 16.0 / 9.0
	var others: Array[Vector2] = [Vector2(12.0, 0.0), Vector2(-10.0, 3.0)]
	var g := c.framing(Vector2.ZERO, others, aspect)
	var v := _view(g, c, aspect)
	var all_in := v.has_point(Vector2(12.0, 1.6)) and v.has_point(Vector2(-10.0, 4.6)) and v.has_point(Vector2.ZERO)
	var margin := minf(v.end.x - 12.0, -10.0 - v.position.x)
	_check("Camera zooms out to fit nearby enemies (with padding)",
		g.z > c.min_distance and g.z <= c.max_distance and all_in and margin >= c.padding.x - 0.01,
		"distance %.2f, view %s, side margin %.2f m" % [g.z, v, margin])
	c.free()


func _case_framing_caps_and_bounds() -> void:
	var c := _cam()
	var aspect := 16.0 / 9.0
	c.frame_radius = 40.0
	var spread: Array[Vector2] = [Vector2(-20.0, 0.0), Vector2(20.0, 0.0), Vector2(0.0, 12.0)]
	var g := c.framing(Vector2(-14.0, 0.0), spread, aspect)
	var v := _view(g, c, aspect)
	var focus_in := v.has_point(Vector2(-14.0, 0.0)) and v.has_point(Vector2(-14.0, 1.6))
	var bounds := c.bounds
	var edge := c.framing(Vector2(-23.5, -9.0), [] as Array[Vector2], aspect)
	var ve := _view(edge, c, aspect)
	c.bounds = Rect2(-10.0, -5.0, 20.0, 10.0)  # smaller than the closest zoom's view
	var tight := c.framing(Vector2.ZERO, [] as Array[Vector2], aspect)
	var vt := _view(tight, c, aspect)
	_check("Camera: zoom capped at max_distance, you stay in view, never shows past the bounds",
		g.z <= c.max_distance + 0.001 and focus_in and _inside(v, bounds) and _inside(ve, bounds)
			and _inside(vt, c.bounds) and tight.z < c.min_distance,
		"spread: distance %.2f view %s; edge view %s; tight bounds: distance %.2f view %s" % [g.z, v, ve, tight.z, vt])
	c.free()


func _case_ko_effect_on_screen() -> void:
	var aspect := 16.0 / 9.0
	var ok := true
	var detail := ""
	for dist in [16.0, 24.0]:
		var half := FightCamera.view_half(dist, 50.0, aspect)
		var view := Rect2(Vector2(3.0, 2.0) - half, half * 2.0)
		var p := KoEffect.on_screen(Vector3(40.0, -30.0, 0.0), view)
		var want := Vector2(view.end.x - KoEffect.EDGE_MARGIN, view.position.y + KoEffect.EDGE_MARGIN)
		ok = ok and is_equal_approx(p.x, want.x) and is_equal_approx(p.y, want.y)
		detail += "at %.0f m: %s  " % [dist, Vector2(p.x, p.y)]
	_check("KO burst clamps to the camera's view at any zoom", ok, detail)


# --- In the room ---------------------------------------------------------------------------

func _case_room_blast_lines() -> void:
	await _new_room()
	var same: bool = world.blast_zones == room.blast_zones and room.camera.bounds == room.camera_bounds
	var old := world.blast_zones.rect() == Rect2(-28.0, -14.0, 56.0, 32.0)
	var marker := (room.get_node("BlastRight") as Node3D).position.x == world.blast_zones.right
	await _new_room(1, Rect2(-10.0, -6.0, 20.0, 18.0))
	var moved: bool = world.blast_zones.rect() == Rect2(-14.0, -10.0, 28.0, 26.0) and room.camera.bounds.position.x == -10.0
	_check("Room: blast lines come from its camera bounds (one source), markers follow",
		same and old and marker and moved, "same %s, test room numbers %s, marker %s, other bounds follow %s"
			% [same, old, marker, moved])


func _case_room_slow_motion_off_in_tests() -> void:
	await _new_room()
	_check("Room: slow motion is off when the player isn't on live input (tests)",
		not world.slow_motion.enabled and room.juice != null, "enabled %s" % world.slow_motion.enabled)


## KO a lone grunt with a forward smash. Returns {ko, active, frames_left} at the KO.
func _ko_lone_grunt(enable: bool, extra_enemy := false) -> Dictionary:
	await _new_room(7)
	world.slow_motion.enabled = enable
	if extra_enemy:
		_still(BATON, -6.0, 1)
	var e := await _smash_grunt(150.0)
	var st := {"ko": false, "active": false, "frames_left": 0}
	world.fighter_ko.connect(func(f: Fighter, _p, _s) -> void:
		if f == e:
			st.ko = true
			st.active = world.slow_motion.is_active()
			st.frames_left = world.slow_motion.frames_left)
	await _frames(200)
	return st


func _case_wave_clear_slow_motion() -> void:
	var on := await _ko_lone_grunt(true)
	var off := await _ko_lone_grunt(false)
	var s: JuiceSettings = room.juice.settings
	_check("Last enemy KO'd: slow motion starts (when enabled), for the JuiceSettings frames and factor",
		on.ko and on.active and on.frames_left == s.slow_motion_frames and off.ko and not off.active,
		"enabled: KO %s, slow %s (%d frames, 1/%d); disabled: KO %s, slow %s" % [on.ko, on.active, on.frames_left,
			s.slow_motion_factor, off.ko, off.active])


func _case_not_last_enemy_no_slow_motion() -> void:
	var st := await _ko_lone_grunt(true, true)
	_check("An enemy KO'd while others remain: no slow motion", st.ko and not st.active, "KO %s, slow %s"
		% [st.ko, st.active])


## Runs a seeded crowd fight until `ticks` gameplay ticks, recording each
## tick's state. With `slow` the room slows the game from physics frame 30.
## Returns [rows, physics frames it took].
func _tick_trace(ticks: int, slow: bool) -> Array:
	await _new_room(21)
	world.slow_motion.enabled = slow
	room.spawn_wave()
	var steps := []
	for i in 6:
		steps.append_array([[50, {"x": 0.5}], [12, {}], [1, {"attack": true}], [25, {}],
			[50, {"x": -0.5}], [12, {}], [1, {"attack": true}], [25, {}]])
	input.load_steps(steps)
	var rows: Array = []
	world.tick_started.connect(func(t: int) -> void:
		var row := [t, fighter.state, fighter.state_frame, snappedf(fighter.global_position.x, 0.0001),
			snappedf(fighter.percent, 0.01), room.director.used()]
		for e in room.enemies:
			if is_instance_valid(e):
				row.append_array([e.fighter_id, e.state, snappedf(e.global_position.x, 0.0001),
					snappedf(e.global_position.y, 0.0001), snappedf(e.percent, 0.01)])
		rows.append(row))
	var start := world.tick
	var frames := 0
	while world.tick - start < ticks:
		if slow and frames == 30:
			world.slow_motion.start(150, 3)
		await physics_frame
		frames += 1
	return [rows, frames]


func _case_slow_motion_same_fight() -> void:
	var a := await _tick_trace(300, false)
	var b := await _tick_trace(300, true)
	var ra: Array = (a[0] as Array).slice(0, 300)
	var rb: Array = (b[0] as Array).slice(0, 300)
	var first_diff := -1
	for i in mini(ra.size(), rb.size()):
		if ra[i] != rb[i]:
			first_diff = i
			break
	# 150 slowed frames run 50 ticks: 100 extra physics frames for the same 300 ticks.
	_check("Slow motion is the same fight tick for tick (AI and attack tokens included), only stretched",
		ra.size() == 300 and ra == rb and b[1] - a[1] == 100,
		"ticks %d / %d, first mismatch %d, physics frames %d vs %d" % [ra.size(), rb.size(), first_diff, a[1], b[1]])


func _case_hit_feedback() -> void:
	await _new_room(7)
	var cam: FightCamera = room.camera
	var j: Juice = room.juice
	# A jab at 0%: a spark, no shake (knockback under shake_min_knockback).
	var weak := _still(BATON, 1.0)
	await _frames(15)
	var sparks0 := j.sparks_spawned
	var shakes0 := j.shakes
	input.load_steps([[1, {"attack": true}], [40, {}]])
	await _frames(40)
	var weak_spark := j.sparks_spawned > sparks0
	var weak_shake := j.shakes - shakes0
	var weak_kb: float = weak.last_hit.get("kb", 0.0)
	var spark_nodes := 0
	for n in room.get_children():
		if n is HitSpark:
			spark_nodes += 1
	# A forward smash at 150%: a strong shake, then the KO flash.
	weak.percent = 150.0
	var st := {"shake": 0.0, "flash": 0.0}
	world.hit_landed.connect(func(a: Fighter, t: Fighter, _h, _s) -> void:
		if a == fighter and t == weak:
			st.shake = cam.shake.current_strength())
	world.fighter_ko.connect(func(f: Fighter, _p, _s) -> void:
		if f == weak:
			st.flash = j.flash_alpha())
	input.load_steps([[1, {}], [1, {"cx": 1.0}], [300, {}]])
	await _frames(200)
	_check("Hit feedback: every hit sparks; strong hits shake, weak ones don't; a KO flashes and shakes",
		weak_spark and weak_shake == 0 and weak_kb < j.settings.shake_min_knockback and st.shake > 0.1
			and st.flash > 0.0 and j.flashes == 1,
		"jab: spark %s (%d spark nodes), kb %.1f, shakes %d; smash shake %.2f m; KO flash alpha %.2f, flashes %d"
			% [weak_spark, spark_nodes, weak_kb, weak_shake, st.shake, st.flash, j.flashes])


func _case_splat_and_trap_shake() -> void:
	await _new_room(7)
	var j: Juice = room.juice
	var e := _still(BATON, 3.0)
	await _frames(5)
	var s0 := j.shakes
	var sp0 := j.sparks_spawned
	e.wall_splatted.emit(false)
	var after_splat := j.shakes - s0
	var spark := j.sparks_spawned - sp0
	var trap := room.get_node("ElectricFence") as Trap
	trap.fired.emit(e, fighter)
	var after_trap := j.shakes - s0
	_check("Wall splats (spawned enemies too) and trap fires shake the camera",
		after_splat == 1 and spark == 1 and after_trap == 2 and room.camera.shake.current_strength() > 0.0,
		"splat shakes %d sparks %d, after the trap %d" % [after_splat, spark, after_trap])


## Every sound the game asks for exists and loads.
func _case_sound_files() -> void:
	var names := [&"hit_light", &"hit_medium", &"hit_heavy", &"hit_shield", &"shield_break", &"ko",
		&"splat", &"zap", &"jump", &"double_jump", &"land", &"whoosh", &"ledge", &"grab", &"trap",
		&"wave_clear", &"menu_move", &"menu_ok", &"menu_back"]
	var missing := []
	for n: StringName in names:
		if Sfx.stream(n) == null:
			missing.append(n)
	var s := JuiceSettings.new()
	var tiers := [Juice.hit_sound(3.0, false, s), Juice.hit_sound(9.0, false, s),
		Juice.hit_sound(18.0, false, s), Juice.hit_sound(18.0, true, s)]
	_check("Sound: every effect file loads; hit sound grows with damage, shield has its own",
		missing.is_empty() and tiers == [&"hit_light", &"hit_medium", &"hit_heavy", &"hit_shield"],
		"missing %s, tiers %s" % [missing, tiers])


## A jump, a jab and a KO smash play their sounds.
func _case_sounds_in_a_fight() -> void:
	await _new_room(7)
	var j: Juice = room.juice
	var e := _still(BATON, 1.5)
	await _frames(15)
	input.load_steps([[1, {"jump": true}], [60, {}]])
	await _frames(60)
	input.load_steps([[1, {"attack": true}], [40, {}]])
	await _frames(40)
	e.percent = 150.0
	input.load_steps([[1, {}], [1, {"cx": 1.0}], [300, {}]])
	await _frames(200)
	fighter.barrier_shocked.emit(1, false)
	var c: Dictionary = j.sfx.counts
	var want := [&"jump", &"land", &"whoosh", &"hit_light", &"ko", &"zap"]
	var got := []
	for w: StringName in want:
		if c.get(w, 0) > 0:
			got.append(w)
	var heavy: int = c.get(&"hit_medium", 0) + c.get(&"hit_heavy", 0)
	_check("Sound: jump, landing, whoosh, light jab, heavier smash, KO and barrier zap all play",
		got.size() == want.size() and heavy > 0, "played %s" % c)


## The forward smash KO, recording every tick. `juice` false = the room's Juice disconnected.
func _smash_trace(juice: bool) -> Array:
	await _new_room(7)
	if not juice:
		var j: Juice = room.juice
		world.hit_landed.disconnect(j._on_hit_landed)
		world.fighter_ko.disconnect(j._on_fighter_ko)
		world.tick_started.disconnect(j._on_tick_started)
	var grunt: WeakRef = weakref(await _smash_grunt(80.0))  # freed once KO'd
	var rows: Array = []
	world.tick_started.connect(func(t: int) -> void:
		var e := grunt.get_ref() as Fighter
		rows.append([t, fighter.state, snappedf(fighter.global_position.x, 0.0001),
			e.state if e != null else &"freed",
			snappedf(e.global_position.x, 0.0001) if e != null else 0.0,
			snappedf(e.global_position.y, 0.0001) if e != null else 0.0]))
	await _frames(150)
	return rows


func _case_effects_never_change_gameplay() -> void:
	var with_fx := (await _smash_trace(true)).slice(0, 140)
	var without := (await _smash_trace(false)).slice(0, 140)
	_check("Effects never change gameplay (same ticks with and without Juice)",
		with_fx.size() == 140 and with_fx == without, "%d ticks, equal %s" % [with_fx.size(), with_fx == without])


func _case_room_camera_stays_in_bounds() -> void:
	await _new_room(3)
	var cam: FightCamera = room.camera
	var bounds: Rect2 = room.camera_bounds
	cam.min_distance = 8.0  # close enough that fitting the grunt needs a zoom out
	# You on the far pillar (by the left camera bound), a grunt on the main floor.
	fighter.global_position = Vector3(-15.0, 3.2, 0.0)
	_still(BATON, -5.0, -1)
	await _frames(120)
	var v1 := FightCamera.view_rect(cam)
	var zoomed := cam.global_position.z > 8.5
	var both := v1.has_point(Vector2(fighter.global_position.x, fighter.global_position.y + 1.0)) 		and v1.has_point(Vector2(-5.0, 1.0))
	cam.shake.add(0.6, 30)
	await _frames(6)
	var v2 := FightCamera.view_rect(cam)
	_check("Room camera: zooms to fit, never shows past the camera bounds (shake included), both in view",
		zoomed and both and _inside(v1, bounds) and _inside(v2, bounds),
		"distance %.2f, view %s / %s, bounds %s" % [cam.global_position.z, v1, v2, bounds])
