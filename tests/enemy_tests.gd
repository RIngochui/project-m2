extends SceneTree
## Enemy tests: AI input sources driving enemy fighters, attack tokens, the
## grunt and elite roster, the riot-shield front guard, and the test room's
## crowd mode (F7). Same harness idea as combat_tests.gd: the player gets a
## ScriptedInput and every case checks what happened frame by frame.
##
## Enemies are spawned through the room (room.spawn_enemy), so they use the
## room's seeded RandomNumberGenerator and its AttackDirector.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/enemy_tests.gd
## Exit code is the number of failed cases.

const BATON := preload("res://enemies/archetypes/baton_grunt.tres")
const RUSHER := preload("res://enemies/archetypes/rusher.tres")
const GRABBER := preload("res://enemies/archetypes/grabber.tres")
const ELITE := preload("res://enemies/archetypes/elite.tres")
const ARCHETYPES := [BATON, RUSHER, GRABBER, ELITE]

var room: Node3D
var fighter: Fighter
var dummy: Fighter
var world: CombatWorld
var input: ScriptedInput
var failures := 0
var results: Array[String] = []
## Every hit this case: {attacker, target, move, shielded}.
var hits: Array = []
## Every KO this case: fighters.
var kos: Array = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	await _case_ai_only_presses_inputs()
	await _case_roster_data()
	await _case_move_data_readable()
	await _case_team_no_friendly_hits()
	await _case_guard_front_blocks()
	await _case_guard_back_and_above()
	await _case_guard_grab_and_states()
	await _case_spacing_and_waiting()
	await _case_reaction_delay()
	await _case_token_limit_grunts()
	await _case_token_limit_with_elite()
	await _case_token_release_whiff_and_hit()
	await _case_token_release_hit_and_ko()
	await _case_determinism()
	await _case_rusher_dash_attack()
	await _case_grabber_grabs_and_throws()
	await _case_elite_uses_its_moves()
	await _case_recovery()
	await _case_grunt_ko_percent()
	await _case_elite_heavy()
	await _case_room_wave()
	await _case_chases_onto_platforms()
	await _case_enemy_models()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

## A fresh test room (so runs start identical), seeded `seed`, with `tokens`
## attack tokens. The player stands at x 0 on a ScriptedInput; the dummy is
## parked on the far pillar, out of the way.
func _new_room(seed := 1, tokens := 3) -> void:
	await process_frame  # always build at the same point of the main loop
	if room != null:
		root.remove_child(room)
		room.free()
	room = (load("res://scenes/test_room.tscn") as PackedScene).instantiate()
	room.room_seed = seed
	room.max_tokens = tokens
	fighter = room.get_node("Fighter")
	dummy = room.get_node("Dummy")
	world = room.get_node("CombatWorld")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	dummy.input = ScriptedInput.new()
	world.hit_landed.connect(func(a: Fighter, t: Fighter, _h: HitboxData, shielded: bool) -> void:
		hits.append({"attacker": a, "target": t, "move": t.last_hit.get("move", &""), "shielded": shielded}))
	world.fighter_ko.connect(func(f: Fighter, _p: Vector3, _s: StringName) -> void: kos.append(f))
	root.add_child(room)
	fighter.global_position = Vector3(0, 0, 0)
	fighter.facing = 1
	dummy.global_position = Vector3(-15, 3.0, 0)
	dummy.spawn_point = dummy.global_position
	hits.clear()
	kos.clear()
	await _frames(12)  # everyone lands and stands


func _spawn(arch: EnemyArchetype, x: float) -> Fighter:
	return room.spawn_enemy(arch, Vector3(x, 0.0, 0.0))


func _ai(e: Fighter) -> EnemyInput:
	return e.input as EnemyInput


## A copy of `arch` with some fields changed (the shared .tres stays as is).
func _tweak(arch: EnemyArchetype, fields: Dictionary) -> EnemyArchetype:
	var a: EnemyArchetype = arch.duplicate()
	for k in fields:
		a.set(k, fields[k])
	return a


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


## Runs `frames` physics frames, calling `each` after every one (with the
## frame index).
func _run(frames: int, each: Callable) -> void:
	for i in frames:
		await physics_frame
		each.call(i)


