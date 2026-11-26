extends SceneTree
## Automated combat tests: move data playback, the jab chain, hitboxes against
## a training dummy. Same harness pattern as movement_tests.gd: the player and
## the dummy each get a ScriptedInput, and every case checks frame by frame.
##
## Frame numbers follow Melee frame data: the tick the attack button is
## pressed is move frame 1.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/combat_tests.gd
## Exit code is the number of failed cases.

var room: Node3D
var fighter: Fighter
var dummy: Fighter
var world: CombatWorld
var input: ScriptedInput
var dummy_input: ScriptedInput
var base_moveset: Moveset
var samples: Array = []
var hits: Array = []
var failures := 0
var results: Array[String] = []
var _t0 := 0


func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/test_room.tscn")
	room = scene.instantiate()
	fighter = room.get_node("Fighter")
	dummy = room.get_node("Dummy")
	world = room.get_node("CombatWorld")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	dummy_input = ScriptedInput.new()
	dummy.input = dummy_input
	world.hit_landed.connect(_on_hit)
	root.add_child(room)
	base_moveset = fighter.moveset
	_run_all.call_deferred()


func _run_all() -> void:
	await _case_dummy_in_room()
	await _case_jab1_timing()
	await _case_hitbox_view_matches_data()
	await _case_jab_from_walk()
	await _case_iasa()
	await _case_jab_chain()
	await _case_jab_no_chain_outside_window()
	await _case_rapid_loop()
	await _case_jab_hits_once()
	await _case_jab_out_of_range()
	await _case_priority_and_groups()
	await _case_intangible_not_hit()
	await _case_shield_hit()
	await _case_mirrored_facing_left()
	await _case_move_motion()
	await _case_air_attack_landing_lag()
	await _case_determinism()
	# Damage, knockback, hitstun (milestone 4)
	await _case_knockback_formula()
	await _case_knockback_in_game()
	await _case_hitstun_formula()
	await _case_sakurai_angle()
	await _case_jab_damage_and_no_tumble()
	await _case_hitstun_frames_in_game()
	await _case_launch_decay()
	await _case_percent_launches_farther()
	await _case_tumble_threshold()
	await _case_tumble_act_after_hitstun()
	await _case_blast_zone_ko_resets_percent()
	# Hitlag (milestone 5)
	await _case_hitlag_formula()
	await _case_hitlag_freezes_both()
	await _case_hitlag_on_shield()
	await _case_press_during_hitlag_buffered()
	# DI (milestone 6)
	await _case_di_formula()
	await _case_di_in_game()
	await _case_di_reads_last_hitlag_frame()
	await _case_tick_order_by_id()
	await _case_replay_restores_dummy()
	# Jab 3 and Melee A-toggle counting
	await _case_jab3_hitboxes()
	await _case_jab3_knockback()
	await _case_mash_on_hit_gives_rapid()
	await _case_mash_whiff_gives_rapid()
	await _case_idle_continuable_gives_jab3()
	await _case_toggle_in_hitlag_dropped()
	await _case_jab3_then_rapid()
	await _case_hold_never_rapid()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

func _on_hit(attacker: Fighter, target: Fighter, hitbox: HitboxData, shielded: bool) -> void:
	hits.append({
		"tick": world.tick - _t0,
		"attacker": attacker.fighter_id,
		"target": target.fighter_id,
		"move": target.last_hit.move,
		"move_frame": target.last_hit.move_frame,
		"priority": hitbox.priority,
		"group": hitbox.group,
		"shielded": shielded,
	})


## Player standing at px, dummy standing at dx (meters), with the given facings.
func _setup(px: float, dx: float, player_facing := 1, dummy_facing := -1) -> void:
	input.load_steps([])
	dummy_input.load_steps([])
	fighter.moveset = base_moveset
	dummy.stats = fighter.stats
	fighter.respawn(Vector3(px, 0.05, 0))
	fighter.facing = player_facing
	dummy.respawn(Vector3(dx, 0.05, 0))
	dummy.facing = dummy_facing
	await _frames(12)


func _play(steps: Array, frames: int, dummy_steps: Array = []) -> void:
	samples.clear()
	hits.clear()
	input.load_steps(steps)
	dummy_input.load_steps(dummy_steps)
	_t0 = world.tick
	for i in frames:
		await physics_frame
		await process_frame
		samples.append({
			"state": fighter.state,
			"frame": fighter.state_frame,
			"move": fighter.current_move.id if fighter.is_attacking() else &"",
			"instance": fighter.move_instance,
			"active": _priorities(fighter.active_hitboxes()),
			"active_damage": fighter.active_hitboxes().map(func(h): return h.damage),
			"pos": fighter.global_position,
			"dummy_state": dummy.state,
			"dummy_intangible": dummy.is_intangible(),
			"dummy_shield": dummy.shield_health,
			"dummy_frame": dummy.state_frame,
			"dummy_pos": dummy.global_position,
			"dummy_percent": dummy.percent,
			"dummy_launch": dummy.launch_vel,
			"dummy_vel": dummy.vel,
			"dummy_hitstun": dummy.hitstun_left,
			"dummy_hitlag": dummy.hitlag_frames,
			"hitlag": fighter.hitlag_frames,
		})


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


func _priorities(boxes: Array[HitboxData]) -> Array:
	var out := []
	for h in boxes:
		out.append(h.priority)
	return out


func _count_move(id: StringName) -> int:
	return samples.filter(func(s): return s.move == id).size()


func _first_index(id: StringName) -> int:
	for i in samples.size():
		if samples[i].move == id:
			return i
	return -1


## Sample indices where a new instance of `id` started.
func _starts(id: StringName) -> Array:
	var out := []
	for i in samples.size():
		if samples[i].move == id and (i == 0 or samples[i].instance != samples[i - 1].instance):
			out.append(i)
	return out


## Frames on which a move has at least one hitbox, straight from its data.
func _data_active_frames(m: MoveData) -> Array:
	var out := []
	for f in range(1, m.total_frames + 1):
		for h in m.hitboxes:
			if f >= h.start and f <= h.end:
				out.append(f)
				break
	return out


