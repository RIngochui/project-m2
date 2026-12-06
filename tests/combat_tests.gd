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
## Every CombatWorld KO during the current _play: {tick, id, side, point}.
var kos_seen: Array = []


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
	world.fighter_ko.connect(func(f: Fighter, point: Vector3, side: StringName) -> void:
		kos_seen.append({"tick": world.tick - _t0, "id": f.fighter_id, "side": side, "point": point}))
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
	await _case_rapid_escapable()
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
	# Tech, missed tech, getups (milestone 7)
	await _case_tech_in_place()
	await _case_tech_rolls()
	await _case_tech_too_early()
	await _case_tech_lockout()
	await _case_missed_tech_bounce()
	await _case_getup_options()
	await _case_jab_reset()
	await _case_wall_tech()
	# Shield interactions (milestone 8)
	await _case_shield_stun_formula()
	await _case_shield_stun_and_pushback()
	await _case_shield_break_by_hit()
	await _case_shield_poke()
	# Grab, pummel, throws (milestone 9)
	await _case_grab_range()
	await _case_shield_grab()
	await _case_grab_intangible()
	await _case_air_regrab()
	await _case_grab_mash()
	await _case_pummel()
	await _case_throws()
	await _case_down_throw_combo()
	await _case_dummy_modes()
	# Ground moveset (milestone 10)
	await _case_ground_move_data()
	await _case_ftilt_angles()
	await _case_smash_window()
	await _case_smash_charge()
	await _case_dash_attack()
	await _case_cstick_ground()
	await _case_jumpsquat_usmash()
	# Aerials (milestone 11)
	await _case_aerial_data()
	await _case_aerial_selection()
	await _case_fair_sweetspot()
	await _case_dair_spike()
	await _case_meteor_cancel()
	await _case_back_hits_send_back()
	await _case_aerial_landing_lag()
	# Specials (milestone 12)
	await _case_up_special_ledge()
	await _case_up_special_angles()
	await _case_helpless()
	await _case_neutral_special()
	await _case_neutral_special_reverse()
	await _case_neutral_special_air()
	await _case_neutral_special_lands_and_continues()
	# Side and down specials (milestone 13)
	await _case_special_move_data()
	await _case_side_special_ground_hit()
	await _case_side_special_air_spike()
	await _case_side_special_whiff_helpless()
	await _case_side_special_once_per_airtime()
	await _case_side_special_off_edge()
	await _case_side_special_ledge()
	await _case_down_special_ground()
	await _case_down_special_air_landing()
	await _case_down_special_air_ends()
	# Blast-zone KO and respawn (milestone 14)
	await _case_ko_side_and_respawn()
	await _case_blast_lines()
	await _case_ko_deterministic()
	# Training room (milestone 15)
	await _case_frame_data_pure()
	await _case_combo_counter_pure()
	await _case_combo_in_game()
	await _case_training_readout()
	# Bounces off the floor, walls and ceilings (milestone 16)
	await _case_spike_bounces_off_floor()
	await _case_spike_teched_no_bounce()
	await _case_weak_spike_no_bounce()
	await _case_grounded_spike_bounces()
	await _case_wall_and_ceiling_bounce()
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
	kos_seen.clear()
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
			"dummy_move": dummy.current_move.id if dummy.is_attacking() else &"",
			"hitlag": fighter.hitlag_frames,
			"vel": fighter.vel,
			"dummy_kos": dummy.kos,
			"dummy_invincible": dummy.invincible_frames,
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
	# Knock the dummy off the bottom of the room: it should come back to its
	# spawn once the KO's respawn delay has run.
	dummy.global_position = Vector3(0, -20, 0)
	await _frames(2 + world.rules.respawn_delay)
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


## Playtest ("I kinda wobbled a grunt"): 26 rapid jab hits in a row, 51% to
## 80%, because the knockback (and hitstun) grew with percent. Melee's rapid
## jab isn't a true combo: set knockback, so the victim gets free frames
## between hits at any percent.
func _case_rapid_escapable() -> void:
	var free_gaps := []
	for pct in [20.0, 80.0, 150.0]:
		await _setup(0, 1.0)
		dummy.percent = pct
		input.load_steps([[1, {"attack": true}], [5, {}], [1, {"attack": true}], [5, {}], [60, {"attack": true}]])
		var last_hits := dummy.hits_taken
		var free := 0
		var gaps := []
		for i in 72:
			await _frames(1)
			if dummy.hits_taken != last_hits:
				if last_hits > 0 and dummy.last_hit.get("move") == &"jab_rapid":
					gaps.append(free)
				last_hits = dummy.hits_taken
				free = 0
			elif not dummy.is_stunned() and dummy.hitlag_frames == 0:
				free += 1
		input.load_steps([])
		free_gaps.append([pct, gaps])
	var ok := true
	for g in free_gaps:
		ok = ok and g[1].size() >= 2 and g[1].slice(1).all(func(x): return x >= 2)
	_check("Rapid jab is escapable at any %: free frames between hits (Melee: not a true combo)", ok,
		"free frames between hits by %%: %s" % [free_gaps])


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
	# Attack in the air plays the brawler's neutral air, never a ground move.
	await _play([[1, {"jump": true}], [8, {}], [1, {"attack": true}], [40, {}]], 50)
	var no_aerial := samples.any(func(s): return s.state == &"air_attack" and s.move == &"nair") 		and samples.all(func(s): return s.state != &"attack")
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
		"air attack is the neutral air %s, test aerial played %s, landing lag %d (want %d)" % [no_aerial, in_air, lag, m.landing_lag])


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
	await _play([[1, {"attack": true}], [259, {}]], 260)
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


# --- Tech, missed tech, getups (milestone 7) --------------------------------------------

## A copy of the brawler moveset with several slots replaced.
func _with_slots(slots: Dictionary) -> void:
	var ms: Moveset = base_moveset.duplicate()
	ms.moves = base_moveset.moves.duplicate()
	for k in slots:
		ms.moves[k] = slots[k]
	fighter.moveset = ms


func _first_dummy(states: Array) -> int:
	for i in samples.size():
		if samples[i].dummy_state in states:
			return i
	return -1


func _dummy_in(state: StringName) -> Array:
	return samples.filter(func(s): return s.dummy_state == state)


## True if the dummy is intangible exactly on frames start..end of `state`.
func _dummy_window_ok(state: StringName, start: int, end: int) -> bool:
	var ss := _dummy_in(state)
	if ss.is_empty():
		return false
	for s in ss:
		if s.dummy_intangible != (s.dummy_frame >= start and s.dummy_frame <= end):
			return false
	return true


## Hits the dummy (at 1.2 m) into tumble on tick 2. The default KB 80 at 40
## deg lands well inside its 32 hitstun frames, so a shield press before landing
## can only be a tech (after hitstun it would airdodge, as in Melee).
func _tumble_play(dummy_steps: Array, frames := 160, angle := 40, kb := 80.0) -> void:
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(1, angle, kb, 0))
	await _play([[1, {"attack": true}], [frames, {}]], frames, dummy_steps)


## Tick (1-based) the tumbled dummy touches the ground with no input.
func _landing_tick() -> int:
	await _tumble_play([])
	return _first_dummy([&"knockdown"]) + 1


func _press_at(tick: int, extra := {}, hold := {}, after := 150) -> Array:
	var press := {"dodge": true}
	press.merge(extra)
	return [[tick - 1, {}], [1, press], [after, hold]]


func _case_tech_in_place() -> void:
	var st := dummy.stats
	var land := await _landing_tick()
	await _tumble_play(_press_at(land - 5))
	var techs := _dummy_in(&"tech_in_place")
	var still := techs.all(func(s): return absf(s.dummy_pos.x - techs[0].dummy_pos.x) < 0.001)
	var after: StringName = samples[_first_dummy([&"tech_in_place"]) + st.tech_frames].dummy_state
	_check("Tech in place: shield press 5 frames before landing; 26 frames, intangible 1-20, no slide",
		techs.size() == st.tech_frames and _dummy_window_ok(&"tech_in_place", 1, st.tech_intangible_end)
			and still and after == &"idle" and _first_dummy([&"knockdown"]) == -1,
		"landed tick %d, %d tech frames (want %d), window ok %s, still %s, then %s"
			% [land, techs.size(), st.tech_frames, _dummy_window_ok(&"tech_in_place", 1, st.tech_intangible_end), still, after])


func _case_tech_rolls() -> void:
	var st := dummy.stats
	var land := await _landing_tick()
	var moved := []
	var ok := true
	for dir in [1.0, -1.0]:
		await _tumble_play(_press_at(land - 5, {"x": dir}, {"x": dir}))
		var rolls := _dummy_in(&"tech_roll")
		ok = ok and rolls.size() == st.tech_roll_frames and _dummy_window_ok(&"tech_roll", 1, st.tech_roll_intangible_end)
		moved.append(rolls[-1].dummy_pos.x - rolls[0].dummy_pos.x if rolls.size() > 0 else 0.0)
	var want := st.tech_roll_distance * Fighter.UNIT
	_check("Tech roll right / left: 40 frames, intangible 1-20, rolls its distance in the stick direction",
		ok and absf(moved[0] - want) < 0.05 and absf(moved[1] + want) < 0.05,
		"frames and windows ok %s, moved %+.2f / %+.2f m (want %.2f)" % [ok, moved[0], moved[1], want])


func _case_tech_too_early() -> void:
	var land := await _landing_tick()
	await _tumble_play(_press_at(land - 25))
	_check("Shield press outside the 20-frame window: no tech, knockdown",
		_first_dummy([&"tech_in_place", &"tech_roll"]) == -1 and _first_dummy([&"knockdown"]) >= 0,
		"pressed %d frames before landing" % 25)


func _case_tech_lockout() -> void:
	var land := await _landing_tick()
	# Mashing: the first press would cover the landing, the next ones close the window.
	var mash := []
	var t := 1
	for p in [land - 19, land - 14, land - 9, land - 4]:
		mash.append([p - t, {}])
		mash.append([1, {"dodge": true}])
		t = p + 1
	mash.append([150, {}])
	await _tumble_play(mash)
	var mashed := _first_dummy([&"tech_in_place", &"tech_roll"]) == -1
	# Two presses 25 frames apart: the second is inside the 40-frame lockout.
	await _tumble_play([[land - 31, {}], [1, {"dodge": true}], [24, {}], [1, {"dodge": true}], [150, {}]])
	var locked := _first_dummy([&"tech_in_place", &"tech_roll"]) == -1
	_check("Tech lockout: mashing, or a second press within 40 frames of the last, doesn't tech",
		mashed and locked, "mashing teched %s, press 25 frames after a press teched %s" % [not mashed, not locked])


## No-input missed tech; returns the sample index the dummy starts lying on.
func _lying_index() -> int:
	await _tumble_play([], 300, 90, 100.0)
	return _first_dummy([&"lying"])