## Player walks back and forth around the middle and jabs now and then.
func _patrol(frames: int) -> Array:
	var steps := []
	var n := 0
	while n < frames:
		steps.append_array([[50, {"x": 0.5}], [12, {}], [1, {"attack": true}], [25, {}],
			[50, {"x": -0.5}], [12, {}], [1, {"attack": true}], [25, {}]])
		n += 176
	return steps


## In an attack's startup or active frames (what the token limit is about).
static func _in_attack_window(f: Fighter) -> bool:
	if not f.is_attacking() or f.current_move.hitboxes.is_empty():
		return false
	var last := 0
	for h in f.current_move.hitboxes:
		last = maxi(last, h.end)
	return f.state_frame <= last


func _alive_enemies() -> Array[Fighter]:
	var out: Array[Fighter] = []
	for e in room.enemies:
		if is_instance_valid(e) and not e.is_ko():
			out.append(e)
	return out


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


# --- Rules and data -----------------------------------------------------------------

## Hard rule: the AI only drives its fighter through inputs. Its scripts never
## assign a fighter's position or velocity.
func _case_ai_only_presses_inputs() -> void:
	var bad := PackedStringArray()
	var re := RegEx.create_from_string("\\.(global_position|position|vel|velocity|launch_vel)(\\.[xyz])?\\s*[-+*/]?=[^=]")
	for path in ["res://enemies/enemy_input.gd", "res://enemies/attack_director.gd"]:
		var text := FileAccess.get_file_as_string(path)
		for m in re.search_all(text):
			bad.append("%s: %s" % [path.get_file(), m.get_string().strip_edges()])
	var src := FileAccess.get_file_as_string("res://enemies/enemy_input.gd")
	var reads_input := src.contains("Input.is_") or src.contains("Input.get_")
	var global_rand := RegEx.create_from_string("(?<!rng\\.)\\brand(f|i|f_range|i_range|omize)\\(").search(src) != null
	_check("AI scripts never set position or velocity, never read Input or global randomness",
		bad.is_empty() and not reads_input and not global_rand,
		"assignments: %s, reads Input: %s, global random: %s" % [bad, reads_input, global_rand])


func _case_roster_data() -> void:
	var bad := PackedStringArray()
	for a: EnemyArchetype in ARCHETYPES:
		var s := a.stats
		if s.air_jumps != 1:
			bad.append("%s air jumps %d" % [a.display_name, s.air_jumps])
		for slot in [&"special_up", &"special_up_air", &"special_neutral", &"special_side", &"special_down"]:
			if a.moveset.get_move(slot) != null:
				bad.append("%s has %s" % [a.display_name, slot])
		for c in a.moves:
			if a.moveset.get_move(c.slot) == null:
				bad.append("%s picks missing slot %s" % [a.display_name, c.slot])
		var top := 0.0
		for hb in s.hurtboxes:
			top = maxf(top, maxf(hb.start.y, hb.end.y) + hb.radius)
		if absf(top - a.height * 10.0) > 0.5:
			bad.append("%s hurtbox top %.1f units for %.1f m" % [a.display_name, top, a.height])
	if not (BATON.stats.weight < 80.0 and RUSHER.stats.weight < 80.0 and ELITE.stats.weight >= 115.0):
		bad.append("weights grunt %.0f elite %.0f" % [BATON.stats.weight, ELITE.stats.weight])
	if ELITE.token_cost != 2 or BATON.token_cost != 1 or not ELITE.stats.front_guard:
		bad.append("token costs / guard")
	if absf(BATON.height - 1.4) > 0.01 or absf(ELITE.height - 2.0) > 0.01:
		bad.append("heights")
	_check("Roster: one double jump, no recovery special, light grunts (1.4 m), heavy guarded elite (2.0 m, 2 tokens)",
		bad.is_empty(), "ok" if bad.is_empty() else "; ".join(bad))