func _hb(priority: int, group: int, start: int, end: int, offset: Vector2, radius: float) -> HitboxData:
	var h := HitboxData.new()
	h.priority = priority
	h.group = group
	h.start = start
	h.end = end
	h.offset = offset
	h.radius = radius
	h.damage = 1.0
	return h


func _test_move(id: StringName, total: int, boxes: Array[HitboxData]) -> MoveData:
	var m := MoveData.new()
	m.id = id
	m.total_frames = total
	m.hitboxes = boxes
	return m


## A copy of the brawler moveset with `slot` replaced, so tests never edit the shared resource.
func _with_slot(slot: StringName, m: MoveData) -> void:
	var ms: Moveset = base_moveset.duplicate()
	ms.moves = base_moveset.moves.duplicate()
	ms.moves[slot] = m
	fighter.moveset = ms


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


# --- Room and data ----------------------------------------------------------------

func _case_dummy_in_room() -> void:
	await _setup(0, 3)
	await _play([], 10)
	var neutral := dummy.input != null and not (dummy.input is PlayerInput)
	var standing: bool = samples[-1].dummy_state == &"idle"
	var ids_ok := fighter.fighter_id == 0 and dummy.fighter_id == 1
	# Knock the dummy off the bottom of the room: it should come back to its spawn.
	dummy.global_position = Vector3(0, -20, 0)
	await _frames(2)
	var spawn: Vector3 = room.dummy_spawn
	var back := dummy.global_position.distance_to(spawn) < 0.5
	_check("Training dummy stands still and respawns from the blast zone",
		neutral and standing and ids_ok and back and spawn.x > 1.0,
		"neutral input %s, state %s, ids %d/%d, respawned near (%.1f, %.1f): %s"
			% [neutral, samples[-1].dummy_state, fighter.fighter_id, dummy.fighter_id, spawn.x, spawn.y, back])


func _case_jab1_timing() -> void:
	await _setup(0, -6)
	var m := base_moveset.get_move(&"jab_1")
	await _play([[1, {"attack": true}]], m.total_frames + 10)
	var started: bool = samples[0].state == &"attack" and samples[0].move == &"jab_1" and samples[0].frame == 1
	var length := _count_move(&"jab_1")
	var after: Dictionary = samples[m.total_frames]
	var active := []
	for s in samples:
		if s.move == &"jab_1" and not s.active.is_empty():
			active.append(s.frame)
	var want_active := _data_active_frames(m)
	_check("Jab 1: starts on frame 1, lasts its total frames, then idle",
		started and length == m.total_frames and m.iasa == 0 and after.state == &"idle",
		"started %s, %d frames (data %d, IASA %d), then %s" % [started, length, m.total_frames, m.iasa, after.state])
	_check("Jab 1: hitboxes active exactly on their data frames",
		active == want_active and not want_active.is_empty(),
		"active %s (data %s)" % [active, want_active])


func _case_hitbox_view_matches_data() -> void:
	await _setup(0, -6)
	var view: HitboxView = room.get_node("HitboxView")
	await _play([[1, {"attack": true}]], 3)  # ends on jab 1 frame 3: hitboxes out
	view.refresh()
	var want := fighter.active_hitboxes().size()
	var hurt := fighter.hurtbox_shapes().size() + dummy.hurtbox_shapes().size()
	_check("Hitbox view: on by default, draws the active hitboxes and every hurtbox",
		view.visible and want > 0 and view.drawn_hitboxes() == want and view.drawn_hurtboxes() == hurt,
		"visible %s, hitboxes drawn %d (active %d), hurtboxes drawn %d (want %d)"
			% [view.visible, view.drawn_hitboxes(), want, view.drawn_hurtboxes(), hurt])


func _case_jab_from_walk() -> void:
	await _setup(0, -6)
	await _play([[10, {"x": 0.5}], [1, {"attack": true}], [5, {}]], 16)
	var walked: bool = samples[9].state == &"walk"
	_check("Let go of the stick while walking and press attack: jab",
		walked and samples[10].move == &"jab_1",
		"walking %s, then %s %s" % [walked, samples[10].state, samples[10].move])


func _case_iasa() -> void:
	var m := _test_move(&"test_iasa", 30, [] as Array[HitboxData])
	m.iasa = 10
	await _setup(0, -6)
	_with_slot(&"jab_1", m)
	await _play([[1, {"attack": true}], [29, {"x": 0.6}]], 30)
	var interrupted := _count_move(&"test_iasa")
	var then: StringName = samples[interrupted].state
	await _setup(0, -6)
	_with_slot(&"jab_1", m)
	await _play([[1, {"attack": true}], [35, {}]], 36)
	var full := _count_move(&"test_iasa")
	_check("IASA: other actions interrupt from the IASA frame, not before",
		interrupted == m.iasa - 1 and then == &"walk" and full == m.total_frames,
		"walked out on frame %d (IASA %d) into %s; with no input it plays all %d of %d"
			% [interrupted + 1, m.iasa, then, full, m.total_frames])


# --- Jab chain --------------------------------------------------------------------

func _case_jab_chain() -> void:
	var m1 := base_moveset.get_move(&"jab_1")
	await _setup(0, -6)
	# Press again on jab 1 frame 7: early, so jab 2 waits for the chain frame.
	await _play([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [40, {}]], 40)
	var j1 := _first_index(&"jab_2")
	var ok: bool = j1 == m1.chain_frame - 1 and samples[j1].frame == 1 and _count_move(&"jab_1") == j1
	_check("Jab 1 -> jab 2 on a second press, starting on the chain frame",
		ok and _starts(&"jab_rapid").is_empty(),
		"jab 2 started on jab 1 frame %d (chain frame %d), rapid %s"
			% [j1 + 1, m1.chain_frame, not _starts(&"jab_rapid").is_empty()])