func _case_missed_tech_bounce() -> void:
	var st := dummy.stats
	var lie := await _lying_index()
	var bounce := _dummy_in(&"knockdown")
	var lying := _dummy_in(&"lying")
	var getup := _first_dummy([&"getup"])
	_check("Missed tech: bounce for 26 frames, lie down, forced getup after the lying timer",
		bounce.size() == st.knockdown_frames and lying.size() == st.lying_max_frames and getup == lie + st.lying_max_frames
			and bounce.all(func(s): return not s.dummy_intangible),
		"bounce %d (want %d), lying %d (want %d), getup on sample %d" % [bounce.size(), st.knockdown_frames,
			lying.size(), st.lying_max_frames, getup])


func _case_getup_options() -> void:
	var st := dummy.stats
	var lie := await _lying_index()
	var at := lie + 3  # tick (1-based) two frames into lying
	# Stick up: stand.
	await _tumble_play([[at - 1, {}], [1, {"y": 1.0}], [100, {}]], 300, 90, 100.0)
	var stand := _dummy_in(&"getup").size() == st.getup_frames and _dummy_window_ok(&"getup", 1, st.getup_intangible_end)
	# Attack: getup attack from data.
	await _tumble_play([[at - 1, {}], [1, {"attack": true}], [100, {}]], 300, 90, 100.0)
	var ga := base_moveset.get_move(&"getup_attack")
	var atk := samples.filter(func(s): return s.dummy_move == &"getup_attack")
	var frames := {}
	for s in atk:
		frames[s.dummy_frame] = true  # hitlag repeats a frame when it hits the player
	var atk_ok := frames.size() == ga.total_frames
	for s in atk:
		atk_ok = atk_ok and s.dummy_intangible == (s.dummy_frame >= ga.intangible_start and s.dummy_frame <= ga.intangible_end)
	# Rolls: the dummy faces the attacker (left), so stick left = forward.
	var rolls := []
	for dir in [-1.0, 1.0]:
		await _tumble_play([[at - 1, {}], [1, {"x": dir}], [100, {}]], 300, 90, 100.0)
		var r := _dummy_in(&"getup_roll")
		var end_x: float = r[-1].dummy_pos.x - r[0].dummy_pos.x if r.size() > 0 else 0.0
		var win := st.getup_roll_forward_intangible_end if dir < 0.0 else st.getup_roll_back_intangible_end
		rolls.append(r.size() == st.getup_roll_frames and _dummy_window_ok(&"getup_roll", 1, win)
			and signf(end_x) == dir and absf(absf(end_x) - st.getup_roll_distance * Fighter.UNIT) < 0.05)
	_check("Getup options from lying: stand, getup attack, roll forward, roll back (frames, intangibility, distance)",
		stand and atk_ok and rolls == [true, true],
		"stand %s, getup attack %s (%d frames), roll forward %s, back %s" % [stand, atk_ok, frames.size(), rolls[0], rolls[1]])


func _case_jab_reset() -> void:
	var lie := await _lying_index()
	# Weak hit on the lying dummy (3%, KB under tumble): forced to stand up.
	await _setup(0, 1.2)
	_with_slots({&"jab_1": _hit_move(1, 90, 100, 0), &"ftilt": _hit_move(3, 361, 20, 0)})
	await _play([[1, {"attack": true}], [lie + 1, {}], [1, {"x": 0.5, "attack": true}], [60, {}]], lie + 40)
	var reset_hit := hits.size() == 2
	var forced := samples.slice(lie + 2).any(func(s): return s.dummy_state == &"getup")
	var no_hitstun := samples.slice(lie + 2).all(func(s): return s.dummy_state != &"hitstun_ground" and s.dummy_state != &"hitstun")
	_check("Jab reset: a weak hit on a lying fighter forces a getup", reset_hit and forced and no_hitstun,
		"hit while lying %s, forced getup %s, no hitstun %s" % [reset_hit, forced, no_hitstun])


func _case_wall_tech() -> void:
	var st := dummy.stats
	var results := []
	for pressed in [true, false]:
		await _setup(0, 6)
		dummy.respawn(Vector3(-12.5, 1.0, 0))
		dummy_input.load_steps([[1, {"dodge": true}] if pressed else [1, {}], [60, {}]])
		dummy.take_hit(100.0, 0.0, -1, 0)  # launched left into the pillar (right face at x = -14)
		samples.clear()
		for i in 50:
			await physics_frame
			await process_frame
			samples.append({"dummy_state": dummy.state, "dummy_frame": dummy.state_frame, "dummy_intangible": dummy.is_intangible()})
		results.append(_dummy_in(&"wall_tech"))
	var teched: Array = results[0]
	var ok := teched.size() == st.wall_tech_frames
	for s in teched:
		ok = ok and s.dummy_intangible == (s.dummy_frame >= 1 and s.dummy_frame <= st.wall_tech_intangible_end)
	_check("Wall tech: shield press before hitting a wall in hitstun; none without it",
		ok and results[1].is_empty(), "wall tech %d frames (want %d), window ok %s, without press %d"
			% [teched.size(), st.wall_tech_frames, ok, results[1].size()])


# --- Shield interactions (milestone 8) ------------------------------------------------------

func _case_shield_stun_formula() -> void:
	var r := world.rules
	var got := [Knockback.shield_stun(r, 2.0), Knockback.shield_stun(r, 9.0), Knockback.shield_stun(r, 13.0), Knockback.shield_stun(r, 20.0)]
	_check("Shieldstun = floor((d * 0.45 + 2) * 200/201)", got == [2, 6, 7, 10], "d 2, 9, 13, 20 -> %s (want [2, 6, 7, 10])" % [got])


## Distance a ground slide covers from speed v with this fighter's traction (traction, then move, per frame).
func _slide(v: float, st: FighterStats) -> float:
	var d := 0.0
	var speed := absf(v)
	while speed > 0.0:
		speed = move_toward(speed, 0.0, st.traction * (2.0 if speed > st.walk_max else 1.0))
		d += speed
	return d * Fighter.UNIT


func _case_shield_stun_and_pushback() -> void:
	var r := world.rules
	var st := dummy.stats
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(9, 45, 60, 0))
	var x0 := fighter.global_position.x
	await _play([[3, {}], [1, {"attack": true}], [60, {}]], 64, [[64, {"dodge": true}]])
	var stun := _dummy_in(&"shield_stun").filter(func(s): return s.dummy_frame >= 1).size()
	var last_stun := -1
	for i in samples.size():
		if samples[i].dummy_state == &"shield_stun":
			last_stun = i
	var back: StringName = samples[last_stun + 1].dummy_state if last_stun >= 0 else &""
	var push := minf((floorf(9.0) * r.shield_push_mult + r.shield_push_add) * r.shield_push_factor, r.shield_push_max)
	var dummy_moved: float = samples[-1].dummy_pos.x - 1.2
	var self_moved: float = samples[-1].pos.x - x0
	var want_dummy := _slide(push, st)
	var want_self := _slide(9.0 * r.attacker_push_mult + r.attacker_push_add, fighter.stats)
	_check("Shield hit: shieldstun from the formula, defender and attacker pushed apart",
		stun == Knockback.shield_stun(r, 9.0) and back == &"shield" and absf(dummy_moved - want_dummy) < 0.005
			and absf(self_moved + want_self) < 0.005,
		"stun %d (want %d), then %s, defender +%.3f m (want %.3f), attacker %+.3f m (want -%.3f)"
			% [stun, Knockback.shield_stun(r, 9.0), back, dummy_moved, want_dummy, self_moved, want_self])


func _case_shield_break_by_hit() -> void:
	var r := world.rules
	var st := dummy.stats
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(90, 45, 60, 0))
	dummy.percent = 100.0
	# Shield, then mash buttons through the stun: the dummy must not act.
	var mash := [[30, {"dodge": true}]]
	for i in 220:
		mash.append([1, {"jump": true, "attack": true}])
		mash.append([1, {}])
	await _play([[3, {}], [1, {"attack": true}], [520, {}]], 520, mash)
	var popped := _dummy_in(&"shield_break")
	var rose := 0.0
	for s in popped:
		rose = maxf(rose, s.dummy_pos.y)
	var dizzy := _dummy_in(&"dizzy")
	var want := maxi(int(r.shield_break_stun_base - 100.0), 0) + int(r.shield_break_stun_add)
	var end_i := _first_dummy([&"dizzy"]) + dizzy.size()
	var ended := end_i > 0 and end_i < samples.size()
	var health: float = samples[end_i].dummy_shield if ended else -1.0
	_check("A hit that empties the shield breaks it: pop up, dizzy (400 - %) + 90 frames, no actions, shield back to 30",
		popped.size() > 0 and rose > 0.5 and dizzy.size() == want and ended and samples[end_i].dummy_state != &"dizzy"
			and absf(health - st.shield_break_reset) < 0.001,
		"popped %.2f m, dizzy %d frames (want %d at 100%%), shield after %.1f (want %.0f)"
			% [rose, dizzy.size(), want, health, st.shield_break_reset])


func _case_shield_poke() -> void:
	# A hitbox at head height: blocked by a full shield, pokes the head over a nearly empty one.
	var poke := _hb(0, 0, 2, 3, Vector2(10, 14.5), 2.5)
	poke.damage = 4.0
	var m := _test_move(&"test_poke", 20, [poke] as Array[HitboxData])
	var shielded := []
	for wait in [3, 170]:
		await _setup(0, 1.2)
		_with_slot(&"jab_1", m)
		await _play([[wait, {}], [1, {"attack": true}], [20, {}]], wait + 21, [[wait + 30, {"dodge": true}]])
		shielded.append(hits.size() == 1 and hits[0].shielded)
	_check("Shield poke: the same high hitbox hits the full shield but pokes through a shrunken one",
		shielded == [true, false] and dummy.percent == 4.0,
		"full shield blocked %s, shrunken shield blocked %s, percent %.0f" % [shielded[0], shielded[1], dummy.percent])


# --- Grab, pummel, throws (milestone 9) --------------------------------------------------------

func _case_grab_range() -> void:
	var st := fighter.stats
	var s := st.body_scale  # grab reach and hold distance grow with the body
	await _setup(0, 1.2 * s)
	await _play([[1, {"grab": true}], [20, {}]], 21)
	var caught := dummy.state == &"grabbed" and fighter.state == &"grab_hold" and fighter.grabbed_target == dummy
	var held_x := absf(dummy.global_position.x - (fighter.global_position.x + fighter.facing * st.grab_hold_offset * s * Fighter.UNIT)) < 0.001
	var g := base_moveset.get_move(&"grab")
	var gi := _first_dummy([&"grabbed"])
	var catch_frame: int = samples[gi - 1].frame + 1 if gi > 0 else -1
	await _setup(0, 1.7 * s)
	await _play([[1, {"grab": true}], [40, {}]], 41)
	var missed := _first_dummy([&"grabbed"]) == -1 and _count_move(&"grab") == g.total_frames
	_check("Standing grab: catches a dummy in range on its grab frame, holds it in front; misses out of range",
		caught and held_x and catch_frame == g.hitboxes[0].start and missed,
		"caught %s on frame %d, held at offset %s, out of range missed and played %d frames %s"
			% [caught, catch_frame, held_x, g.total_frames, missed])