## Readable wind-ups (ground attacks start no sooner than frame 7) and
## punishable whiffs (at least 14 frames after the last active frame).
func _case_move_data_readable() -> void:
	var bad := PackedStringArray()
	var ids := {}
	for a: EnemyArchetype in ARCHETYPES:
		for slot in a.moveset.moves:
			var m := a.moveset.get_move(slot)
			if ids.has(m.id) and ids[m.id] != m:
				bad.append("duplicate id %s" % m.id)
			ids[m.id] = m
			if m.throw_hit != null or slot == &"pummel" or m.hitboxes.is_empty():
				continue
			var first := 999
			var last := 0
			for h in m.hitboxes:
				first = mini(first, h.start)
				last = maxi(last, h.end)
			if m.usable_on_ground and first < 7:
				bad.append("%s starts on frame %d" % [m.id, first])
			if m.total_frames - last < 14:
				bad.append("%s only %d frames of endlag" % [m.id, m.total_frames - last])
	_check("Enemy moves: readable wind-ups (ground hits from frame 7+), punishable whiffs (14+ frames endlag)",
		bad.is_empty() and ids.size() >= 15, "%d moves; %s" % [ids.size(), "ok" if bad.is_empty() else "; ".join(bad)])


## Enemies on one team never hit each other; they do hit the player.
func _case_team_no_friendly_hits() -> void:
	await _new_room()
	var a := _spawn(BATON, -0.8)
	var b := _spawn(BATON, 0.0)
	a.input = ScriptedInput.new()
	b.input = ScriptedInput.new()
	a.facing = 1
	fighter.global_position = Vector3(0.1, 0, 0)
	await _frames(3)
	a.start_move(BATON.moveset.get_move(&"jab_1"))
	await _frames(20)
	var on_b := hits.filter(func(h): return h.target == b).size()
	var on_player := hits.filter(func(h): return h.target == fighter and h.attacker == a).size()
	_check("Teams: a grunt's jab passes through another grunt but hits the player", on_b == 0 and on_player == 1
		and a.team == 1 and b.team == 1 and fighter.team == -1,
		"hits on the other grunt %d, on the player %d" % [on_b, on_player])


# --- Elite front guard ------------------------------------------------------------------

## A test move for the player: one hitbox at `offset` on frames 3-5, 10%.
func _player_move(offset: Vector2) -> MoveData:
	var h := HitboxData.new()
	h.start = 3
	h.end = 5
	h.offset = offset
	h.radius = 4.0
	h.damage = 10.0
	h.angle = 45
	h.base_knockback = 20.0
	var m := MoveData.new()
	m.id = &"test_hit"
	m.total_frames = 20
	m.hitboxes = [h] as Array[HitboxData]
	return m


## An elite with no AI (stands still) at x, facing `face`.
func _still_elite(x: float, face: int) -> Fighter:
	var e := _spawn(ELITE, x)
	e.input = ScriptedInput.new()
	e.facing = face
	return e


func _case_guard_front_blocks() -> void:
	await _new_room()
	var e := _still_elite(1.3, -1)
	await _frames(15)
	var health := e.shield_health
	var states: Array = []
	fighter.start_move(_player_move(Vector2(10, 9)))
	await _run(40, func(_i): states.append(e.state))
	var blocked: bool = hits.size() == 1 and hits[0].shielded
	_check("Elite guard: a hit from the front is blocked by the riot shield (shield rules, no release lag)",
		blocked and e.percent == 0.0 and e.shield_health < health and states.has(&"shield_stun")
			and not states.has(&"shield_release") and states[-1] == &"idle",
		"blocked %s, percent %.0f, guard %.1f -> %.1f, states %s" % [blocked, e.percent, health, e.shield_health,
			_compact(states)])


func _case_guard_back_and_above() -> void:
	await _new_room()
	var e := _still_elite(1.3, 1)  # back turned to the player
	await _frames(15)
	fighter.start_move(_player_move(Vector2(10, 9)))
	await _frames(30)
	var back_hit: bool = hits.size() == 1 and not hits[0].shielded and e.percent == 10.0
	await _new_room()
	e = _still_elite(1.3, -1)
	await _frames(15)
	fighter.start_move(_player_move(Vector2(10, 18)))  # center above guard_top (15)
	await _frames(30)
	var above_hit: bool = hits.size() == 1 and not hits[0].shielded and e.percent == 10.0
	_check("Elite guard: hits from behind and from above get through", back_hit and above_hit,
		"from behind %s, from above %s" % [back_hit, above_hit])