func _case_jab_no_chain_outside_window() -> void:
	var m1 := base_moveset.get_move(&"jab_1")
	await _setup(0, -6)
	# Press only after jab 1 has ended: that's a fresh jab 1, not jab 2.
	await _play([[1, {"attack": true}], [m1.total_frames + 2, {}], [1, {"attack": true}], [30, {}]], 60)
	var late_ok := _first_index(&"jab_2") == -1 and _starts(&"jab_1").size() == 2
	await _setup(0, -6)
	# Holding the first press is not a second press.
	await _play([[40, {"attack": true}]], 40)
	var hold_ok := _first_index(&"jab_2") == -1
	_check("No jab 2 without a second press inside jab 1's window",
		late_ok and hold_ok,
		"late press -> jab 1 again %s, holding the first press chains %s" % [late_ok, not hold_ok])


func _case_rapid_loop() -> void:
	await _setup(0, -6)
	var release := 1 + 5 + 1 + 5 + 60  # sample index of the first released frame
	await _play([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [5, {}], [60, {"attack": true}], [80, {}]], 152)
	var rapid := _starts(&"jab_rapid")
	var during := rapid.filter(func(i): return i < release).size()
	var after := rapid.filter(func(i): return i >= release).size()
	var ended: bool = samples[-1].state == &"idle"
	# Melee's rapid jab has no finisher: it just stops when attack stops.
	var no_finisher := base_moveset.get_move(&"jab_rapid").end_slot == &"" and samples.all(func(x): return x.get("move", &"") != &"jab_rapid_end")
	_check("Rapid loop repeats while attack is held, stops with no finisher after release",
		during >= 6 and after <= 1 and no_finisher and ended,
		"%d loops while held, %d after release, no finisher %s, ends %s"
			% [during, after, no_finisher, samples[-1].state])


# --- Hit detection -----------------------------------------------------------------

func _case_jab_hits_once() -> void:
	await _setup(0, 1.2)
	await _play([[1, {"attack": true}], [30, {}]], 30)
	var h: Dictionary = hits[0] if hits.size() > 0 else {}
	var first_active: int = _data_active_frames(base_moveset.get_move(&"jab_1"))[0]
	_check("Jab 1 hits a dummy in range exactly once",
		hits.size() == 1 and h.target == dummy.fighter_id and h.move == &"jab_1"
			and h.move_frame == first_active and h.priority == 0 and not h.shielded
			and dummy.last_hit.get("move", &"") == &"jab_1",
		"%d hits %s" % [hits.size(), hits])


func _case_jab_out_of_range() -> void:
	await _setup(0, 2.6)
	await _play([[1, {"attack": true}], [30, {}]], 30)
	_check("Jab 1 never hits a dummy out of range", hits.is_empty(), "%d hits" % hits.size())


func _case_priority_and_groups() -> void:
	# Listed out of order on purpose: priority, not array order, decides.
	var boxes: Array[HitboxData] = [
		_hb(1, 0, 2, 6, Vector2(8, 10), 4.0),
		_hb(0, 0, 2, 6, Vector2(10, 10), 4.0),
		_hb(0, 1, 9, 10, Vector2(9, 10), 4.0),
	]
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _test_move(&"test_overlap", 20, boxes))
	await _play([[1, {"attack": true}], [25, {}]], 25)
	var ok: bool = hits.size() == 2 and hits[0].priority == 0 and hits[0].group == 0 and hits[0].move_frame == 2 \
		and hits[1].group == 1 and hits[1].move_frame == 9
	_check("Overlapping hitboxes: lowest priority wins, once per group",
		ok, "%d hits %s" % [hits.size(), hits])


func _case_intangible_not_hit() -> void:
	await _setup(0, 1.2)
	# Dummy spot dodges on tick 1 (intangible frames 2-15 = ticks 3-16); jab is out on ticks 6-8.
	await _play([[3, {}], [1, {"attack": true}], [30, {}]], 34, [[1, {"dodge": true, "y": -1.0}], [40, {}]])
	var dodging := true
	for i in range(5, 8):
		dodging = dodging and samples[i].dummy_state == &"spot_dodge" and samples[i].dummy_intangible \
			and not samples[i].active.is_empty()
	_check("Intangible target (spot dodge) is never hit", dodging and hits.is_empty(),
		"dodging through the active frames %s, %d hits" % [dodging, hits.size()])


func _case_shield_hit() -> void:
	await _setup(0, 1.2)
	await _play([[3, {}], [1, {"attack": true}], [30, {}]], 34, [[40, {"dodge": true}]])
	var h: Dictionary = hits[0] if hits.size() > 0 else {}
	var dmg := base_moveset.get_move(&"jab_1").hitboxes[0].damage
	var want := dummy.stats.shield_drain + dmg * world.rules.shield_damage_mult
	var drop := 0.0
	if hits.size() == 1:
		var i: int = h.tick - 1
		drop = samples[i - 1].dummy_shield - samples[i].dummy_shield
	_check("Shielding target takes shield damage instead of a hit, once",
		hits.size() == 1 and h.shielded and absf(drop - want) < 0.001 and dummy.last_hit.get("shielded", false),
		"%d hits, shielded %s, shield dropped %.3f on the hit frame (want %.3f)"
			% [hits.size(), h.get("shielded", false), drop, want])


func _case_mirrored_facing_left() -> void:
	await _setup(0, -1.2, -1, 1)
	await _play([[1, {"attack": true}], [30, {}]], 30)
	var left_hits := hits.size()
	await _setup(0, 1.2, -1, -1)
	await _play([[1, {"attack": true}], [30, {}]], 30)
	var behind_hits := hits.size()
	_check("Facing left mirrors hitboxes: hits on the left, not behind",
		left_hits == 1 and behind_hits == 0,
		"dummy on the left hit %d times, dummy behind hit %d times" % [left_hits, behind_hits])