func _case_shield_grab() -> void:
	await _setup(0, 1.2)
	await _play([[6, {"dodge": true}], [1, {"dodge": true, "attack": true}], [20, {}]], 27)
	var from_shield: bool = samples[5].state == &"shield" and samples[6].move == &"grab"
	var caught := dummy.state == &"grabbed"
	await _setup(0, 1.2)
	await _play([[1, {"dodge": true, "attack": true}], [20, {}]], 21)
	var held_press: bool = samples[0].move == &"grab" and dummy.state == &"grabbed"
	_check("Shield grab: attack while shielding (or while pressing shield) grabs instead of jabbing",
		from_shield and caught and held_press,
		"grab out of shield %s and caught %s, shield + attack from idle grabs %s" % [from_shield, caught, held_press])


func _case_grab_intangible() -> void:
	await _setup(0, 1.2)
	# Spot dodge: intangible ticks 3-16; the grab box is out on ticks 7-8.
	await _play([[1, {"grab": true}], [30, {}]], 31, [[1, {"dodge": true, "y": -1.0}], [40, {}]])
	var dodged := _first_dummy([&"grabbed"]) == -1
	# Full hop on tick 1: airborne (but still in reach) when the grab box comes out.
	await _setup(0, 1.2)
	await _play([[1, {"grab": true}], [30, {}]], 31, [[12, {"jump": true}], [30, {}]])
	var air: bool = _first_dummy([&"grabbed"]) == -1 and samples[6].dummy_state == &"airborne"
	_check("Can't grab an intangible (spot dodging) or airborne target", dodged and air,
		"spot dodge grabbed %s, airborne grabbed %s" % [not dodged, not air])


## Playtest request: regrab a thrown / bounced enemy before it lands. A
## target in hitstun can be grabbed out of the air, once per airtime.
func _case_air_regrab() -> void:
	var best := {}
	for kb in [20.0, 30.0, 40.0]:
		await _setup(0, 1.1)
		dummy.take_hit(kb, 90.0, 1, 0, 0.0)
		await _play([[1, {"grab": true}], [30, {}]], 31)
		var grabbed := _first_dummy([&"grabbed"])
		if grabbed != -1:
			best = {"kb": kb, "frame": grabbed, "air": samples[grabbed - 1].dummy_state}
			break
	var caught: bool = not best.is_empty() and best.air in [&"hitstun", &"tumble"]
	var once := dummy._air_grabbed
	await _frames(1)
	# Already grabbed this airtime: not again until it lands.
	dummy.respawn(Vector3(1.1, 1.5, 0))
	dummy.take_hit(30.0, 90.0, 1, 0, 0.0)
	dummy._air_grabbed = true
	await _frames(2)
	var blocked := not dummy.can_be_grabbed() and not dummy.is_grounded()
	var landed := false
	for i in 120:
		await _frames(1)
		if dummy.is_grounded() and dummy.state != &"tumble":
			landed = true
			break
	await _frames(2)
	_check("Regrab: a target in hitstun is grabbed out of the air, once per airtime (resets on landing)",
		caught and once and blocked and landed and not dummy._air_grabbed,
		"caught %s (%s), flagged %s, second air grab blocked %s, reset on landing %s"
			% [caught, best, once, blocked, landed and not dummy._air_grabbed])


func _held_frames(percent: float, dummy_steps: Array) -> int:
	await _setup(0, 1.2)
	dummy.percent = percent
	await _play([[1, {"grab": true}], [300, {}]], 300, dummy_steps)
	return _dummy_in(&"grabbed").size()


func _case_grab_mash() -> void:
	var r := world.rules
	var plain := await _held_frames(0.0, [])
	var at50 := await _held_frames(50.0, [])
	var taps := [[8, {}]]
	for i in 5:
		taps.append([1, {"jump": true}])
		taps.append([1, {}])
	var mashed := await _held_frames(0.0, taps)
	var want := floori(r.grab_base_frames)
	var want50 := floori(r.grab_base_frames + r.grab_frames_per_percent * 50.0)
	_check("Grab hold lasts floor(76 + 1.6 * percent) frames; each mash input takes 6 off",
		plain == want and at50 == want50 and mashed == want - 5 * int(r.grab_mash_frames)
			and dummy.state != &"grabbed",
		"0%%: %d (want %d), 50%%: %d (want %d), 5 mashes: %d (want %d)"
			% [plain, want, at50, want50, mashed, want - 5 * int(r.grab_mash_frames)])


func _case_pummel() -> void:
	var pm := base_moveset.get_move(&"pummel")
	await _setup(0, 1.2)
	await _play([[1, {"grab": true}], [9, {}], [1, {"attack": true}], [40, {}]], 51)
	var froze := samples.any(func(s): return s.state == &"pummel" and s.hitlag > 0)
	var back: bool = samples.slice(_first_index(&"pummel")).any(func(s): return s.state == &"grab_hold")
	_check("Pummel: attack while holding adds its damage with hitlag, target stays held",
		_near(dummy.percent, pm.hitboxes[0].damage) and froze and back and dummy.state == &"grabbed",
		"percent %.0f (want %.0f), hitlag %s, back to holding %s, dummy %s"
			% [dummy.percent, pm.hitboxes[0].damage, froze, back, dummy.state])


func _throw(stick: Dictionary, percent: float) -> void:
	await _setup(0, 1.2)
	dummy.percent = percent
	await _play([[1, {"grab": true}], [8, {}], [1, stick], [80, {}]], 90)


func _case_throws() -> void:
	var r := world.rules
	var cases := [[&"fthrow", {"x": 1.0}], [&"bthrow", {"x": -1.0}], [&"uthrow", {"y": 1.0}], [&"dthrow", {"y": -1.0}]]
	var lines := PackedStringArray()
	var ok := true
	for c in cases:
		var m := base_moveset.get_move(c[0])
		await _throw(c[1], 50.0)
		var t := m.throw_hit
		var want_kb := Knockback.knockback(r, 50.0 + t.damage, t.damage, r.throw_weight, t.knockback_growth, t.base_knockback, t.fixed_knockback)
		var want_angle := Knockback.world_angle(Knockback.launch_angle(r, t.angle, want_kb, true), 1)
		var release := m.throw_release_frame
		if m.weight_scaled_speed:
			release = ceili(release * dummy.stats.weight / 100.0)
		var h := dummy.last_hit
		var good: bool = h.get("move", &"") == c[0] and _near(h.get("kb", 0.0), want_kb) \
			and _near(h.get("launch_angle", -1.0), want_angle) and h.get("move_frame", 0) == release \
			and _near(dummy.percent, 50.0 + t.damage)
		ok = ok and good
		lines.append("%s KB %.2f (want %.2f) angle %.0f (want %.0f) frame %d (want %d)"
			% [c[0], h.get("kb", 0.0), want_kb, h.get("launch_angle", -1.0), want_angle, h.get("move_frame", 0), release])
	# Melee throws ignore the victim's weight (treated as 100): forward throw at 50% is 87.714.
	var fthrow_kb := 87.714
	_check("Each throw launches with its data at 50% (weight 100, release frame, down throw scaled by weight)",
		ok and lines[0].begins_with("fthrow KB %.2f" % fthrow_kb), ", ".join(lines))


func _case_down_throw_combo() -> void:
	await _throw({"y": -1.0}, 0.0)
	var free := -1
	var started := _first_index(&"dthrow")
	for i in range(maxi(started, 0), samples.size()):
		if samples[i].state == &"idle":
			free = i
			break
	var s: Dictionary = samples[free] if free >= 0 else {}
	var stun: int = s.get("dummy_hitstun", 0)
	var dx: float = s.dummy_pos.x - s.pos.x if free >= 0 else 99.0
	var dy: float = s.dummy_pos.y if free >= 0 else 99.0
	_check("Down throw at 0%: thrower acts while the dummy is still in hitstun, close and not too high",
		free >= 0 and stun > 0 and absf(dx) < 3.0 and dy < 3.5 and dummy.last_hit.get("kb", 0.0) > 0.0,
		"KB %.1f at %.0f deg; thrower free with dummy %d hitstun frames left, %.2f m ahead, %.2f m up"
			% [dummy.last_hit.get("kb", 0.0), dummy.last_hit.get("launch_angle", 0.0), stun, dx, dy])


func _case_dummy_modes() -> void:
	# The test room's F5 dummy behaviours, driven through DummyInput.
	var di := DummyInput.new(dummy)
	dummy.input = di
	di.mode = DummyInput.Mode.TECH
	await _tumble_play([])
	var teched := _first_dummy([&"tech_in_place"]) >= 0 and _first_dummy([&"knockdown"]) == -1
	di.mode = DummyInput.Mode.SHIELD
	await _setup(0, 3)
	await _play([], 10)
	var shielding: bool = samples[-1].dummy_state == &"shield"
	dummy.input = dummy_input
	_check("Dummy modes: 'tech in place' techs its landing, 'hold shield' shields",
		teched and shielding, "teched %s, shielding %s" % [teched, shielding])


# --- Ground moveset (milestone 10) -----------------------------------------------------------

## Plays `slot` straight from the moveset with no input (on the ground, or high
## in the air). Returns {"active": {frame: highest damage}, "frames": move length}.
func _move_profile(slot: StringName, in_air: bool) -> Dictionary:
	var m := base_moveset.get_move(slot)
	await _setup(0, -6)
	if in_air:
		fighter.respawn(Vector3(0, 12, 0))
		fighter.facing = 1
		await _frames(1)
	fighter.start_move(m)
	await _play([], m.total_frames + 3)
	var active := {}
	var count := 1  # frame 1 ran inside start_move, before the first sample
	for s in samples:
		if s.move == m.id:
			count += 1
			if not s.active_damage.is_empty():
				active[s.frame] = s.active_damage.max()
	return {"active": active, "frames": count}


## [slot, first active frame, last active frame, highest damage, length,
##  extra frame to check, highest damage on that frame]: Melee Falcon (SmashWiki).
const GROUND_MOVES := [
	[&"ftilt", 9, 11, 11.0, 29, 9, 11.0], [&"ftilt_up", 9, 11, 12.0, 29, 9, 12.0],
	[&"ftilt_down", 9, 11, 11.0, 29, 9, 11.0], [&"utilt", 17, 21, 13.0, 39, 21, 13.0],
	[&"dtilt", 10, 15, 12.0, 35, 15, 12.0], [&"dash_attack", 7, 16, 10.0, 39, 10, 7.0],
	[&"fsmash", 18, 21, 20.0, 64, 18, 20.0], [&"fsmash_up", 18, 21, 21.0, 64, 18, 21.0],
	[&"fsmash_down", 18, 21, 19.0, 64, 18, 19.0], [&"usmash", 21, 28, 14.0, 54, 27, 13.0],
	[&"dsmash", 19, 32, 18.0, 49, 29, 16.0],
]
const AIR_MOVES := [
	[&"nair", 7, 29, 7.0, 44, 7, 6.0], [&"fair", 14, 30, 18.0, 39, 17, 6.0],
	[&"bair", 10, 17, 14.0, 35, 14, 8.0], [&"uair", 6, 13, 13.0, 33, 11, 12.0],
	[&"dair", 16, 20, 16.0, 44, 16, 16.0],
]