func _case_guard_grab_and_states() -> void:
	await _new_room()
	var e := _still_elite(1.0, -1)
	await _frames(15)
	var standing := e.is_shielding()
	input.load_steps([[1, {"grab": true}], [20, {}]])
	var st := {"caught": false, "walked": false, "walking_guard": true}
	await _run(20, func(_i): st.caught = st.caught or e.state == &"grabbed")
	await _new_room()
	var w := _still_elite(-3.0, 1)
	(w.input as ScriptedInput).load_steps([[20, {"x": 0.6}]])
	await _run(15, func(_i):
		if w.state == &"walk":
			st.walked = true
			st.walking_guard = st.walking_guard and w.is_shielding())
	w.start_move(ELITE.moveset.get_move(&"jab_1"))
	var attacking_guard := w.is_shielding()
	_check("Elite guard: up while standing and walking, down while attacking, grabs go through",
		standing and st.walked and st.walking_guard and not attacking_guard and st.caught,
		"standing %s, walking %s/%s, attacking %s, grabbed %s" % [standing, st.walked, st.walking_guard,
			attacking_guard, st.caught])


# --- Spacing, reactions, tokens -----------------------------------------------------------------

## Waiting grunts (aggression 0) keep their spacing distance and never attack.
func _case_spacing_and_waiting() -> void:
	await _new_room(3)
	var calm := _tweak(BATON, {"aggression": 0.0, "taunt_chance": 0.0, "side_switch_chance": 0.0,
		"shield_chance": 0.0, "spot_dodge_chance": 0.0})
	var grunts: Array[Fighter] = [_spawn(calm, -6.0), _spawn(calm, -2.5), _spawn(calm, 5.0)]
	var st := {"attacked": false, "moved_by_stick": false}
	await _run(300, func(_i):
		for g in grunts:
			st.attacked = st.attacked or g.is_attacking()
			st.moved_by_stick = st.moved_by_stick or g.input.stick() != Vector2.ZERO)
	var attacked: bool = st.attacked
	var moved_by_stick: bool = st.moved_by_stick
	var dists := PackedStringArray()
	var ok := true
	for g in grunts:
		var d := absf(g.global_position.x - fighter.global_position.x) / Fighter.UNIT
		dists.append("%.0f" % d)
		ok = ok and d >= calm.wait_distance_min - calm.spacing_tolerance - 1.0 and d <= 80.0
	_check("Spacing: waiting grunts walk to and hold 3-8 m from the player, never attack",
		ok and not attacked and moved_by_stick, "distances %s units, attacked %s" % [dists, attacked])


## The AI reacts to what it saw reaction_frames ago: a grunt that always
## shields a seen attack shields exactly that many frames after it starts.
func _reaction_after(frames: int) -> int:
	await _new_room(5)
	var a := _tweak(BATON, {"aggression": 0.0, "taunt_chance": 0.0, "side_switch_chance": 0.0,
		"shield_chance": 1.0, "spot_dodge_chance": 0.0, "threat_range": 80.0, "reaction_frames": frames,
		"wait_distance_min": 30.0, "wait_distance_max": 30.0})
	var g := _spawn(a, 3.0)
	await _frames(60)
	input.load_steps([[1, {"attack": true}], [60, {}]])
	var st := {"started": -1, "shielded": -1}
	await _run(60, func(i):
		if st.started < 0 and fighter.is_attacking():
			st.started = i
		if st.shielded < 0 and g.state == &"shield":
			st.shielded = i)
	return st.shielded - st.started if st.started >= 0 and st.shielded >= 0 else -1


func _case_reaction_delay() -> void:
	var fast := await _reaction_after(8)
	var slow := await _reaction_after(24)
	_check("Reaction delay: a seen attack is shielded exactly reaction_frames later (8 and 24)",
		fast == 8 and slow == 24, "shielded after %d and %d frames" % [fast, slow])


## Watches the token limit over a long crowd fight. Returns a summary.
func _watch_tokens(frames: int) -> Dictionary:
	var r := {"max_weight": 0, "max_count": 0, "max_used": 0, "starts": 0, "no_token": 0, "attackers": {},
		"over": 0}
	var last_instance := {}
	await _run(frames, func(_i):
		var weight := 0
		var count := 0
		for e in _alive_enemies():
			if _in_attack_window(e):
				weight += _ai(e).archetype.token_cost
				count += 1
				if last_instance.get(e, -1) != e.move_instance:
					last_instance[e] = e.move_instance
					r.starts += 1
					r.attackers[e.name] = true
					if not room.director.holds(e):
						r.no_token += 1
		if weight > room.director.max_tokens:
			r.over += 1
		r.max_weight = maxi(r.max_weight, weight)
		r.max_count = maxi(r.max_count, count)
		r.max_used = maxi(r.max_used, room.director.used()))
	return r