func _case_move_motion() -> void:
	var m := _test_move(&"test_lunge", 20, [] as Array[HitboxData])
	var w := MoveMotion.new()
	w.start = 1
	w.end = 5
	w.velocity = Vector2(2.0, 0.0)
	m.motion = [w]
	var moved := []
	for f in [1, -1]:
		await _setup(0, -6 * f, f, -f)
		_with_slot(&"jab_1", m)
		await _play([[1, {"attack": true}], [20, {}]], 20)
		moved.append(samples[4].pos.x - 0.0)
	var want := 5 * 2.0 * Fighter.UNIT
	_check("Move motion window sets velocity, mirrored by facing",
		absf(moved[0] - want) < 0.01 and absf(moved[1] + want) < 0.01,
		"moved %+.2f m facing right, %+.2f m facing left (want %.2f)" % [moved[0], moved[1], want])


func _case_air_attack_landing_lag() -> void:
	await _setup(0, -6)
	# The brawler has no aerials yet: attack in the air does nothing.
	await _play([[1, {"jump": true}], [8, {}], [1, {"attack": true}], [40, {}]], 50)
	var no_aerial := samples.all(func(s): return s.state != &"air_attack" and s.state != &"attack")
	var m := _test_move(&"test_aerial", 60, [] as Array[HitboxData])
	m.usable_on_ground = false
	m.usable_in_air = true
	m.landing_lag = 7
	await _setup(0, -6)
	_with_slot(&"nair", m)
	await _play([[1, {"jump": true}], [8, {}], [1, {"attack": true}], [50, {}]], 60)
	var in_air := samples.any(func(s): return s.state == &"air_attack" and s.move == &"test_aerial")
	var lag := samples.filter(func(s): return s.state == &"landing").size()
	_check("Aerial plays in the air; landing during it uses the move's landing lag",
		no_aerial and in_air and lag == m.landing_lag,
		"no aerial without data %s, aerial played %s, landing lag %d (want %d)" % [no_aerial, in_air, lag, m.landing_lag])


func _case_determinism() -> void:
	var steps := [[1, {"attack": true}], [5, {}], [1, {"attack": true}], [5, {}], [40, {"attack": true}], [60, {}]]
	await _setup(0, 1.0)
	await _play(steps, 112)
	var first := hits.duplicate(true)
	await _setup(0, 1.0)
	await _play(steps, 112)
	var moves := {}
	for h in first:
		moves[h.move] = true
	_check("Same jab script twice: identical hits on identical frames",
		first.size() >= 5 and first == hits and moves.has(&"jab_1") and moves.has(&"jab_2")
			and moves.has(&"jab_rapid"),
		"%d hits then %d, moves %s" % [first.size(), hits.size(), moves.keys()])


# --- Damage %, knockback, hitstun ----------------------------------------------------

## A one-hitbox test move in the jab slot: hitbox out on frames 2-3, in front of the player.
func _hit_move(damage: float, angle: int, bkb: float, kbg: float, fixed := 0.0) -> MoveData:
	var h := _hb(0, 0, 2, 3, Vector2(10, 10), 4.0)
	h.damage = damage
	h.angle = angle
	h.base_knockback = bkb
	h.knockback_growth = kbg
	h.fixed_knockback = fixed
	return _test_move(&"test_hit", 30, [h] as Array[HitboxData])


func _near(a: float, b: float, eps := 0.001) -> bool:
	return absf(a - b) <= eps


func _case_knockback_formula() -> void:
	var r := world.rules
	# Hand-computed with the Melee formula, percent after damage:
	# ((p/10 + p*d/20) * 200/(w+100) * 1.4 + 18) * kbg/100 + bkb
	var a := Knockback.knockback(r, 50.0, 10.0, 100.0, 100.0, 10.0, 0.0)  # (5+25)*1*1.4+18 = 60, +10
	var heavy := Knockback.knockback(r, 50.0, 10.0, 140.0, 100.0, 10.0, 0.0)  # 30*200/240*1.4+18 = 53, +10
	var c := Knockback.knockback(r, 120.0, 14.0, 85.0, 110.0, 20.0, 0.0)  # 96*200/185*1.4+18 = 163.2973, *1.1, +20
	# Set knockback (jab 1): d = set value 20, p = 10: (1+10)*200/204*1.4+18
	var set_kb := Knockback.knockback(r, 2.0, 2.0, 104.0, 100.0, 0.0, 20.0)
	var set_hi := Knockback.knockback(r, 150.0, 2.0, 104.0, 100.0, 0.0, 20.0)
	var capped := Knockback.knockback(r, 9999.0, 50.0, 60.0, 200.0, 100.0, 0.0)
	_check("Knockback matches hand-computed Melee values (incl. set KB, weight, cap)",
		_near(a, 70.0) and _near(heavy, 63.0) and _near(c, 199.6270) and _near(set_kb, 33.0980)
			and _near(set_hi, set_kb) and heavy < a and _near(capped, r.knockback_cap),
		"%.4f (70), heavy %.4f (63), %.4f (199.6270), set %.4f (33.0980) at 150%% %.4f, cap %.1f"
			% [a, heavy, c, set_kb, set_hi, capped])


func _case_knockback_in_game() -> void:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(10, 45, 10, 100))
	dummy.percent = 40.5
	await _play([[1, {"attack": true}], [10, {}]], 11)
	# p = floor(40.5) + 10 = 50, w 104: (5 + 25) * 200/204 * 1.4 + 18 + 10
	var kb: float = dummy.last_hit.get("kb", 0.0)
	_check("In game: knockback uses the percent after the hit, weight from stats",
		_near(kb, 69.1765) and _near(dummy.percent, 50.5) and dummy.stats.weight == 104.0,
		"KB %.4f (want 69.1765), percent %.1f (want 50.5), weight %.0f" % [kb, dummy.percent, dummy.stats.weight])


func _case_hitstun_formula() -> void:
	var r := world.rules
	var ok := Knockback.hitstun(r, 70.0) == 28 and Knockback.hitstun(r, 33.098) == 13 \
		and Knockback.hitstun(r, 199.627) == 79 and Knockback.hitstun(r, 2.4) == 0
	_check("Hitstun = floor(KB * 0.4)", ok, "70 -> %d, 33.1 -> %d, 199.6 -> %d"
		% [Knockback.hitstun(r, 70.0), Knockback.hitstun(r, 33.098), Knockback.hitstun(r, 199.627)])