func _check_profiles(name: String, table: Array, in_air: bool) -> void:
	var bad := PackedStringArray()
	for row in table:
		var p := await _move_profile(row[0], in_air)
		var frames: Array = p.active.keys()
		frames.sort()
		var top := 0.0
		for f in frames:
			top = maxf(top, p.active[f])
		var ok: bool = not frames.is_empty() and frames[0] == row[1] and frames[-1] == row[2] \
			and top == row[3] and p.frames == row[4] and p.active.get(row[5], -1.0) == row[6]
		if not ok:
			bad.append("%s: active %s-%s top %.0f, %d frames, frame %d %.0f%%" % [row[0],
				frames[0] if frames.size() > 0 else -1, frames[-1] if frames.size() > 0 else -1, top, p.frames,
				row[5], p.active.get(row[5], -1.0)])
	_check(name, bad.is_empty(), "all match" if bad.is_empty() else "; ".join(bad))


func _case_ground_move_data() -> void:
	await _check_profiles("Ground moves play their Melee frames and damage (tilts, dash attack, smashes)",
		GROUND_MOVES, false)


func _started_from(steps: Array, frames := 40) -> Array:
	await _setup(0, -6)
	await _play(steps, frames)
	return _started()


func _case_ftilt_angles() -> void:
	var up := await _started_from([[1, {"x": 0.6, "y": 0.4, "attack": true}], [40, {}]])
	var mid := await _started_from([[1, {"x": 0.6, "attack": true}], [40, {}]])
	var down := await _started_from([[1, {"x": 0.6, "y": -0.4, "attack": true}], [40, {}]])
	var back := await _started_from([[1, {"x": -0.6, "attack": true}], [40, {}]])
	var turned := fighter.facing == -1
	var ut := await _started_from([[1, {"x": 0.2, "y": 0.6, "attack": true}], [40, {}]])
	var dt := await _started_from([[1, {"y": -0.6, "attack": true}], [40, {}]])
	_check("Tilts: angled forward tilt picks up / mid / down; back tilt turns around; up and down tilt",
		up == [&"ftilt_up"] and mid == [&"ftilt"] and down == [&"ftilt_down"] and back == [&"ftilt"] and turned
			and ut == [&"utilt"] and dt == [&"dtilt"],
		"up %s, mid %s, down %s, back %s (turned %s), up tilt %s, down tilt %s" % [up, mid, down, back, turned, ut, dt])


func _case_smash_window() -> void:
	var w := world.rules.smash_input_window
	var inside := await _started_from([[w - 1, {"x": 1.0}], [1, {"x": 1.0, "attack": true}], [70, {}]], 80)
	var late := await _started_from([[w, {"x": 1.0}], [1, {"x": 1.0, "attack": true}], [70, {}]], 80)
	var slow := await _started_from([[1, {"x": 0.3}], [1, {"x": 0.5}], [1, {"x": 0.7}], [1, {"x": 0.9, "attack": true}], [40, {}]])
	var up := await _started_from([[1, {"y": 1.0, "attack": true}], [60, {}]], 60)
	var down := await _started_from([[w - 1, {"y": -1.0}], [1, {"y": -1.0, "attack": true}], [60, {}]], 60)
	_check("Smash input: a flick within %d frames of the press smashes; later or slow = not a smash" % w,
		inside == [&"fsmash"] and late == [&"dash_attack"] and slow == [&"ftilt"] and up == [&"usmash"]
			and down == [&"dsmash"],
		"flick + A on its last window frame %s, one frame late %s, slow tilt %s, up %s, down %s"
			% [inside, late, slow, up, down])


func _case_smash_charge() -> void:
	var r := world.rules
	var m := base_moveset.get_move(&"fsmash")
	await _setup(0, 1.2)
	await _play([[1, {"x": 1.0, "attack": true}], [40, {}]], 41)
	var plain := dummy.percent
	await _setup(0, 1.2)
	await _play([[1, {"x": 1.0, "attack": true}], [100, {"attack": true}], [30, {}]], 131)
	var held := samples.filter(func(s): return s.move == &"fsmash" and s.frame == m.charge_frame).size()
	var want := 20.0 * r.smash_charge_mult
	_check("Smash charge: holding attack pauses at the charge frame up to 60 frames; full charge = x1.3671 damage",
		_near(plain, 20.0) and held == 1 + r.smash_charge_frames and _near(dummy.percent, want),
		"uncharged %.2f%%, %d frames on the charge frame (want %d), charged %.3f%% (want %.3f)"
			% [plain, held, 1 + r.smash_charge_frames, dummy.percent, want])


func _case_dash_attack() -> void:
	var run := await _started_from([[30, {"x": 1.0}], [1, {"x": 1.0, "attack": true}], [45, {}]], 76)
	var was_run: bool = samples[29].state == &"run"
	var i := _first_index(&"dash_attack")
	var slid: float = samples[i + 10].pos.x - samples[i].pos.x if i >= 0 else 0.0
	_check("Dash attack from a run, carrying the run's momentum", was_run and run == [&"dash_attack"] and slid > 0.5,
		"from %s: %s, slid %.2f m in 10 frames" % [samples[29].state, run, slid])


func _case_cstick_ground() -> void:
	var r := world.rules
	var fwd := await _started_from([[1, {"cx": 1.0}], [70, {}]], 70)
	var back := await _started_from([[1, {"cx": -1.0}], [70, {}]], 70)
	var turned := fighter.facing == -1
	var up := await _started_from([[1, {"cy": 1.0}], [60, {}]], 60)
	var down := await _started_from([[1, {"cy": -1.0}], [60, {}]], 60)
	var m := base_moveset.get_move(&"fsmash")
	await _started_from([[1, {"cx": 1.0}], [90, {}]], 90)
	var no_charge := samples.filter(func(s): return s.move == &"fsmash" and s.frame == m.charge_frame).size()
	await _started_from([[1, {"cx": 1.0, "attack": true}], [90, {"attack": true}]], 90)
	var charged := samples.filter(func(s): return s.move == &"fsmash" and s.frame == m.charge_frame).size()
	_check("C-stick on the ground: smash that way (back turns around); charges only while attack is held",
		fwd == [&"fsmash"] and back == [&"fsmash"] and turned and up == [&"usmash"] and down == [&"dsmash"]
			and no_charge == 1 and charged == 1 + r.smash_charge_frames,
		"forward %s, back %s (turned %s), up %s, down %s, frames on charge frame %d / held %d"
			% [fwd, back, turned, up, down, no_charge, charged])


func _case_jumpsquat_usmash() -> void:
	var got := await _started_from([[1, {"jump": true}], [1, {"attack": true}], [60, {}]], 60)
	var never_air := samples.all(func(s): return s.state != &"airborne")
	_check("Attack during jumpsquat = up smash (jump cancel)", got == [&"usmash"] and never_air,
		"moves %s, stayed grounded %s" % [got, never_air])


# --- Aerials (milestone 11) ---------------------------------------------------------------------

func _case_aerial_data() -> void:
	await _check_profiles("Aerials play their Melee frames and damage", AIR_MOVES, true)


func _case_aerial_selection() -> void:
	var got := []
	for stick in [{}, {"x": 1.0}, {"x": -1.0}, {"y": 1.0}, {"y": -1.0}, {"cx": 1.0}, {"cx": -1.0}, {"cy": 1.0}, {"cy": -1.0}]:
		var press: Dictionary = stick.duplicate()
		if not (press.has("cx") or press.has("cy")):
			press["attack"] = true
		var moves := await _started_from([[12, {"jump": true}], [1, press], [40, {}]], 53)
		got.append(moves[0] if moves.size() > 0 else &"-")
	_check("Aerial picked by stick (and C-stick) relative to facing",
		got == [&"nair", &"fair", &"bair", &"uair", &"dair", &"fair", &"bair", &"uair", &"dair"], "%s" % [got])


## Player and dummy both falling from the same height, dummy `dx` m ahead and `dy` m off.
## Melee meteor cancel (SmashWiki "Meteor smash"): hit in the air at 260-280,
## a jump from 8 frames after hitlag stops the launch; an early press locks
## jump cancels for 40 frames; a diagonal spike (290) can't be cancelled.
## Returns {cancelled, frame, vy}: hit with 6 frames of hitlag, then
## `presses` (frames after the hit) press jump.
func _meteor_try(angle: float, presses: Array) -> Dictionary:
	await _setup(0, -6)
	dummy.respawn(Vector3(3.0, 12.0, 0))
	await _frames(2)
	var steps := []
	var at := 0
	for p in presses:
		steps.append([p - 1 - at, {}])
		steps.append([1, {"jump": true}])
		at = p
	steps.append([120, {}])
	dummy_input.load_steps(steps)
	dummy.take_hit(120.0, angle, 1, 6, 0.0)
	var out := {"cancelled": false, "frame": -1, "vy": 0.0}
	for i in 60:
		await _frames(1)
		if not out.cancelled and dummy.state == &"airborne":
			out = {"cancelled": true, "frame": i + 1, "vy": dummy.vel.y + dummy.launch_vel.y}
	dummy_input.load_steps([])
	return out


func _case_meteor_cancel() -> void:
	var r := world.rules
	# Hitlag frames 1-6, free from 7; the window opens 8 free frames later.
	var open_at := 6 + r.meteor_cancel_delay + 1
	var ok := await _meteor_try(270.0, [open_at + 1])
	var early := await _meteor_try(270.0, [open_at - 4, open_at + 4])
	var late_ok := await _meteor_try(270.0, [open_at - 4, open_at - 4 + r.meteor_cancel_lockout + 2])
	var spike := await _meteor_try(290.0, [open_at + 1])
	var stats := fighter.stats
	_check("Meteor cancel: jump 8+ frames after hitlag stops a 270 launch; early press locks 40 frames; 290 spike can't",
		ok.cancelled and ok.vy > 0.0 and not early.cancelled and late_ok.cancelled and not spike.cancelled,
		"on time %s, early then retry %s, retry after lockout %s, 290 %s (double jump %.2f)"
			% [ok, early.cancelled, late_ok, spike.cancelled, stats.double_jump])


func _air_duel(dx: float, dy: float, percent: float, y := 10.0) -> void:
	await _setup(0, -6)
	fighter.respawn(Vector3(0, y, 0))
	fighter.facing = 1
	dummy.respawn(Vector3(dx, y + dy, 0))
	dummy.facing = -1
	dummy.percent = percent
	await _frames(1)