func _case_token_limit_grunts() -> void:
	await _new_room(7, 3)
	var xs := [-6.0, -3.0, 3.0, 5.5, 7.0]
	var kinds := [BATON, RUSHER, GRABBER, BATON, RUSHER]
	for i in xs.size():
		_spawn(kinds[i], xs[i])
	input.load_steps(_patrol(1800))
	var r := await _watch_tokens(1800)
	_check("Attack tokens: 5 grunts vs the player for 30 s, never more than 3 in startup/active frames at once",
		r.over == 0 and r.max_used <= 3 and r.no_token == 0 and r.starts >= 10 and r.attackers.size() >= 4
			and r.max_count >= 2,
		"most at once %d (tokens used %d), %d attacks by %d enemies, %d without a token"
			% [r.max_count, r.max_used, r.starts, r.attackers.size(), r.no_token])


func _case_token_limit_with_elite() -> void:
	await _new_room(9, 2)
	var xs := [-5.0, -2.5, 4.0]
	var kinds := [BATON, RUSHER, GRABBER]
	for i in xs.size():
		_spawn(kinds[i], xs[i])
	var elite := _spawn(ELITE, 6.5)
	var st := {"elite": false}
	elite.move_started.connect(func(_m): st.elite = true)
	input.load_steps(_patrol(1800))
	var r := await _watch_tokens(1800)
	var elite_attacked: bool = st.elite
	_check("Attack tokens: limit 2 with the elite counting double, never over (3 grunts + elite, 30 s)",
		r.over == 0 and r.max_used <= 2 and r.no_token == 0 and r.max_weight <= 2 and r.starts >= 6 and elite_attacked,
		"most weight at once %d, %d attacks by %s, elite attacked %s, %d without a token"
			% [r.max_weight, r.starts, r.attackers.keys(), elite_attacked, r.no_token])


## One eager grunt alone with one token. Records, each frame, whether it is in
## its attack window and whether the token is in use.
func _token_trace(invincible: bool) -> Array:
	await _new_room(13, 1)
	var a := _tweak(BATON, {"aggression": 1.0, "taunt_chance": 0.0, "side_switch_chance": 0.0,
		"think_min": 5, "think_max": 5, "token_cooldown_min": 400, "token_cooldown_max": 400})
	var g := _spawn(a, 2.5)
	if invincible:
		fighter.invincible_frames = 100000
	var trace: Array = []
	await _run(300, func(_i):
		trace.append({"window": _in_attack_window(g), "attacking": g.is_attacking(), "used": room.director.used()}))
	return trace


func _release_summary(trace: Array) -> Dictionary:
	var held_in_window := true
	var released_in_endlag := false
	var used_any := false
	for i in trace.size():
		var s: Dictionary = trace[i]
		used_any = used_any or s.used > 0
		if s.window and s.used == 0:
			held_in_window = false
		if i > 0 and trace[i - 1].window and not s.window and s.attacking and s.used == 0:
			released_in_endlag = true
	return {"held": held_in_window, "released": released_in_endlag, "used": used_any}


func _case_token_release_whiff_and_hit() -> void:
	var whiff := _release_summary(await _token_trace(true))
	var whiff_hits := hits.size()
	var hit := _release_summary(await _token_trace(false))
	var landed := hits.filter(func(h): return h.target == fighter).size()
	_check("Token release: held through startup and active frames, given back as the move's active frames end (whiff and hit)",
		whiff.held and whiff.released and whiff.used and whiff_hits == 0 and hit.held and hit.released and landed > 0,
		"whiff: held %s, released in endlag %s; hit (%d hits): held %s, released %s"
			% [whiff.held, whiff.released, landed, hit.held, hit.released])