func _case_sakurai_angle() -> void:
	var r := world.rules
	var low := Knockback.launch_angle(r, 361, 20.0, true)
	var high := Knockback.launch_angle(r, 361, 40.0, true)
	var air := Knockback.launch_angle(r, 361, 20.0, false)
	var plain := Knockback.launch_angle(r, 80, 20.0, true)
	_check("Sakurai angle: 0 on the ground at low KB, 44 above 32.1, 45 in the air",
		low == 0.0 and high == 44.0 and air == 45.0 and plain == 80.0,
		"ground low %.0f, ground high %.0f, air %.0f, normal angle %.0f" % [low, high, air, plain])


func _case_jab_damage_and_no_tumble() -> void:
	await _setup(0, 1.2, 1, 1)  # dummy faces away; the hit turns it around
	await _play([[1, {"attack": true}], [40, {}]], 41)
	var m1 := base_moveset.get_move(&"jab_1")
	var kb: float = dummy.last_hit.get("kb", 0.0)
	var states := {}
	for s in samples:
		states[s.dummy_state] = true
	_check("Jab 1 at 0%: adds its damage, set-knockback launch, no tumble, faces the attacker",
		_near(dummy.percent, m1.hitboxes[0].damage) and _near(kb, 33.098) and not states.has(&"tumble")
			and states.has(&"hitstun") and dummy.facing == -1,
		"percent %.1f, KB %.3f, states %s, facing %d" % [dummy.percent, kb, states.keys(), dummy.facing])


func _case_hitstun_frames_in_game() -> void:
	# Low KB along the ground: the dummy stays grounded and slides in hitstun.
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(3, 0, 50, 0))
	await _play([[1, {"attack": true}], [60, {}]], 61)
	var want := Knockback.hitstun(world.rules, 50.0)
	var stun := samples.filter(func(s): return s.dummy_state == &"hitstun_ground" and s.dummy_frame >= 1).size()
	var grounded := samples.all(func(s): return absf(s.dummy_pos.y) < 0.05)
	var slid: float = samples[-1].dummy_pos.x - 1.2
	_check("Hitstun lasts floor(KB*0.4) frames; low KB along the ground slides, stays grounded",
		stun == want and grounded and slid > 0.5 and samples[-1].dummy_state == &"idle",
		"%d hitstun frames (want %d), grounded %s, slid %.2f m, then %s"
			% [stun, want, grounded, slid, samples[-1].dummy_state])


func _case_launch_decay() -> void:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(5, 90, 120, 0))
	await _play([[1, {"attack": true}], [40, {}]], 41)
	var speeds := []
	for s in samples:
		if s.dummy_hitlag == 0 and s.dummy_launch.length() > 0.0:
			speeds.append(s.dummy_launch.length())
	var want := 120.0 * world.rules.launch_speed
	# Set on the last hitlag frame, then moves at full speed and decays after each frame.
	var decay_ok := speeds.size() > 10 and _near(speeds[0], want, 0.0001)
	for i in range(1, 10):
		decay_ok = decay_ok and _near(speeds[i - 1] - speeds[i], world.rules.launch_decay, 0.0001)
	# Gravity runs on the fighter's own velocity, separately.
	var own_falls := false
	for s in samples:
		if s.dummy_hitlag == 0 and s.dummy_launch.length() > 0.0 and s.dummy_vel.y < 0.0:
			own_falls = true
	var top := 0.0
	for s in samples:
		top = maxf(top, s.dummy_pos.y)
	_check("Launch starts at KB*0.03 and decays 0.051 per frame, separate from gravity",
		decay_ok and own_falls and top > 1.0,
		"first %.3f (want %.3f), decay ok %s, own velocity falls %s, rose %.2f m"
			% [speeds[0] if speeds.size() > 0 else -1.0, want, decay_ok, own_falls, top])


func _launch_distance(percent: float, m: MoveData) -> float:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", m)
	dummy.percent = percent
	await _play([[1, {"attack": true}], [60, {}]], 61)
	var far := 0.0
	for s in samples:
		far = maxf(far, s.dummy_pos.x - 1.2)
	return far


func _case_percent_launches_farther() -> void:
	var m := _hit_move(8, 45, 20, 100)
	var at0 := await _launch_distance(0.0, m)
	var at80 := await _launch_distance(80.0, m)
	_check("Higher percent launches farther", at80 > at0 * 1.5 and at0 > 0.0,
		"0%%: %.2f m, 80%%: %.2f m" % [at0, at80])


func _case_tumble_threshold() -> void:
	var t := world.rules.tumble_threshold
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(1, 80, t - 0.1, 0))
	await _play([[1, {"attack": true}], [20, {}]], 21)
	var below: StringName = dummy.state
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(1, 80, t, 0))
	await _play([[1, {"attack": true}], [150, {}]], 151)
	var tumbled := samples.any(func(s): return s.dummy_state == &"tumble")
	var knocked := samples.any(func(s): return s.dummy_state == &"knockdown")
	var up: StringName = samples[-1].dummy_state
	_check("Tumble at KB >= threshold; landing from tumble = knockdown, then up",
		below == &"hitstun" and tumbled and knocked and up == &"idle",
		"KB %.1f -> %s, KB %.1f tumbled %s, knockdown %s, ends %s" % [t - 0.1, below, t, tumbled, knocked, up])


func _case_tumble_act_after_hitstun() -> void:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(5, 90, 150, 0))
	samples.clear()
	hits.clear()
	input.load_steps([[1, {"attack": true}]])
	dummy_input.load_steps([[4, {}], [1, {"jump": true}], [200, {}]])  # a press during hitlag/hitstun does nothing
	var still_ok := true
	var jumped_at := -1
	var pressed := false
	for i in 120:
		await physics_frame
		await process_frame
		if dummy.state == &"tumble" and dummy.hitstun_left > 0 and dummy.hitlag_frames == 0:
			still_ok = still_ok and dummy.vel.x == 0.0 and dummy.jumps_left == 1
		if dummy.state == &"tumble" and dummy.hitstun_left == 0 and dummy.state_frame > 0 and not pressed:
			dummy_input.load_steps([[1, {"jump": true}], [30, {}]])
			pressed = true
		elif pressed and jumped_at < 0 and dummy.state == &"airborne":
			jumped_at = i
	_check("Out of tumble after hitstun: a jump press double jumps",
		still_ok and pressed and jumped_at > 0 and dummy.jumps_left == 0,
		"no drift or jump during hitstun %s, jumped at %d, jumps left %d" % [still_ok, jumped_at, dummy.jumps_left])