func _case_fair_sweetspot() -> void:
	var r := world.rules
	var m := base_moveset.get_move(&"fair")
	var clean: HitboxData = m.hitboxes[0]
	await _air_duel(0.9, 0.0, 50.0)
	fighter.start_move(m)
	await _play([], 30)
	var h1 := dummy.last_hit.duplicate()
	await _air_duel(0.9, 0.0, 50.0)
	fighter.start_move(m)
	dummy.intangible_frames = clean.end  # untouchable through the clean frames
	await _play([], 30)
	var h2 := dummy.last_hit.duplicate()
	var late: HitboxData = m.hitboxes.filter(func(h): return h.start > clean.end)[0]
	var kb1 := Knockback.knockback(r, 50.0 + clean.damage, clean.damage, dummy.stats.weight, clean.knockback_growth, clean.base_knockback, 0.0)
	var kb2 := Knockback.knockback(r, 50.0 + late.damage, late.damage, dummy.stats.weight, late.knockback_growth, late.base_knockback, 0.0)
	_check("Forward air: clean knee (frames 14-16, 18%, 32 deg, electric hitlag) far stronger than the late hit",
		h1.get("move_frame", 0) == 14 and _near(h1.get("kb", 0.0), kb1) and _near(h1.get("launch_angle", -1.0), 32.0)
			and h1.get("hitlag", 0) == Knockback.hitlag(r, 18.0, 1.5) and h2.get("move_frame", 0) == late.start
			and _near(h2.get("kb", 0.0), kb2) and kb1 > kb2 * 1.5,
		"clean frame %d KB %.2f (want %.2f) at %.0f deg, hitlag %d; late frame %d KB %.2f (want %.2f)"
			% [h1.get("move_frame", 0), h1.get("kb", 0.0), kb1, h1.get("launch_angle", -1.0), h1.get("hitlag", 0),
				h2.get("move_frame", 0), h2.get("kb", 0.0), kb2])


## Playtest: back air sent forward. Hitboxes behind the attacker
## (HitboxData.reverse) launch toward its back, and the victim still faces it.
func _case_back_hits_send_back() -> void:
	await _air_duel(-0.9, 0.0, 60.0)
	fighter.start_move(base_moveset.get_move(&"bair"))
	await _play([], 30)
	var bair_angle: float = dummy.last_hit.get("launch_angle", -1.0)
	var bair_left: bool = samples.any(func(s): return s.dummy_launch.x < -0.1)
	var faces := dummy.facing == 1
	await _setup(0, -0.8)
	dummy.percent = 60.0
	fighter.start_move(base_moveset.get_move(&"dsmash"))
	await _play([], 40)
	var ds_angle: float = dummy.last_hit.get("launch_angle", -1.0)
	await _setup(0, 0.8)
	dummy.percent = 60.0
	fighter.start_move(base_moveset.get_move(&"dsmash"))
	await _play([], 40)
	var ds_front: float = dummy.last_hit.get("launch_angle", -1.0)
	_check("Back air and down smash's back hit launch backward; the front hit still forward",
		bair_angle > 90.0 and bair_angle < 270.0 and bair_left and faces
			and ds_angle > 90.0 and ds_angle < 270.0 and (ds_front < 90.0 or ds_front > 270.0),
		"bair %.0f deg (moved left %s, faces attacker %s); dsmash back %.0f, front %.0f"
			% [bair_angle, bair_left, faces, ds_angle, ds_front])


func _case_dair_spike() -> void:
	await _air_duel(0.3, -1.0, 30.0)
	fighter.start_move(base_moveset.get_move(&"dair"))
	await _play([], 30)
	var down: bool = samples.any(func(s): return s.dummy_launch.y < 0.0)
	var angle: float = dummy.last_hit.get("launch_angle", 0.0)
	_check("Down air spikes an airborne dummy straight down", down and angle >= 260.0 and angle <= 300.0,
		"launched down %s at %.0f deg" % [down, angle])


func _case_aerial_landing_lag() -> void:
	var st := fighter.stats
	var m := base_moveset.get_move(&"fair")
	await _setup(0, -6)
	await _play([[1, {"jump": true}], [60, {}]], 60)
	var land := -1
	for i in samples.size():
		if samples[i].state == &"landing":
			land = i + 1  # tick
			break
	# Short-hop fair right away: lands mid-move -> the fair's landing lag.
	await _setup(0, -6)
	await _play([[1, {"jump": true}], [4, {}], [1, {"x": 1.0, "attack": true}], [60, {}]], 70)
	var lag_full := samples.filter(func(s): return s.state == &"landing").size()
	var frame_full: int = 0
	for i in range(1, samples.size()):
		if samples[i].state == &"landing" and samples[i - 1].move == &"fair":
			frame_full = samples[i - 1].frame + 1
	# Fair 3 frames before landing: lands in the opening autocancel -> normal landing lag.
	await _setup(0, -6)
	await _play([[1, {"jump": true}], [land - 5, {}], [1, {"x": 1.0, "attack": true}], [40, {}]], land + 40)
	var lag_ac := samples.filter(func(s): return s.state == &"landing").size()
	_check("Aerial landing lag: short-hop fair lands with its (L-cancel-halved) lag, autocancel = normal lag",
		lag_full == m.landing_lag and frame_full > m.autocancel_before and frame_full < m.autocancel_from
			and lag_ac == st.landing_lag,
		"short hop landed tick %d; fair landed on frame %d with %d lag (want %d); autocancelled %d (want %d)"
			% [land, frame_full, lag_full, m.landing_lag, lag_ac, st.landing_lag])


# --- Specials (milestone 12) ----------------------------------------------------------------

func _case_up_special_ledge() -> void:
	await _setup(0, -6)
	fighter.respawn(Vector3(8.6, -5.0, 0))
	fighter.facing = -1
	await _play([[1, {"special": true, "y": 1.0}], [100, {"y": 1.0}]], 100)
	var used: bool = samples[0].move == &"special_up"
	var grabbed := samples.any(func(s): return s.state == &"ledge_hang")
	_check("Up special from below the stage reaches and grabs the ledge", used and grabbed,
		"started %s, grabbed the ledge %s (lowest %.2f m)" % [samples[0].move, grabbed,
			samples.map(func(s): return s.pos.y).min()])


func _travel_angle(stick: Vector2) -> float:
	var m := base_moveset.get_move(&"special_up")
	await _setup(0, -6)
	fighter.respawn(Vector3(0, 8, 0))
	fighter.facing = 1
	await _frames(1)
	await _play([[1, {"special": true, "y": 1.0}], [99, {"x": stick.x, "y": stick.y}]], 100)
	var t := samples.filter(func(s): return s.move == &"special_up" and s.frame >= m.travel_start and s.frame <= m.travel_end)
	if t.size() < 2:
		return 999.0
	var d: Vector3 = t[-1].pos - t[0].pos
	return rad_to_deg(atan2(d.y, d.x))


func _case_up_special_angles() -> void:
	var got := []
	var want := [90.0, 0.0, 45.0, 180.0, 90.0]
	var ok := true
	var sticks := [Vector2(0, 1), Vector2(1, 0), Vector2(0.7071, 0.7071), Vector2(-1, 0), Vector2.ZERO]
	for i in sticks.size():
		var a := await _travel_angle(sticks[i])
		got.append(snappedf(a, 0.1))
		ok = ok and absf(angle_difference(deg_to_rad(a), deg_to_rad(want[i]))) < deg_to_rad(1.0)
	_check("Up special travels in the stick direction at the end of startup (neutral = up)", ok,
		"up / right / diagonal / left / neutral -> %s deg" % [got])


func _case_helpless() -> void:
	var m := base_moveset.get_move(&"special_up")
	await _setup(0, -6)
	fighter.respawn(Vector3(0, 9, 0))  # clear of the top platform (5.4 m) during startup
	await _frames(1)
	var mash := [[1, {"special": true, "y": 1.0}], [m.total_frames + 1, {"y": 1.0}]]
	for i in 120:
		mash.append([1, {"jump": true, "attack": true, "special": true, "dodge": true}])
		mash.append([1, {}])
	await _play(mash, 300)
	var first := -1
	for i in samples.size():
		if samples[i].state == &"helpless":
			first = i
			break
	var stayed := true
	var landed_at := -1
	for i in range(maxi(first, 0), samples.size()):
		if samples[i].state != &"helpless":
			landed_at = i
			break
	stayed = first >= 0 and landed_at > first and samples[landed_at].state == &"landing"
	var lag := samples.filter(func(s): return s.state == &"landing").size()
	# Helpless near a ledge still grabs it.
	await _setup(0, -6)
	fighter.respawn(Vector3(8.5, -0.9, 0))
	fighter.facing = -1
	fighter.change_state(&"helpless")
	await _play([], 20)
	var ledge := samples.any(func(s): return s.state == &"ledge_hang")
	_check("Helpless after the up special: no actions until landing, its landing lag, can grab a ledge",
		stayed and lag == m.helpless_landing_lag and ledge,
		"helpless until landing %s, landing lag %d (want %d), grabs ledge %s" % [stayed, lag, m.helpless_landing_lag, ledge])


func _case_neutral_special() -> void:
	var r := world.rules
	var m := base_moveset.get_move(&"special_neutral")
	var h0: HitboxData = m.hitboxes[0]
	await _setup(0, 1.4)
	await _play([[1, {"special": true}], [m.total_frames + 5, {}]], m.total_frames + 6)
	var h := dummy.last_hit
	var kb := Knockback.knockback(r, h0.damage, h0.damage, dummy.stats.weight, h0.knockback_growth, h0.base_knockback, 0.0)
	_check("Neutral special: hits on frame 52 with its data (27%, 361, BK 30, KBG 102)",
		hits.size() == 1 and h.get("move", &"") == &"special_neutral" and h.get("move_frame", 0) == 52
			and _near(dummy.percent, h0.damage) and _near(h.get("kb", 0.0), kb),
		"%d hits, %s frame %d, percent %.0f, KB %.2f (want %.2f)" % [hits.size(), h.get("move", &""),
			h.get("move_frame", 0), dummy.percent, h.get("kb", 0.0), kb])


func _case_neutral_special_reverse() -> void:
	await _setup(0, -1.4, 1, 1)
	await _play([[1, {"special": true}], [3, {}], [1, {"x": -1.0}], [100, {}]], 105)
	var flipped := fighter.facing == -1
	var hit: bool = hits.size() == 1 and hits[0].move == &"special_neutral"
	await _setup(0, -1.4, 1, 1)
	await _play([[1, {"special": true}], [30, {}], [1, {"x": -1.0}], [80, {}]], 112)
	var late := fighter.facing == 1 and hits.is_empty()
	_check("Neutral special turns around on an early back input (and hits behind); a late one doesn't",
		flipped and hit and late, "flipped %s and hit behind %s, late input ignored %s" % [flipped, hit, late])