## A grunt holding a token gives it back when it is hit, and when it is KO'd.
func _case_token_release_hit_and_ko() -> void:
	var results_ok := []
	for how in [&"hit", &"ko"]:
		await _new_room(17, 3)
		var a := _tweak(BATON, {"aggression": 1.0, "think_min": 1, "think_max": 1, "taunt_chance": 0.0})
		var g := _spawn(a, 6.0)
		var waited := 0
		while not room.director.holds(g) and waited < 300:
			await _frames(1)
			waited += 1
		var got: bool = room.director.holds(g)
		var holding: bool = got
		if how == &"hit":
			g.take_hit(60.0, 45.0, 1, 0, 8.0)
		else:
			g.start_ko()
		await _frames(2)
		results_ok.append([how, got and holding, room.director.holds(g) == false and room.director.used() == 0])
	var ok := true
	for r in results_ok:
		ok = ok and r[1] and r[2]
	_check("Token release: being hit or KO'd gives the token back", ok, "%s" % [results_ok])


## Same seed + same player inputs = same fight, frame for frame. Another seed
## gives a different fight.
func _fight_trace(seed: int) -> Array:
	await _new_room(seed, 3)
	room.spawn_wave()
	input.load_steps(_patrol(900))
	var trace: Array = []
	await _run(900, func(_i):
		var row := [fighter.state, snappedf(fighter.global_position.x, 0.001), snappedf(fighter.percent, 0.01)]
		for e in room.enemies:
			if is_instance_valid(e):
				row.append_array([e.fighter_id, e.state, snappedf(e.global_position.x, 0.001),
					snappedf(e.global_position.y, 0.001), snappedf(e.percent, 0.01)])
		trace.append(row))
	return trace


func _case_determinism() -> void:
	var a := await _fight_trace(21)
	var b := await _fight_trace(21)
	var c := await _fight_trace(22)
	var first_diff := -1
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			first_diff = i
			break
	_check("Determinism: same seed and inputs replay the same crowd fight; another seed differs",
		a == b and a != c and a.size() == 900, "first mismatch at frame %d, other seed differs: %s" % [first_diff, a != c])


# --- Archetype behaviour --------------------------------------------------------------------

func _moves_of(e: Fighter, frames: int) -> Array:
	var seen: Array = []
	e.move_started.connect(func(m: MoveData) -> void: seen.append(m.id))
	input.load_steps(_patrol(frames))
	await _frames(frames)
	return seen


func _case_rusher_dash_attack() -> void:
	await _new_room(31)
	var r := _spawn(_tweak(RUSHER, {"shield_chance": 0.0}), 6.0)
	var moves := await _moves_of(r, 900)
	var landed := hits.filter(func(h): return h.attacker == r and h.move == &"rush_lunge").size()
	_check("Rusher runs in with its lunge (dash attack) and lands it", moves.has(&"rush_lunge") and landed > 0,
		"moves %s, lunges landed %d" % [_compact(moves), landed])


func _case_grabber_grabs_and_throws() -> void:
	await _new_room(37)
	var g := _spawn(GRABBER, 3.0)
	var seen: Array = []
	g.move_started.connect(func(m: MoveData) -> void: seen.append(m.id))
	var steps := []
	for i in 10:
		steps.append_array([[70, {"dodge": true}], [25, {}]])
	input.load_steps(steps)
	await _frames(950)
	var grabbed := seen.has(&"grunt_grab") or seen.has(&"grunt_dash_grab")
	var threw := seen.any(func(id): return String(id).ends_with("throw"))
	_check("Grabber walks up to a shielding player, grabs and throws", grabbed and threw,
		"moves %s" % [_compact(seen)])


func _case_elite_uses_its_moves() -> void:
	await _new_room(41)
	var e := _spawn(ELITE, 3.5)
	var moves := await _moves_of(e, 2400)
	var kinds := {}
	for id in moves:
		if id in [&"shield_bash", &"power_overhead", &"power_sweep", &"elite_grab"]:
			kinds[id] = true
	_check("Elite advances behind its guard and uses bash, overhead, sweep and grab", kinds.size() >= 3,
		"moves %s" % [_compact(moves)])