func _case_blast_zone_ko_resets_percent() -> void:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(20, 45, 100, 100))
	dummy.percent = 900.0
	await _play([[1, {"attack": true}], [90, {}]], 91)
	var flew := samples.any(func(s): return s.dummy_percent > 900.0)
	var back := false
	for s in samples:
		if flew and s.dummy_percent == 0.0 and s.dummy_pos.distance_to(room.dummy_spawn) < 1.0:
			back = true
	_check("Dummy launched past the blast zone respawns at 0%", flew and back,
		"took the hit %s, respawned at 0%% near spawn %s" % [flew, back])


# --- Hitlag -----------------------------------------------------------------------------

func _case_hitlag_formula() -> void:
	var r := world.rules
	var got := [Knockback.hitlag(r, 2.0), Knockback.hitlag(r, 9.0), Knockback.hitlag(r, 13.0),
		Knockback.hitlag(r, 30.0), Knockback.hitlag(r, 60.0), Knockback.hitlag(r, 9.0, 1.5), Knockback.hitlag(r, 0.0)]
	_check("Hitlag = floor(floor(d/3 + 3) * electric), capped at 20, 0 without damage",
		got == [3, 6, 7, 13, 20, 9, 0], "d 2, 9, 13, 30, 60, 9 electric, 0 -> %s (want [3, 6, 7, 13, 20, 9, 0])" % [got])


func _case_hitlag_freezes_both() -> void:
	# A lunging move so the attacker is moving when the hit lands.
	var m := _hit_move(9, 45, 60, 0)
	var w := MoveMotion.new()
	w.start = 1
	w.end = 12
	w.velocity = Vector2(0.5, 0.0)
	m.motion = [w]
	await _setup(0, 1.2)
	_with_slot(&"jab_1", m)
	await _play([[1, {"attack": true}], [40, {}]], 41)
	var lag := Knockback.hitlag(world.rules, 9.0)
	var h: int = hits[0].tick - 1 if hits.size() > 0 else 0  # sample index of the hit
	var frozen := true
	for i in range(h + 1, h + 1 + lag):
		frozen = frozen and samples[i].pos == samples[h].pos and samples[i].dummy_pos == samples[h].dummy_pos \
			and samples[i].frame == samples[h].frame and samples[i].dummy_frame == samples[h].dummy_frame
	var resumed: Dictionary = samples[h + 1 + lag]
	var moved_on: bool = resumed.frame == samples[h].frame + 1 and resumed.pos.x > samples[h].pos.x \
		and resumed.dummy_pos.distance_to(samples[h].dummy_pos) > 0.0
	_check("Hitlag freezes attacker and target for its frames, then the move resumes on the next frame",
		hits.size() == 1 and frozen and moved_on,
		"hit on move frame %d, %d frozen frames, frozen %s, resumed on frame %d"
			% [samples[h].frame, lag, frozen, resumed.frame])


func _case_hitlag_on_shield() -> void:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(9, 45, 60, 0))
	await _play([[3, {}], [1, {"attack": true}], [30, {}]], 34, [[40, {"dodge": true}]])
	var lag := Knockback.hitlag(world.rules, 9.0)
	var h: int = hits[0].tick - 1 if hits.size() > 0 else 0
	var frozen := true
	for i in range(h + 1, h + 1 + lag):
		frozen = frozen and samples[i].frame == samples[h].frame and samples[i].dummy_shield == samples[h].dummy_shield
	var shielded: bool = hits.size() > 0 and hits[0].shielded
	_check("Shield hits apply hitlag to both, no damage or launch",
		hits.size() == 1 and shielded and frozen and samples[h + 1 + lag].frame == samples[h].frame + 1
			and dummy.percent == 0.0 and dummy.state == &"shield",
		"shielded %s, frozen %s for %d, percent %.1f, state %s" % [shielded, frozen, lag, dummy.percent, dummy.state])


func _case_press_during_hitlag_buffered() -> void:
	var m1 := base_moveset.get_move(&"jab_1")
	await _setup(0, 1.2)
	# Jab 1 hits on frame 3 (tick 3); hitlag freezes ticks 4-6. Tap attack on tick 5 only.
	await _play([[1, {"attack": true}], [3, {}], [1, {"attack": true}], [40, {}]], 45)
	var lag := Knockback.hitlag(world.rules, m1.hitboxes[0].damage)
	var j2 := _first_index(&"jab_2")
	_check("An attack tapped during hitlag still chains into jab 2 after it",
		hits.size() >= 1 and hits[0].tick == 3 and j2 == m1.chain_frame - 1 + lag,
		"jab 2 started at tick %d (want %d: chain frame %d + %d hitlag)" % [j2 + 1, m1.chain_frame + lag, m1.chain_frame, lag])


# --- DI -----------------------------------------------------------------------------------

func _case_di_formula() -> void:
	var r := world.rules
	var d := 0.70710678
	var ccw := Knockback.apply_di(r, 45.0, Vector2(-d, d))
	var cw := Knockback.apply_di(r, 45.0, Vector2(d, -d))
	var par := Knockback.apply_di(r, 45.0, Vector2(d, d))
	var none := Knockback.apply_di(r, 45.0, Vector2.ZERO)
	var half := Knockback.apply_di(r, 0.0, Vector2(0.0, 0.5))  # 0.5^2 * 18 = 4.5
	_check("DI: perpendicular stick turns the launch 18 deg either way, parallel or none = 0, scales with perp^2",
		_near(ccw, 63.0) and _near(cw, 27.0) and _near(par, 45.0) and _near(none, 45.0) and _near(half, 4.5),
		"45 -> %.2f / %.2f, parallel %.2f, none %.2f, half tilt %.2f" % [ccw, cw, par, none, half])