func _case_neutral_special_air() -> void:
	var ground := base_moveset.get_move(&"special_neutral")
	var air := base_moveset.get_move(&"special_neutral_air")
	var got := await _started_from([[12, {"jump": true}], [1, {"special": true}], [40, {}]], 53)
	_check("Neutral special in the air uses its own data (BK 40, bigger hitboxes)",
		got == [&"special_neutral_air"] and air.hitboxes[0].base_knockback == 40.0
			and ground.hitboxes[0].base_knockback == 30.0 and air.hitboxes[0].radius > ground.hitboxes[0].radius,
		"moves %s, BK air %.0f / ground %.0f" % [got, air.hitboxes[0].base_knockback, ground.hitboxes[0].base_knockback])


## Playtest: landing during the aerial neutral special cancelled it. It now
## carries on as the ground version from the same frame (Melee specials).
func _case_neutral_special_lands_and_continues() -> void:
	await _setup(0, 1.6)
	await _play([[1, {"jump": true}], [6, {}], [1, {"special": true}], [90, {}]], 98)
	var air := -1
	var ground := -1
	var landing := false
	var frames_ok := true
	for i in samples.size():
		var s: Dictionary = samples[i]
		if s.move == &"special_neutral_air" and air == -1:
			air = i
		if s.move == &"special_neutral" and ground == -1:
			ground = i
			frames_ok = s.frame == samples[i - 1].frame + 1
		if air != -1 and s.state == &"landing":
			landing = true
	var hit: bool = hits.size() == 1 and hits[0].move == &"special_neutral" and hits[0].move_frame == 52
	_check("Aerial neutral special that lands carries on as the ground one (same frame count, still hits, no landing lag)",
		air != -1 and ground > air and frames_ok and not landing and hit,
		"air from %d, ground from %d (frame continues %s), landing lag %s, hits %s"
			% [air, ground, frames_ok, landing, hits.map(func(h): return [h.move, h.move_frame])])


# --- Side and down specials (milestone 13) -------------------------------------------------
# Melee Falcon's side and down specials (SmashWiki "Captain Falcon (SSBM)/Side
# special" and "/Down special" hitbox tables), under original move ids.

## [slot, first active, last active, highest damage, length, frame, damage on it].
const SPECIAL_GROUND := [
	[&"special_side", 15, 33, 7.0, 79, 20, 7.0], [&"special_down", 14, 32, 15.0, 69, 20, 12.0],
]
const SPECIAL_AIR := [
	[&"special_side_air", 18, 33, 7.0, 79, 25, 7.0], [&"special_down_air", 15, 29, 15.0, 58, 27, 11.0],
]


func _case_special_move_data() -> void:
	await _check_profiles("Side and down specials on the ground play their Melee frames and damage",
		SPECIAL_GROUND, false)
	await _check_profiles("Side and down specials in the air play their Melee frames and damage", SPECIAL_AIR, true)


func _case_side_special_ground_hit() -> void:
	var r := world.rules
	var m := base_moveset.get_move(&"special_side")
	var h0: HitboxData = m.hitboxes[0]
	await _setup(0, 2.0)
	await _play([[1, {"special": true, "x": 1.0}], [90, {}]], 90)
	var h := dummy.last_hit
	var kb := Knockback.knockback(r, h0.damage, h0.damage, dummy.stats.weight, h0.knockback_growth, h0.base_knockback, 0.0)
	var frame: int = h.get("move_frame", 0)
	var up: bool = samples.any(func(s): return s.dummy_launch.y > 0.0 and absf(s.dummy_launch.x) < 0.01)
	var grounded := samples.all(func(s): return not (s.state in Fighter.AIR_STATES))
	var started := _started()
	_check("Ground side special: the lunge hits (7%, 90 deg, BK 78, KBG 80), launches straight up, then its hit ending",
		hits.size() == 1 and h.get("move", &"") == &"special_side" and frame >= 15 and frame <= 33
			and _near(dummy.percent, 7.0) and _near(h.get("kb", 0.0), kb) and _near(h.get("launch_angle", 0.0), 90.0)
			and up and started == [&"special_side", &"special_side_hit"] and grounded and samples[-1].state == &"idle",
		"%d hits on frame %d, %.0f%%, KB %.2f (want %.2f), angle %.1f, launched up %s, moves %s, stayed grounded %s, ended %s"
			% [hits.size(), frame, dummy.percent, h.get("kb", 0.0), kb, h.get("launch_angle", 0.0), up, started,
				grounded, samples[-1].state])


func _case_side_special_air_spike() -> void:
	await _air_duel(1.6, 0.0, 20.0, 16.0)  # high enough not to land during the hit ending
	await _play([[1, {"special": true, "x": 1.0}], [120, {}]], 120)
	var h := dummy.last_hit
	var down: bool = samples.any(func(s): return s.dummy_launch.y < 0.0)
	var started := _started()
	var i := _first_index(&"special_side_hit_air")
	var halted: bool = i >= 0 and samples[i].vel.x == 0.0
	var helpless := samples.any(func(s): return s.state == &"helpless")
	_check("Air side special spikes (270 deg), halts on hit, then helpless anyway",
		h.get("move", &"") == &"special_side_air" and _near(h.get("launch_angle", 0.0), 270.0) and down
			and _near(dummy.percent, 27.0) and started == [&"special_side_air", &"special_side_hit_air"] and halted
			and helpless,
		"move %s at %.1f deg, launched down %s, %.0f%%, moves %s, halted %s, helpless %s"
			% [h.get("move", &""), h.get("launch_angle", 0.0), down, dummy.percent, started, halted, helpless])


func _case_side_special_whiff_helpless() -> void:
	var m := base_moveset.get_move(&"special_side_air")
	await _setup(0, -6)
	fighter.respawn(Vector3(0, 12, 0))
	fighter.facing = 1
	await _frames(1)
	var steps := [[1, {"special": true, "x": 1.0}], [m.total_frames, {}]]
	for i in 100:
		steps.append([1, {"jump": true, "attack": true, "special": true, "dodge": true}])
		steps.append([1, {}])
	await _play(steps, 260)
	var first := -1
	for i in samples.size():
		if samples[i].state == &"helpless":
			first = i
			break
	var whole_move: bool = first > 0 and samples[first - 1].move == m.id and samples[first - 1].frame == m.total_frames
	var landed_at := -1
	for i in range(maxi(first, 0), samples.size()):
		if samples[i].state != &"helpless":
			landed_at = i
			break
	var stayed: bool = first >= 0 and landed_at > first and samples[landed_at].state == &"landing"
	var lag := samples.filter(func(s): return s.state == &"landing").size()
	_check("Whiffed air side special: whole move, then helpless (no actions) until landing with its landing lag",
		hits.is_empty() and whole_move and stayed and lag == m.helpless_landing_lag,
		"no hit %s, played all %d frames %s, helpless until landing %s, landing lag %d (want %d)"
			% [hits.is_empty(), m.total_frames, whole_move, stayed, lag, m.helpless_landing_lag])


func _case_side_special_once_per_airtime() -> void:
	await _setup(0, -6)
	fighter.respawn(Vector3(0, 12, 0))
	fighter.facing = 1
	await _frames(1)
	await _play([[1, {"special": true, "x": 1.0}], [10, {}]], 11)
	var first := _started()
	# Stand-in for anything that ends the move early in the air.
	fighter.change_state(&"airborne")
	await _play([[1, {"special": true, "x": 1.0}], [10, {}]], 11)
	var again := _started()
	var used := fighter.air_move_used(&"special_side_air")
	fighter.take_hit(10.0, 90.0, -1, 0)
	var hit_resets := not fighter.air_move_used(&"special_side_air")
	fighter.change_state(&"airborne")
	fighter.start_move(base_moveset.get_move(&"special_side_air"))
	fighter.change_state(&"airborne")
	await _play([[150, {}]], 150)  # fall and land
	var landed := not fighter.air_move_used(&"special_side_air") and fighter.is_grounded()
	await _play([[1, {"jump": true}], [6, {}], [1, {"special": true, "x": 1.0}], [10, {}]], 18)
	var after_landing := _started()
	_check("Air side special once per airtime: reset by landing and by getting hit",
		first == [&"special_side_air"] and again.is_empty() and used and hit_resets and landed
			and after_landing == [&"special_side_air"],
		"first %s, second in the same airtime %s, flag after a hit cleared %s, after landing %s -> %s"
			% [first, again, hit_resets, landed, after_landing])


## Air side special toward the stage from off-stage, under the ledge: grabs it.
func _case_side_special_ledge() -> void:
	await _setup(0, -6)
	fighter.respawn(Vector3(11.0, -0.4, 0))
	fighter.facing = -1
	await _frames(1)
	await _play([[1, {"special": true, "x": -1.0}], [80, {}]], 80)
	var used: bool = samples[0].move == &"special_side_air"
	var at := -1
	for i in samples.size():
		if samples[i].state == &"ledge_hang":
			at = i
			break
	var during: bool = at > 0 and samples[at - 1].move == &"special_side_air" and samples[at - 1].state == &"air_attack"
	_check("Air side special grabs the ledge mid-move (play around the pit)", used and during,
		"started %s, grabbed at sample %d, from %s (lowest %.2f m)" % [samples[0].move, at,
			samples[at - 1].move if at > 0 else &"-", samples.map(func(s): return s.pos.y).min()])


func _case_side_special_off_edge() -> void:
	await _setup(6.5, -6)
	await _play([[1, {"special": true, "x": 1.0}], [40, {}]], 40)
	var i := -1
	for k in samples.size():
		if samples[k].state in Fighter.AIR_STATES:
			i = k
			break
	_check("Ground side special lunging off the edge goes helpless (Melee)",
		i > 0 and samples[i].state == &"helpless" and samples[i - 1].move == &"special_side",
		"left the ground at sample %d into %s" % [i, samples[i].state if i >= 0 else &"-"])


func _case_down_special_ground() -> void:
	var r := world.rules
	var m := base_moveset.get_move(&"special_down")
	await _setup(-3, -6)
	await _play([[1, {"special": true, "y": -1.0}], [m.total_frames + 5, {}]], m.total_frames + 5)
	var started := _started()
	var moved: float = samples[-1].pos.x - (-3.0)
	var grounded := samples.all(func(s): return not (s.state in Fighter.AIR_STATES))
	var at14: float = samples[13].pos.x - samples[12].pos.x
	await _setup(0, 1.5)
	await _play([[1, {"special": true, "y": -1.0}], [40, {}]], 40)
	var h := dummy.last_hit
	var clean: HitboxData = m.hitboxes[0]
	var kb := Knockback.knockback(r, clean.damage, clean.damage, dummy.stats.weight, clean.knockback_growth,
		clean.base_knockback, 0.0)
	_check("Ground down special slides forward along the ground; the clean kick (frames 14-16) does 15%",
		started == [&"special_down"] and moved > 4.0 and moved < 9.0 and grounded and at14 > 0.25
			and h.get("move_frame", 0) >= 14 and h.get("move_frame", 0) <= 16 and _near(dummy.percent, 15.0)
			and _near(h.get("kb", 0.0), kb),
		"moves %s, slid %.2f m, grounded %s, speed on frame 14 %.2f m/frame; hit on frame %d for %.0f%%, KB %.2f (want %.2f)"
			% [started, moved, grounded, at14, h.get("move_frame", 0), dummy.percent, h.get("kb", 0.0), kb])