## An enemy knocked off the side recovers with its double jump and airdodge.
func _case_recovery() -> void:
	var landed_back := []
	for start in [Vector3(10.0, 0.5, 0.0), Vector3(-11.0, -1.0, 0.0)]:
		await _new_room(43)
		var g := _spawn(_tweak(BATON, {"aggression": 0.0}), start.x)
		g.respawn(start)
		var st := {"back": false}
		await _run(360, func(_i):
			if is_instance_valid(g) and not g.is_ko():
				st.back = st.back or (g.is_grounded() and absf(g.global_position.x) <= 8.0) or g.state == &"ledge_hang")
		landed_back.append(st.back and kos.is_empty())
	_check("Off-stage recovery: double jump and airdodge back to the stage or ledge", landed_back == [true, true],
		"from right %s, from left (below the ledge) %s" % landed_back)


## Playtest: "go to platforms / follow the player better". The player stands
## on a side platform, then the top one: a grunt jumps up after them. Then
## the player is on the ground and the grunt on the top platform: it comes
## down.
func _case_chases_onto_platforms() -> void:
	var got := []
	for spot in [Vector3(3.8, 2.75, 0.0), Vector3(0.0, 5.45, 0.0)]:
		await _new_room(7)
		fighter.respawn(spot)
		var g := _spawn(_tweak(BATON, {"aggression": 0.0}), -5.0)
		var st := {"best": 0.0}
		await _run(480, func(_i):
			if is_instance_valid(g) and g.is_grounded():
				st.best = maxf(st.best, g.global_position.y))
		got.append(snappedf(st.best, 0.1))
	await _new_room(7)
	fighter.respawn(Vector3(-5.0, 0.05, 0.0))
	var top := _spawn(_tweak(BATON, {"aggression": 0.0}), 0.0)
	top.respawn(Vector3(0.0, 5.45, 0.0))
	var dn := {"down": false}
	await _run(360, func(_i):
		dn.down = dn.down or (is_instance_valid(top) and top.is_grounded() and top.global_position.y < 0.5))
	var down: bool = dn.down
	_check("Grunts chase onto platforms (side, then top) and drop down to a player on the ground",
		got[0] >= 2.6 and got[1] >= 5.3 and down, "highest floor reached: side %.1f, top %.1f; came down %s" % [got[0], got[1], down])


# --- KO percents ----------------------------------------------------------------------------

## The player's uncharged forward smash (C-stick) from the middle of the room
## on an enemy at `percent`, standing 1 m in front (`facing` -1 = facing the
## player). The enemy's own AI takes over on the hit (DI, recovery). True if
## it is KO'd.
func _fsmash_kos(arch: EnemyArchetype, percent: float, facing := -1) -> bool:
	await _new_room(51)
	var calm := _tweak(arch, {"aggression": 0.0})
	var e := _spawn(calm, 1.0)
	var ai := _ai(e)
	e.input = ScriptedInput.new()
	e.facing = facing
	await _frames(15)  # land first
	e.percent = percent
	var st := {"ko": false, "hit": false}
	world.hit_landed.connect(func(a: Fighter, t: Fighter, _h, _s) -> void:
		if a == fighter and t == e:
			st.hit = true
			e.input = ai)
	world.fighter_ko.connect(func(f: Fighter, _p, _s) -> void:
		if f == e:
			st.ko = true)
	input.load_steps([[1, {}], [1, {"cx": 1.0}], [500, {}]])
	await _frames(480)
	return st.ko and st.hit


func _ko_threshold(arch: EnemyArchetype, from: int, to: int, step: int, facing := -1) -> int:
	for p in range(from, to + 1, step):
		if await _fsmash_kos(arch, float(p), facing):
			return p
	return -1


func _case_grunt_ko_percent() -> void:
	var grunt := await _ko_threshold(BATON, 10, 90, 2)
	var rusher := await _ko_threshold(RUSHER, 10, 90, 2)
	_check("Grunts are light: the forward smash from the middle KOs them at 30-60% (with their DI and recovery)",
		grunt >= 30 and grunt <= 60 and rusher >= 30 and rusher <= 60,
		"baton grunt from %d%%, rusher from %d%%" % [grunt, rusher])


func _case_elite_heavy() -> void:
	var at_60 := await _fsmash_kos(ELITE, 60.0, 1)
	var elite := await _ko_threshold(ELITE, 60, 200, 10, 1)
	_check("Elite is heavy: survives the forward smash (from behind) at 60%, KO'd much later",
		not at_60 and elite >= 100, "KO'd at 60%%: %s; first KO at %d%%" % [at_60, elite])


