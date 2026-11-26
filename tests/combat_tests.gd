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
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

func _on_hit(attacker: Fighter, target: Fighter, hitbox: HitboxData, shielded: bool) -> void:
	hits.append({
		"tick": world.tick - _t0,
		"attacker": attacker.fighter_id,
		"target": target.fighter_id,
		"move": attacker.current_move.id,
		"move_frame": attacker.state_frame,
		"priority": hitbox.priority,
		"group": hitbox.group,
		"shielded": shielded,
	})


## Player standing at px, dummy standing at dx (meters), with the given facings.
func _setup(px: float, dx: float, player_facing := 1, dummy_facing := -1) -> void:
	input.load_steps([])
	dummy_input.load_steps([])
	fighter.moveset = base_moveset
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
			"pos": fighter.global_position,
			"dummy_state": dummy.state,
			"dummy_intangible": dummy.is_intangible(),
			"dummy_shield": dummy.shield_health,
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
	var fin := _starts(&"jab_rapid_end")
	var last_rapid: int = rapid[-1] if not rapid.is_empty() else -1
	var ended: bool = samples[-1].state == &"idle"
	var rm := base_moveset.get_move(&"jab_rapid")
	_check("Rapid loop repeats while attack is held, finisher after release",
		during >= 6 and after <= 1 and fin.size() == 1 and fin[0] > last_rapid
			and fin[0] - release <= 2 * rm.total_frames and ended,
		"%d loops while held, %d after release, finisher %d frames after release, ends %s"
			% [during, after, (fin[0] - release) if fin.size() > 0 else -1, samples[-1].state])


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
			and moves.has(&"jab_rapid") and moves.has(&"jab_rapid_end"),
		"%d hits then %d, moves %s" % [first.size(), hits.size(), moves.keys()])