func _case_down_special_air_landing() -> void:
	var air := base_moveset.get_move(&"special_down_air")
	var land := base_moveset.get_move(&"special_down_land")
	await _setup(0, -6)
	fighter.respawn(Vector3(0, 4.0, 0))
	fighter.facing = 1
	await _frames(1)
	await _play([[1, {"special": true, "y": -1.0}], [120, {}]], 120)
	var dive := samples.filter(func(s): return s.move == air.id and s.frame >= 15 and s.frame <= 25)
	var angle := 0.0
	if dive.size() >= 2:
		var d: Vector3 = dive[-1].pos - dive[0].pos
		angle = rad_to_deg(atan2(d.y, d.x))
	var lands := samples.filter(func(s): return s.move == land.id)
	var active := lands.filter(func(s): return not s.active.is_empty()).map(func(s): return s.frame)
	var last_air: int = samples.filter(func(s): return s.move == air.id).map(func(s): return s.frame).max()
	var i := _first_index(land.id)
	var then_idle: bool = i >= 0 and i + lands.size() < samples.size() and samples[i + lands.size()].state == &"idle"
	_check("Air down special dives diagonally down-forward, then lands into its landing lag (45, hitbox frames 1-2)",
		dive.size() == 11 and angle < -30.0 and angle > -60.0 and last_air < air.total_frames
			and lands.size() == land.total_frames and active == [1, 2] and then_idle,
		"dive angle %.1f deg over %d frames, landed on move frame %d, landing %d frames (want %d), hitbox on %s, then idle %s"
			% [angle, dive.size(), last_air, lands.size(), land.total_frames, active, then_idle])


func _case_down_special_air_ends() -> void:
	var air := base_moveset.get_move(&"special_down_air")
	await _setup(0, -6)
	fighter.respawn(Vector3(10.5, 14.0, 0))
	fighter.facing = 1
	await _frames(1)
	await _play([[1, {"special": true, "y": -1.0}], [air.total_frames + 2, {}], [1, {"jump": true}], [5, {}]],
		air.total_frames + 9)
	var count := _count_move(air.id)
	var after: Dictionary = samples[air.total_frames]
	var travel: float = samples[air.total_frames - 2].pos.x - 10.5
	var jumped: bool = samples[-1].state == &"airborne" and samples[-1].vel.y > 0.0
	_check("Air down special that never lands ends after its frames in a normal fall (not helpless, can jump)",
		count == air.total_frames and after.state == &"airborne" and travel > 2.0 and travel < 8.0 and jumped,
		"%d frames (want %d), then %s, travelled %.2f m, double jumped after %s"
			% [count, air.total_frames, after.state, travel, jumped])


# --- Blast-zone KO and respawn (milestone 14) ----------------------------------------------

## Launch the dummy off the right side at 300% (angle 20) and watch the KO and
## respawn. Returns [first KO sample, first sample back].
func _side_ko_play() -> Array:
	var r := world.rules
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(20, 20, 100, 100))
	dummy.percent = 300.0
	dummy.kos = 0
	# Same start to the bit: a respawn's resting height jitters below 1 mm with
	# the physics body's leftover floor contact, which would move the exit point.
	fighter.global_position = Vector3(0, 0, 0)
	dummy.global_position = Vector3(1.2, 0, 0)
	var total := 40 + r.respawn_delay + r.respawn_invincible_frames + 10
	await _play([[1, {"attack": true}], [total, {}]], total)
	var ko_i := -1
	var back_i := -1
	for i in samples.size():
		if ko_i < 0 and samples[i].dummy_state == &"ko":
			ko_i = i
		elif ko_i >= 0 and back_i < 0 and samples[i].dummy_state != &"ko":
			back_i = i
	return [ko_i, back_i]


func _case_ko_side_and_respawn() -> void:
	var r := world.rules
	var bz: BlastZones = world.blast_zones
	var idx := await _side_ko_play()
	var ko_i: int = idx[0]
	var back_i: int = idx[1]
	var ok := ko_i > 0 and back_i > ko_i
	var delay := back_i - ko_i
	var ko: Dictionary = kos_seen[0] if kos_seen.size() == 1 else {}
	var back: Dictionary = samples[back_i] if ok else {}
	var at_spawn: bool = ok and back.dummy_pos.distance_to(room.dummy_spawn) < 0.05
	var inv := samples.filter(func(s): return s.dummy_invincible > 0).size()
	_check("Launched off the side at 300%: KO at the right blast line, respawn after the delay at spawn, 0%, invincible",
		ok and ko.get("side", &"") == &"right" and ko.get("id", -1) == 1 and _near(ko.point.x, bz.right)
			and delay == r.respawn_delay and back.dummy_kos == 1 and at_spawn and back.dummy_percent == 0.0
			and back.dummy_invincible == r.respawn_invincible_frames and inv == r.respawn_invincible_frames,
		"KO sample %d, %s side at x %.2f, back after %d frames (want %d), KOs %d, at spawn %s, %.0f%%, invincible %d frames (want %d)"
			% [ko_i, ko.get("side", &"-"), ko.get("point", Vector3.ZERO).x, delay, r.respawn_delay,
				back.get("dummy_kos", -1), at_spawn, back.get("dummy_percent", -1.0), inv, r.respawn_invincible_frames])
	# Invincibility: a jab doesn't connect while it lasts, and does after.
	await _setup(0, 1.2)
	dummy.invincible_frames = 30
	await _play([[1, {"attack": true}], [30, {}]], 31)
	var blocked := hits.is_empty()
	await _play([[1, {"attack": true}], [30, {}]], 31)
	_check("Respawn invincibility: hits pass through until it runs out", blocked and hits.size() == 1,
		"hit while invincible: %s, hit after: %d" % [not blocked, hits.size()])


func _case_blast_lines() -> void:
	var bz: BlastZones = world.blast_zones
	await _setup(0, -6)
	dummy.respawn(Vector3(0, bz.top + 1.0, 0))
	await _play([], 5)
	var top_free := kos_seen.is_empty() and dummy.state != &"ko"
	dummy.respawn(Vector3(0, bz.top + 1.0, 0))
	dummy.take_hit(120.0, 90.0, 1, 0)
	await _play([], 3)
	var top_ko: bool = kos_seen.size() == 1 and kos_seen[0].side == &"top"
	var sides := []
	for p in [Vector3(bz.left - 1.0, 2, 0), Vector3(bz.right + 1.0, 2, 0), Vector3(0, bz.bottom - 1.0, 0)]:
		dummy.respawn(p)
		await _play([], 2)
		sides.append(kos_seen[0].side if kos_seen.size() == 1 else &"-")
	dummy.respawn(Vector3(3, 0.05, 0))
	_check("Blast lines: above the top only KOs in tumble/hitstun; left, right and bottom always KO",
		top_free and top_ko and sides == [&"left", &"right", &"bottom"],
		"above top while airborne survived %s, tumbling KO'd %s, sides %s" % [top_free, top_ko, sides])


func _case_ko_deterministic() -> void:
	var runs := []
	for k in 2:
		var idx := await _side_ko_play()
		runs.append([idx, kos_seen.duplicate(true), samples[-1].dummy_pos, dummy.kos])
	_check("KO and respawn are deterministic (same tick, exit point and respawn)",
		runs[0] == runs[1] and runs[0][1].size() == 1, "run 1 %s / run 2 %s" % [runs[0], runs[1]])


# --- Training room (milestone 15) ----------------------------------------------------------

func _case_frame_data_pure() -> void:
	var m := _test_move(&"fd", 30, [_hb(0, 0, 5, 7, Vector2.ZERO, 1.0), _hb(1, 1, 6, 9, Vector2.ZERO, 1.0),
		_hb(0, 2, 14, 15, Vector2.ZERO, 1.0)] as Array[HitboxData])
	var ranges := FrameData.active_ranges(m)
	var faf := FrameData.first_actionable(m)
	var adv := FrameData.advantage(m, 6, 20)  # 20 - (30 - 6) = -4
	m.iasa = 25
	var adv_iasa := FrameData.advantage(m, 6, 20)  # 20 - (25 - 1 - 6) = 2
	var follow := _test_move(&"follow", 24, [] as Array[HitboxData])
	var adv_follow := FrameData.advantage(m, 6, 20, follow)  # 20 - 24 = -4
	var adv_lag := FrameData.advantage(m, 6, 20, null, 3)  # electric: victim frozen 3 longer
	var jab := base_moveset.get_move(&"jab_1")
	var side := base_moveset.get_move(&"special_side")
	var ok := ranges == [Vector2i(5, 9), Vector2i(14, 15)] and FrameData.startup(m) == 5 and faf == 31 \
		and FrameData.first_actionable(m) == 25 and adv == -4 and adv_iasa == 2 and adv_follow == -4 \
		and adv_lag == 5 and FrameData.ranges_text(ranges) == "5-9, 14-15" and FrameData.startup(jab) == 3 \
		and FrameData.startup(side) == 15 and FrameData.active_ranges(side) == [Vector2i(15, 33)]
	_check("Frame data: startup, merged active ranges, first actionable frame, advantage = stun - frames left",
		ok, "ranges %s, FAF %d / %d with IASA, advantage %d / %d / %d / %d (want -4 / 2 / -4 / 5), jab startup %d, side special %d %s"
			% [ranges, faf, FrameData.first_actionable(m), adv, adv_iasa, adv_follow, adv_lag, FrameData.startup(jab),
				FrameData.startup(side), FrameData.active_ranges(side)])


func _case_combo_counter_pure() -> void:
	var c := ComboCounter.new()
	var got := []
	for step in [[false, 10.0], [true, 5.0], [true, 3.0], [false, 7.0]]:
		c.record(step[0], step[1])
		got.append([c.hits, c.damage])
	_check("Combo counter: hits in hitstun add up, a hit outside hitstun starts over; best combo kept",
		got == [[1, 10.0], [2, 15.0], [3, 18.0], [1, 7.0]] and c.best_hits == 3 and c.best_damage == 18.0,
		"%s, best %d hits %.0f%%" % [got, c.best_hits, c.best_damage])