# --- Test room crowd mode ----------------------------------------------------------------------

func _case_room_wave() -> void:
	await _new_room(61)
	var actions: Dictionary = InputBindings.ACTIONS
	var bound: bool = actions.has("debug_wave") and KEY_F7 in actions["debug_wave"]["keys"]
	room.toggle_wave()
	await _frames(2)
	var names: Array = room.enemies.map(func(e): return _ai(e).archetype.display_name)
	var spawned: int = room.enemies.size()
	var teams: bool = room.enemies.all(func(e): return e.team == 1)
	room.toggle_wave()
	await _frames(2)
	var cleared: int = room.enemies.size()
	var in_tree := 0
	for n in get_nodes_in_group(&"enemies"):
		in_tree += 1
	room.spawn_wave()
	room.spawn_wave()
	room.spawn_wave()
	await _frames(2)
	var total: int = room._all_fighters().size()
	room.clear_wave()
	await _frames(2)
	room.toggle_wave()
	input.load_steps(_patrol(400))
	await _frames(400)
	_check("Test room F7: spawns 3 grunt types + elite (team 1), clears them, never over 8 fighters, runs 400 frames",
		bound and spawned == 4 and names == ["Grunt", "Rusher", "Grabber", "Elite"] and teams and cleared == 0
			and in_tree == 0 and total == 8,
		"F7 bound %s, spawned %s, cleared to %d (%d left in tree), fighters after 3 waves %d"
			% [bound, names, cleared, in_tree, total])


## Run-length summary of a list ("idle x12, walk x3").
static func _compact(list: Array) -> String:
	var out := PackedStringArray()
	var prev: Variant = null
	var n := 0
	for v in list:
		if v == prev:
			n += 1
			continue
		if prev != null:
			out.append("%s x%d" % [prev, n] if n > 1 else str(prev))
		prev = v
		n = 1
	if prev != null:
		out.append("%s x%d" % [prev, n] if n > 1 else str(prev))
	return ", ".join(out)


## Each archetype plays its Blender model (FighterVisual) instead of the
## capsule, and the model has an animation for every move in its moveset and
## for the states an enemy goes through, so nothing falls back to idle.
func _case_enemy_models() -> void:
	await _new_room()
	const STATES := [&"idle", &"walk", &"run", &"dash", &"jump", &"fall", &"landing", &"shield", &"hurt_light",
		&"hurt_heavy", &"tumble", &"knockdown", &"getup", &"grabbed", &"grab_hold", &"thrown"]
	var x := -6.0
	for arch: EnemyArchetype in [BATON, RUSHER, GRABBER, ELITE]:
		var e := _spawn(arch, x)
		x += 3.0
		await physics_frame
		var mv := e.get_node_or_null(^"ModelVisual") as FighterVisual
		var p := mv.player if mv != null else null
		var body := e.get_node(^"Visual/Body") as Node3D
		var ai := e.input as EnemyInput
		_check("%s AI distances scale with its body" % arch.display_name, ai != null
				and is_equal_approx(ai._size(), e.stats.body_scale) and is_equal_approx(e.stats.body_scale, 1.25), "")
		_check("%s plays its model, capsule hidden" % arch.display_name,
			arch.model_scene != null and p != null and not body.visible,
			"model=%s player=%s capsule visible=%s" % [arch.model_scene, p, body.visible])
		if p == null:
			continue
		var missing: Array = []
		for slot: StringName in arch.moveset.moves:
			var id := arch.moveset.moves[slot].id
			if not p.has_animation(id):
				missing.append(id)
		for s: StringName in STATES:
			if not p.has_animation(s):
				missing.append(s)
		_check("%s model has every move and state animation" % arch.display_name, missing.is_empty(),
			"missing %s" % [missing])
	var elite := room.get_tree().get_nodes_in_group(&"enemies").back() as Fighter
	var look := elite.get_node_or_null(^"Visual/EnemyLook") as EnemyLook
	_check("Elite with a model: the riot shield is the model's, no placeholder slab",
		look != null and look.get(&"_guard") == null, "guard=%s" % (look.get(&"_guard") if look else "no look"))