## Hits the dummy with a tumble launch along 0 deg (hit on tick 2) and returns
## the final launch angle. `dummy_steps` drive the dummy's stick.
func _di_launch(dummy_steps: Array) -> float:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(9, 0, 100, 0))
	await _play([[1, {"attack": true}], [30, {}]], 31, dummy_steps)
	return dummy.last_hit.get("launch_angle", -999.0)


func _case_di_in_game() -> void:
	var lag := Knockback.hitlag(world.rules, 9.0)
	var up := await _di_launch([[2, {}], [lag, {"y": 1.0}]])
	var down := await _di_launch([[2, {}], [lag, {"y": -1.0}]])
	var along := await _di_launch([[2, {}], [lag, {"x": 1.0}]])
	var none := await _di_launch([])
	_check("DI in game: the dummy's own stick turns its launch by 18 deg",
		_near(up, 18.0) and _near(down, -18.0) and _near(along, 0.0) and _near(none, 0.0)
			and dummy.last_hit.get("kb", 0.0) >= world.rules.tumble_threshold,
		"up %.1f, down %.1f, along %.1f, none %.1f" % [up, down, along, none])


func _case_di_reads_last_hitlag_frame() -> void:
	var lag := Knockback.hitlag(world.rules, 9.0)
	var early := await _di_launch([[2, {}], [lag - 1, {"y": 1.0}], [1, {}]])
	var last := await _di_launch([[2, {}], [lag - 1, {}], [1, {"y": 1.0}]])
	_check("DI uses the stick on the last hitlag frame only",
		_near(early, 0.0) and _near(last, 18.0),
		"stick up until the last frame %.1f, only on the last frame %.1f" % [early, last])


func _case_tick_order_by_id() -> void:
	# CombatWorld ticks fighters itself, in id order, then resolves hits.
	var order := []
	var a := func(_f, _t): order.append(fighter.fighter_id)
	var b := func(_f, _t): order.append(dummy.fighter_id)
	await _setup(0, 3)
	input.load_steps([[1, {"jump": true}]])
	dummy_input.load_steps([[1, {"jump": true}]])
	fighter.state_changed.connect(a)
	dummy.state_changed.connect(b)
	await _frames(1)
	fighter.state_changed.disconnect(a)
	dummy.state_changed.disconnect(b)
	_check("Fighters tick in fighter_id order, driven by the CombatWorld",
		order == [0, 1] and fighter.world_driven and dummy.world_driven,
		"order %s" % [order])


# --- Recorder: other fighters' start state -----------------------------------------

func _case_replay_restores_dummy() -> void:
	# Record a jab string against a dummy at 40%, then move the dummy away and
	# reset it: the replay must put it back and land the same hits.
	await _setup(0, 1.2)
	dummy.percent = 40.0
	# The respawn below starts the fighter airborne, so the first press is lost
	# on landing; the jab starts on the second press. The third and fourth
	# presses reach the rapid jab by A toggles (holding alone no longer does).
	var steps := [[1, {"attack": true}], [10, {}], [1, {"attack": true}], [10, {}], [1, {"attack": true}],
		[1, {}], [30, {"attack": true}], [28, {}]]
	var recorder := InputRecorder.new(input)
	fighter.input = recorder
	var at := fighter.global_position
	fighter.respawn(at)
	recorder.begin(at, fighter.facing, room.call("_snapshot_others"))
	await _play(steps, 82)
	recorder.recording = false
	var first := hits.duplicate(true)
	var first_end: Vector3 = dummy.global_position
	var first_pct := dummy.percent

	dummy.respawn(Vector3(-5, 0.05, 0))
	dummy.facing = 1
	var data: Dictionary = JSON.parse_string(JSON.stringify(recorder.to_dict()))
	var replay := ReplayInput.new(data)
	fighter.input = replay
	fighter.respawn(replay.start_position())
	fighter.facing = replay.start_facing()
	room.call("_restore_others", replay.start_others())
	var restored := absf(dummy.global_position.x - 1.2) < 0.01 and dummy.facing == -1 and dummy.percent == 40.0
	await _play([], 82)
	fighter.input = input
	var same := first.size() >= 3 and first == hits and dummy.global_position.distance_to(first_end) < 0.0001 		and dummy.percent == first_pct
	_check("Replay restores the dummy's start (position, facing, percent) and repeats the fight",
		restored and same,
		"restored %s, %d hits then %d, dummy ended %.0f%% both times %s" % [restored, first.size(), hits.size(), first_pct, same])


# --- Jab 3 and A toggles -------------------------------------------------------------
# Melee (NTSC): every press and release of attack after the press that starts
# jab 1 is a toggle. Toggles made in hitlag or idle continuable time are
# dropped. At jab 2's follow-up, 4 counted toggles = rapid jab, else jab 3.

## Moves started during the last _play, in order.
func _started() -> Array:
	var out := []
	for i in samples.size():
		var s: Dictionary = samples[i]
		if s.move != &"" and (i == 0 or s.instance != samples[i - 1].instance):
			out.append(s.move)
	return out


func _case_jab3_hitboxes() -> void:
	var m3 := base_moveset.get_move(&"jab_3")
	await _setup(0, -6)
	_with_slot(&"jab_1", m3)
	await _play([[1, {"attack": true}]], m3.total_frames + 5)
	var clean := []
	var late := []
	for s in samples:
		if s.move != &"jab_3" or s.active_damage.is_empty():
			continue
		if s.active_damage.all(func(d): return d == 8.0):
			clean.append(s.frame)
		elif s.active_damage.all(func(d): return d == 6.0):
			late.append(s.frame)
	var sakurai := m3.hitboxes.all(func(h): return h.angle == 361 and h.fixed_knockback == 0.0)
	_check("Jab 3: 31 frames, clean 8% on 5-8, late 6% on 9-11, angle 361, not set knockback",
		clean == [5, 6, 7, 8] and late == [9, 10, 11] and _count_move(&"jab_3") == 31 and sakurai,
		"clean %s, late %s, %d frames, all 361 and growth-based %s" % [clean, late, _count_move(&"jab_3"), sakurai])