func _case_combo_in_game() -> void:
	var a := _hb(0, 0, 2, 3, Vector2(10, 10), 6.0)
	a.damage = 3.0
	a.angle = 90
	a.base_knockback = 100.0
	a.knockback_growth = 0.0
	var b := _hb(0, 1, 8, 9, Vector2(10, 14), 12.0)
	b.damage = 4.0
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _test_move(&"two_hit", 30, [a, b] as Array[HitboxData]))
	var flags := []
	var on_hit := func(_att: Fighter, t: Fighter, _h: HitboxData, _s: bool) -> void: flags.append(t.last_hit.get("combo"))
	world.hit_landed.connect(on_hit)
	var combo: ComboCounter = room.call("combo_of", dummy)
	combo.reset()  # it keeps the best combo from earlier cases
	await _play([[1, {"attack": true}], [30, {}]], 31)
	var two := [combo.hits, combo.damage]
	await _play([[120, {}], [1, {"attack": true}], [30, {}]], 151)  # dummy out of hitstun first
	world.hit_landed.disconnect(on_hit)
	var fresh := [combo.hits, combo.damage]
	_check("Combo counter in the room: a hit in hitstun continues the combo, a hit after it ends starts over",
		flags == [false, true, false, true] and two == [2, 7.0] and fresh == [2, 7.0] and combo.best_hits == 2,
		"combo flags %s, after the two-hit move %s, after recovering %s" % [flags, two, fresh])


func _case_training_readout() -> void:
	var r := world.rules
	var jab := base_moveset.get_move(&"jab_1")
	await _setup(0, 1.2)
	await _play([[1, {"attack": true}], [30, {}]], 31)
	var info: Dictionary = room.get("last_hit_info")
	var want := FrameData.advantage(jab, info.get("frame", 0), dummy.last_hit.get("hitstun", 0))
	var text: String = room.call("_overlay_text")
	var hud: String = room.call("_percent_text")
	await _setup(0, 1.2)
	await _play([[1, {"attack": true}], [30, {}]], 31, [[40, {"dodge": true}]])
	var shield: Dictionary = room.get("last_hit_info")
	var want_shield := FrameData.advantage(jab, shield.get("frame", 0), Knockback.shield_stun(r, jab.hitboxes[0].damage))
	_check("Training readout: last move's frame data, advantage on hit and on shield, percents and KOs",
		room.get("last_move") == jab and info.get("advantage", 99) == want and not info.get("shielded", true)
			and shield.get("shielded", false) and shield.get("advantage", 99) == want_shield
			and text.contains("jab_1") and text.contains("startup 3") and hud.contains("%") and hud.contains("KOs"),
		"on hit %+d (want %+d), on shield %+d (want %+d), overlay has jab_1 %s / startup 3 %s, HUD has KOs %s: '%s'"
			% [info.get("advantage", 99), want, shield.get("advantage", 99), want_shield, text.contains("jab_1"),
				text.contains("startup 3"), hud.contains("KOs"), hud.replace("\n", " | ")])


# --- Bounces (milestone 16) ------------------------------------------------------------------
# Melee (SmashWiki "Knockback", "Meteor smash"): a tumbling fighter driven
# into the floor bounces back up with the vertical launch cut by 20%; walls
# and ceilings cut the whole launch by 20%. A tech in the window wins.

## Down air on an airborne dummy at 30%: the dummy is moved to `height` m above
## the floor just before the hit, so the spike drives it into the ground.
## `tech` = press shield as soon as hitlag ends. Records every frame.
func _spike_near_floor(height: float, tech: bool) -> void:
	await _air_duel(0.3, -1.0, 30.0)
	fighter.start_move(base_moveset.get_move(&"dair"))
	await _play([], 14)  # dair frame 15; hits on 16
	var drop := dummy.global_position.y - height
	fighter.global_position.y -= drop
	dummy.global_position.y -= drop
	samples.clear()
	var pressed := false
	for i in 40:
		if tech and not pressed and dummy.state == &"tumble" and dummy.hitlag_frames == 0:
			dummy_input.load_steps([[1, {"dodge": true}], [60, {}]])
			pressed = true
		await physics_frame
		await process_frame
		samples.append({"dummy_state": dummy.state, "dummy_launch": dummy.launch_vel, "dummy_pos": dummy.global_position,
			"dummy_hitlag": dummy.hitlag_frames})


func _case_spike_bounces_off_floor() -> void:
	var r := world.rules
	await _spike_near_floor(1.5, false)
	var down_i := -1
	var up_i := -1
	for i in samples.size():
		if down_i < 0 and samples[i].dummy_launch.y < 0.0:
			down_i = i
		if down_i >= 0 and up_i < 0 and samples[i].dummy_launch.y > 0.0:
			up_i = i
	var pre: Vector2 = samples[up_i - 1].dummy_launch if up_i > 0 else Vector2.ZERO
	var post: Vector2 = samples[up_i].dummy_launch if up_i > 0 else Vector2.ZERO
	# Contact frame: vertical reflected and x0.8, then the frame's usual decay.
	var want := Vector2(pre.x, -pre.y * r.ground_bounce_mult)
	want *= (want.length() - r.launch_decay) / want.length()
	var no_lie := samples.all(func(s): return s.dummy_state != &"knockdown" and s.dummy_state != &"lying")
	var rose: float = samples.map(func(s): return s.dummy_pos.y).max() if up_i > 0 else 0.0
	_check("Spiked into the floor: the tumbling dummy bounces back up (vertical launch reflected x0.8), no lie-down",
		down_i >= 0 and up_i > down_i and samples[up_i].dummy_state == &"tumble" and post.distance_to(want) < 0.001
			and no_lie and rose > 1.0,
		"launched down at sample %d, bounced at %d: %s -> %s (want %s), still tumbling %s, no knockdown %s, rose to %.2f m"
			% [down_i, up_i, pre, post, want, samples[up_i].dummy_state if up_i >= 0 else &"-", no_lie, rose])


func _case_spike_teched_no_bounce() -> void:
	await _spike_near_floor(1.5, true)
	var went_down := samples.any(func(s): return s.dummy_launch.y < 0.0)
	var teched := samples.any(func(s): return s.dummy_state == &"tech_in_place")
	var bounced := samples.any(func(s): return s.dummy_launch.y > 0.0)
	_check("A spike teched in the window techs in place instead of bouncing", went_down and teched and not bounced,
		"spiked %s, teched in place %s, bounced %s" % [went_down, teched, bounced])


func _case_weak_spike_no_bounce() -> void:
	# Below tumble knockback: airborne, it lands; grounded, it stays down (Melee).
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(1, 270, 50, 0))
	dummy.respawn(Vector3(1.2, 0.6, 0))
	await _play([[1, {"attack": true}], [40, {}]], 40)
	var air_kb: float = dummy.last_hit.get("kb", 0.0)
	var air_down := samples.any(func(s): return s.dummy_launch.y < 0.0)
	var air_up := samples.any(func(s): return s.dummy_launch.y > 0.0 or s.dummy_state == &"tumble")
	var air_landed := samples.any(func(s): return s.dummy_state == &"landing" or s.dummy_state == &"hitstun_ground")
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(1, 270, 50, 0))
	await _play([[1, {"attack": true}], [40, {}]], 40)
	var ground_stayed := samples.all(func(s): return s.dummy_launch.y == 0.0 and not (s.dummy_state in Fighter.AIR_STATES))
	_check("A weak spike (knockback %.0f, below tumble) doesn't bounce: airborne it lands, grounded it stays down" % air_kb,
		air_kb < world.rules.tumble_threshold and air_down and not air_up and air_landed and ground_stayed,
		"airborne: launched down %s, bounced %s, landed %s; grounded stayed down %s"
			% [air_down, air_up, air_landed, ground_stayed])


func _case_grounded_spike_bounces() -> void:
	# Melee: a spike with tumble knockback on a standing target bounces it off the ground.
	await _setup(0, 1.2)
	_with_slot(&"jab_1", _hit_move(10, 270, 100, 0))
	await _play([[1, {"attack": true}], [40, {}]], 40)
	var up := samples.any(func(s): return s.dummy_launch.y > 0.0)
	var rose: float = samples.map(func(s): return s.dummy_pos.y).max()
	var no_lie := samples.all(func(s): return s.dummy_state != &"knockdown")
	_check("A tumble-knockback spike on a standing dummy bounces it off the ground", up and rose > 1.0 and no_lie,
		"bounced up %s, rose to %.2f m, no knockdown %s" % [up, rose, no_lie])


## Launch the dummy with `kb` at Melee `angle` from `at`, with an optional
## temporary box (size, center) as a ceiling. Returns launch velocities per frame.
func _launch_watch(at: Vector3, kb: float, angle: float, frames: int) -> Array:
	dummy.respawn(at)
	dummy.take_hit(kb, angle, 1, 0)
	var out := []
	for i in frames:
		await physics_frame
		out.append(dummy.launch_vel)
	return out


## Index of the first sample whose component `axis` changed sign from `sign_before`.
func _flip_index(v: Array, axis: int, sign_before: float) -> int:
	for i in range(1, v.size()):
		if signf(v[i - 1][axis]) == sign_before and signf(v[i][axis]) == -sign_before:
			return i
	return -1


func _case_wall_and_ceiling_bounce() -> void:
	var r := world.rules
	await _setup(0, 6)
	# Into the pillar's right face (x = -14), launched left (attacker facing left).
	dummy.respawn(Vector3(-12.5, 1.0, 0))
	dummy.take_hit(100.0, 0.0, -1, 0)
	var wall := []
	for i in 30:
		await physics_frame
		wall.append(dummy.launch_vel)
	var wi := _flip_index(wall, 0, -1.0)
	var wall_ok := false
	var wall_txt := "no flip"
	if wi > 0:
		var pre: Vector2 = wall[wi - 1]
		var want := Vector2(-pre.x, pre.y) * r.surface_bounce_mult
		want *= (want.length() - r.launch_decay) / want.length()
		wall_ok = (wall[wi] as Vector2).distance_to(want) < 0.001
		wall_txt = "%s -> %s (want %s)" % [pre, wall[wi], want]
	# A temporary ceiling over the pit between the pillar and the stage.
	var ceiling := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 1, 2)
	shape.shape = box
	ceiling.add_child(shape)
	room.add_child(ceiling)
	ceiling.global_position = Vector3(-11, 6.5, 0)
	await _frames(1)
	var up := await _launch_watch(Vector3(-11, 3.0, 0), 100.0, 90.0, 20)
	ceiling.queue_free()
	var ci := _flip_index(up, 1, 1.0)
	var ceil_ok := false
	var ceil_txt := "no flip"
	if ci > 0:
		var pre: Vector2 = up[ci - 1]
		var want := Vector2(pre.x, -pre.y) * r.surface_bounce_mult
		want *= (want.length() - r.launch_decay) / want.length()
		ceil_ok = (up[ci] as Vector2).distance_to(want) < 0.001
		ceil_txt = "%s -> %s (want %s)" % [pre, up[ci], want]
	dummy.respawn(Vector3(3, 0.05, 0))
	_check("Tumbling into a wall or ceiling bounces off, whole launch x0.8 (Melee)", wall_ok and ceil_ok,
		"wall %s; ceiling %s" % [wall_txt, ceil_txt])