func _case_jab3_knockback() -> void:
	var m3 := base_moveset.get_move(&"jab_3")
	await _setup(0, 1.2)
	_with_slot(&"jab_1", m3)
	await _play([[1, {"attack": true}], [20, {}]], 21)
	# Clean hit at 0%: p = 8, d = 8, w 104: (0.8 + 3.2) * 200/204 * 1.4 + 18 + BK 20 = 43.4902,
	# grounded and above 32.1, so the Sakurai angle resolves to 44.
	var h := dummy.last_hit
	_check("Jab 3 at 0% on the dummy: knockback from the formula, Sakurai angle 44 on the ground",
		_near(h.get("kb", 0.0), 43.4902) and _near(h.get("angle", -1.0), 44.0) and h.get("move_frame", 0) == 5
			and _near(dummy.percent, 8.0),
		"KB %.4f (want 43.4902), angle %.1f (want 44), frame %d, percent %.0f"
			% [h.get("kb", 0.0), h.get("angle", -1.0), h.get("move_frame", 0), dummy.percent])


func _case_mash_on_hit_gives_rapid() -> void:
	await _setup(0, 1.2)
	# Taps on ticks 1, 7, 13: jab 1 hits on tick 3 (hitlag 4-6), so no toggle is dropped.
	await _play([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [5, {}], [1, {"attack": true}], [60, {}]], 73)
	var got := _started()
	_check("Mashing three taps while hitting: jab 1, jab 2, rapid jab, no jab 3",
		got == [&"jab_1", &"jab_2", &"jab_rapid"] and hits.size() >= 2 and fighter.jab_toggles_dropped == 0,
		"moves %s, %d hits, toggles %d counted / %d dropped" % [got, hits.size(), fighter.jab_toggles, fighter.jab_toggles_dropped])


func _case_mash_whiff_gives_rapid() -> void:
	await _setup(0, -6)
	await _play([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [5, {}], [1, {"attack": true}], [60, {}]], 73)
	var got := _started()
	_check("Whiffing and mashing three taps: rapid jab",
		got == [&"jab_1", &"jab_2", &"jab_rapid"] and hits.is_empty(),
		"moves %s, toggles %d" % [got, fighter.jab_toggles])


func _case_idle_continuable_gives_jab3() -> void:
	var m1 := base_moveset.get_move(&"jab_1")
	await _setup(0, -6)
	# Press 2 on jab 1 frame 24, its last idle continuable frame: still jab 2.
	await _play([[1, {"attack": true}], [m1.chain_window_end - 2, {}], [1, {"attack": true}], [30, {}]], 50)
	var j1_idle: bool = samples[m1.total_frames].state == &"idle"
	var j2 := _first_index(&"jab_2")
	await _setup(0, -6)
	# Jab 2 runs ticks 9-27; tick 28 on is idle continuable. Press 3 on tick 29.
	await _play([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [21, {}], [1, {"attack": true}], [40, {}]], 69)
	var got := _started()
	var idle_before: bool = samples[27].state == &"idle" and samples[27].move == &""
	_check("Press after a jab's animation ends (idle continuable time): continues, and jab 2 gives jab 3",
		j1_idle and j2 == m1.chain_window_end - 1 and idle_before and samples[28].move == &"jab_3"
			and got == [&"jab_1", &"jab_2", &"jab_3"] and fighter.jab_toggles_dropped >= 1,
		"jab 1 idle after its animation %s, jab 2 from idle on frame %d; idle before press 3 %s, moves %s, dropped %d"
			% [j1_idle, j2 + 1, idle_before, got, fighter.jab_toggles_dropped])


func _case_toggle_in_hitlag_dropped() -> void:
	await _setup(0, 1.2)
	# Hold the first press until tick 3, release on tick 4: inside jab 1's hitlag (ticks 4-6).
	await _play([[3, {"attack": true}], [3, {}], [1, {"attack": true}], [5, {}], [1, {"attack": true}], [60, {}]], 73)
	var got := _started()
	_check("A release made during hitlag is dropped: the third press gives jab 3",
		got == [&"jab_1", &"jab_2", &"jab_3"] and fighter.jab_toggles_dropped == 1 and hits.size() >= 2,
		"moves %s, toggles %d counted / %d dropped, %d hits"
			% [got, fighter.jab_toggles, fighter.jab_toggles_dropped, hits.size()])


func _case_jab3_then_rapid() -> void:
	var m3 := base_moveset.get_move(&"jab_3")
	await _setup(0, -6)
	# Jab 3 from idle continuable time on tick 29, then press again on tick 32 (jab 3 frame 4).
	await _play([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [21, {}], [1, {"attack": true}],
		[2, {}], [1, {"attack": true}], [40, {}]], 72)
	var got := _started()
	var rapid := _first_index(&"jab_rapid")
	_check("Jab 3 -> rapid jab on a further press, at jab 3's earliest continuable frame",
		got == [&"jab_1", &"jab_2", &"jab_3", &"jab_rapid"] and rapid == 28 + m3.chain_frame - 1,
		"moves %s, rapid on jab 3 frame %d (want %d)" % [got, rapid - 28 + 1, m3.chain_frame])


func _case_hold_never_rapid() -> void:
	await _setup(0, 1.2)
	await _play([[90, {"attack": true}]], 90)
	var got := _started()
	await _setup(0, 1.2)
	# Holding the jab 2 press adds no toggles and requests nothing: the string ends at jab 2.
	await _play([[1, {"attack": true}], [5, {}], [70, {"attack": true}]], 76)
	var held_j2 := _started()
	_check("Holding attack never starts the rapid jab (from the first press or after jab 2)",
		got == [&"jab_1"] and held_j2 == [&"jab_1", &"jab_2"],
		"hold from the start %s, hold after jab 2 %s" % [got, held_j2])
