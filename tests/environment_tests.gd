extends SceneTree
## Environment tests (Phase 3): launched fighters hitting other fighters (body
## hits), wall splats, kill volumes, and traps (the grab-again finisher, impact
## kills, the electrified fence, vent fan and trash compactor). Same harness
## as enemy_tests.gd: a fresh test room per case, the player on a
## ScriptedInput, enemies spawned through the room and held still with their
## own ScriptedInput unless a case needs their AI.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/environment_tests.gd
## Exit code is the number of failed cases.

const BATON := preload("res://enemies/archetypes/baton_grunt.tres")
const ELITE := preload("res://enemies/archetypes/elite.tres")

var room: Node3D
var fighter: Fighter
var dummy: Fighter
var world: CombatWorld
var input: ScriptedInput
var dummy_input: ScriptedInput
var failures := 0
var results: Array[String] = []
## Every hit this case: {attacker, target, move, shielded, tick}.
var hits: Array = []
## Every KO this case: {id, point, side, tick} (KO'd enemies are freed by the
## room, so cases keep fighter ids and weak refs, not the fighters).
var kos: Array = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	# Milestone 1: launched fighters hit other fighters
	await _case_body_hit_launches_grunt()
	await _case_body_hit_chain_cap()
	await _case_weak_hit_no_body_hit()
	await _case_body_never_hits_launcher()
	await _case_body_hit_deterministic()
	# Milestone 2: wall splats and kill volumes
	await _case_splat_vs_bounce()
	await _case_splat_drop_knockdown()
	await _case_splat_ko_grunt()
	await _case_splat_ko_rule()
	await _case_run_walls_are_plain()
	await _case_tech_beats_splat()
	await _case_kill_volume_ko()
	# Milestone 3: trap framework
	await _case_trap_finisher_ko()
	await _case_grab_again_does_nothing()
	await _case_trap_needs_finish_percent()
	await _case_spent_trap_does_nothing()
	await _case_trap_impact_ko()
	# Ledge finisher
	await _case_ledge_finisher_ko()
	await _case_ledge_needs_finish_percent()
	await _case_ledge_needs_clear_drop()
	await _case_boss_never_finished()
	# Milestone 4: the three traps
	await _case_fence_shock_then_launch()
	await _case_fan_blows_away()
	await _case_compactor_lid_slam()
	await _case_traps_in_room_and_rearm()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

## A fresh test room: player at x 0 facing right on a ScriptedInput, the
## dummy on a ScriptedInput parked on the far pillar.
func _new_room(seed := 1) -> void:
	await process_frame
	if room != null:
		root.remove_child(room)
		room.free()
	room = (load("res://scenes/test_room.tscn") as PackedScene).instantiate()
	room.room_seed = seed
	fighter = room.get_node("Fighter")
	dummy = room.get_node("Dummy")
	world = room.get_node("CombatWorld")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	dummy_input = ScriptedInput.new()
	dummy.input = dummy_input
	world.hit_landed.connect(func(a: Fighter, t: Fighter, _h: HitboxData, shielded: bool) -> void:
		hits.append({"attacker": a, "target": t, "move": t.last_hit.get("move", &""), "shielded": shielded,
			"tick": world.tick}))
	world.fighter_ko.connect(func(f: Fighter, p: Vector3, s: StringName) -> void:
		kos.append({"id": f.fighter_id, "point": p, "side": s, "tick": world.tick}))
	root.add_child(room)
	fighter.global_position = Vector3(0, 0, 0)
	fighter.facing = 1
	dummy.global_position = Vector3(-15, 3.0, 0)
	dummy.spawn_point = dummy.global_position
	hits.clear()
	kos.clear()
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


func _run(frames: int, each: Callable) -> void:
	for i in frames:
		await physics_frame
		each.call(i)


## A player test move: one hitbox in front on frames 3-5.
func _move(damage: float, angle: int, bkb: float, kbg: float) -> MoveData:
	var h := HitboxData.new()
	h.start = 3
	h.end = 5
	# Authored for a scale-1 body: divide out the player's body_scale so the
	# test hitbox keeps the same reach in the world (hitboxes scale with it).
	h.offset = Vector2(8.0, 8.0) / fighter.body_scale()
	h.radius = 5.0 / fighter.body_scale()
	h.damage = damage
	h.angle = angle
	h.base_knockback = bkb
	h.knockback_growth = kbg
	var m := MoveData.new()
	m.id = &"test_launch"
	m.total_frames = 30
	m.hitboxes = [h] as Array[HitboxData]
	return m


static func _touching(a: Fighter, b: Fighter) -> bool:
	for s in a.hurtbox_shapes():
		for t in b.hurtbox_shapes():
			if s.overlaps(t):
				return true
	return false


func _hits_on(t: Fighter, move := &"") -> Array:
	return hits.filter(func(h): return h.target == t and (move == &"" or h.move == move))


func _ko_of(id: int) -> Dictionary:
	for k in kos:
		if k.id == id:
			return k
	return {}


func _trap(node_name: String) -> Trap:
	return room.get_node(node_name) as Trap


## A temporary solid wall (StaticBody3D on layer 1) whose left face is at x,
## from the floor up 6 m.
func _wall_at(x: float) -> StaticBody3D:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 6.0, 2.0)
	shape.shape = box
	wall.add_child(shape)
	room.add_child(wall)
	wall.global_position = Vector3(x + 0.5, 3.0, 0.0)
	return wall


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


# --- Milestone 1: body hits --------------------------------------------------------------

## Player at 1 launches grunt A (at 2) hard to the right into grunt B (at 4).
## Returns per-frame rows [a.x, a.y, b.x, b.y, b.state, a hitlag, b hitlag, touching].
func _launch_into_grunt(dmg: float, angle: int, bkb: float, b_x := 4.0) -> Array:
	await _new_room()
	var a := _still(BATON, 2.0)
	var b := _still(BATON, b_x)
	fighter.global_position = Vector3(1.0, 0.0, 0.0)
	await _frames(15)
	hits.clear()
	fighter.start_move(_move(dmg, angle, bkb, 100.0))
	var rows: Array = []
	await _run(70, func(_i):
		rows.append([snappedf(a.global_position.x, 0.0001), snappedf(a.global_position.y, 0.0001),
			snappedf(b.global_position.x, 0.0001), snappedf(b.global_position.y, 0.0001), b.state,
			a.hitlag_frames, b.hitlag_frames, _touching(a, b), a.is_body_projectile()]))
	return [a, b, rows]


func _case_body_hit_launches_grunt() -> void:
	var out := await _launch_into_grunt(12.0, 15, 90.0)
	var a: Fighter = out[0]
	var b: Fighter = out[1]
	var rows: Array = out[2]
	var body := _hits_on(b, &"body_hit")
	var credited: bool = body.size() == 1 and body[0].attacker == fighter and b.last_hit.get("attacker", -1) == 0
	var tumbled := rows.any(func(r): return r[4] == &"tumble")
	var i := -1
	for k in rows.size():
		if rows[k][6] > 0:
			i = k
			break
	var both_froze: bool = i >= 0 and rows[i][5] > 0 and rows[i][6] > 0
	var moved: bool = rows[-1][2] > 4.5
	_check("Body hit: a grunt launched hard into another grunt (same team) hits and launches it, player credited",
		credited and tumbled and both_froze and moved and a.team == b.team,
		"body hits on B %d, credited to player %s, B tumbled %s, both in hitlag %s, B moved to x %.2f, B %.0f%%"
			% [body.size(), credited, tumbled, both_froze, rows[-1][2], b.percent])
	var touching := rows.filter(func(r): return r[7]).size()
	_check("Body hit: one hit per victim per launch, and the victim doesn't hit back",
		body.size() == 1 and touching >= 2 and _hits_on(a, &"body_hit").is_empty(),
		"frames touching %d, body hits on B %d, on A %d" % [touching, body.size(), _hits_on(a, &"body_hit").size()])


## Grunt A launched into grunt B (as in the body-hit test) after B already
## took `prior` body hits. Returns [b, body hits on B, B immune after].
func _chain_launch(prior: int) -> Array:
	await _new_room()
	var a := _still(BATON, 2.0)
	var b := _still(BATON, 4.0)
	fighter.global_position = Vector3(1.0, 0.0, 0.0)
	await _frames(15)
	for i in prior:
		world._count_body_hit(b)
	hits.clear()
	fighter.start_move(_move(12.0, 15, 90.0, 100.0))
	await _frames(70)
	return [b, _hits_on(b, &"body_hit").size(), world.body_hit_immune(b), _hits_on(a).size()]


func _case_body_hit_chain_cap() -> void:
	var third := await _chain_launch(2)
	var capped := await _chain_launch(3)
	var b: Fighter = capped[0]
	var start := world.tick
	while world.body_hit_immune(b) and world.tick - start < 400:
		await _frames(1)
	var waited := world.tick - start + 70  # the launch above already used 70
	_check("Body-hit chain cap: the 3rd body hit on a grunt lands and starts its cooldown; a 4th launch passes through; immune ~2 s",
		third[1] == 1 and third[2] and capped[3] == 1 and capped[1] == 0
			and absi(waited - world.rules.body_hit_cooldown) <= 20,
		"3rd hit landed %d, immune after %s; launch at cap: A hit %d, B body hits %d; immune for ~%d frames (want %d)"
			% [third[1], third[2], capped[3], capped[1], waited, world.rules.body_hit_cooldown])


func _case_weak_hit_no_body_hit() -> void:
	var out := await _launch_into_grunt(3.0, 0, 40.0, 3.0)
	var b: Fighter = out[1]
	var rows: Array = out[2]
	var touching := rows.filter(func(r): return r[7]).size()
	var projectile := rows.any(func(r): return r[8])
	_check("Body hit: a weak (non-tumble) launch slides through another grunt without hitting it",
		touching > 0 and not projectile and _hits_on(b).is_empty() and b.percent == 0.0,
		"frames touching %d, ever a projectile %s, hits on B %d" % [touching, projectile, _hits_on(b).size()])


## Melee angle 165 sends the grunt back over the player who hit it.
func _case_body_never_hits_launcher() -> void:
	await _new_room()
	var a := _still(BATON, 5.8)
	fighter.global_position = Vector3(5.0, 0.0, 0.0)
	await _frames(15)
	hits.clear()
	fighter.start_move(_move(12.0, 165, 90.0, 100.0))
	var st := {"touch": 0, "proj": 0}
	await _run(60, func(_i):
		if _touching(a, fighter) and a.is_body_projectile():
			st.proj += 1)
	_check("Body hit: a launched grunt never hits the player who launched it",
		st.proj > 0 and _hits_on(fighter).is_empty(), "frames flying through the player %d, hits on player %d"
			% [st.proj, _hits_on(fighter).size()])


func _case_body_hit_deterministic() -> void:
	var first: Array = (await _launch_into_grunt(12.0, 15, 90.0))[2]
	var second: Array = (await _launch_into_grunt(12.0, 15, 90.0))[2]
	var mismatch := -1
	for i in mismatch_range(first, second):
		if first[i] != second[i]:
			mismatch = i
			break
	_check("Body hit: same setup, same result frame for frame", mismatch == -1 and first.size() == second.size(),
		"first mismatch at %d" % mismatch)


static func mismatch_range(a: Array, b: Array) -> Array:
	return range(mini(a.size(), b.size()))


# --- Milestone 2: wall splats and kill volumes ------------------------------------------------

## `f` launched right (Melee 20 degrees) with `kb` into a wall at x 6.5, from
## x 4.5. Returns the states it went through (one per frame) and signals seen.
func _wall_launch(f: Fighter, kb: float, frames := 120, dodge_at := -1, percent := 0.0) -> Dictionary:
	_wall_at(6.5)
	f.respawn(Vector3(4.5, 0.05, 0.0))
	f.facing = -1
	await _frames(10)
	f.percent = percent
	var seen := {"states": [], "bounced": [], "splats": [], "percent_before": f.percent}
	f.bounced.connect(func(s: StringName) -> void: seen.bounced.append(s))
	f.wall_splatted.connect(func(ko: bool) -> void: seen.splats.append(ko))
	if dodge_at >= 0:
		(f.input as ScriptedInput).load_steps([[dodge_at, {}], [1, {"dodge": true}], [200, {}]])
	f.take_hit(kb, 20.0, 1, 0)
	var fw: WeakRef = weakref(f)
	await _run(frames, func(_i):
		var ff: Fighter = fw.get_ref()
		seen.states.append(ff.state if ff != null else &"freed"))
	seen["percent"] = f.percent if fw.get_ref() != null else -1.0
	return seen


func _case_splat_vs_bounce() -> void:
	await _new_room()
	var r := world.rules
	var bounce := await _wall_launch(dummy, 100.0, 40)
	await _new_room()
	var splat := await _wall_launch(dummy, 160.0, 40)
	var speed_100 := 100.0 * r.launch_speed * cos(deg_to_rad(20.0))
	var speed_160 := 160.0 * r.launch_speed * cos(deg_to_rad(20.0))
	_check("Wall splat vs bounce: below wall_splat_min_speed the Melee bounce, above it a splat",
		bounce.bounced.has(&"wall") and not bounce.states.has(&"wall_splat")
			and splat.states.has(&"wall_splat") and not splat.bounced.has(&"wall")
			and speed_100 < r.wall_splat_min_speed and speed_160 > r.wall_splat_min_speed,
		"kb 100 (%.2f u/f): bounced %s splat %s; kb 160 (%.2f u/f): splat %s bounced %s (threshold %.2f)"
			% [speed_100, bounce.bounced, bounce.states.has(&"wall_splat"), speed_160,
			splat.states.has(&"wall_splat"), splat.bounced, r.wall_splat_min_speed])


func _case_splat_drop_knockdown() -> void:
	await _new_room()
	var r := world.rules
	var seen := await _wall_launch(dummy, 160.0, 140)
	var stuck: int = seen.states.filter(func(s): return s == &"wall_splat").size()
	var after: Array = seen.states.slice(seen.states.rfind(&"wall_splat") + 1)
	var dmg := dummy.percent
	_check("Wall splat (brawler at 0%): sticks, takes bonus damage, drops into a knockdown, no KO",
		stuck >= r.wall_splat_frames and dmg > 0.0 and dmg <= r.wall_splat_damage_max
			and after.has(&"tumble") and after.has(&"knockdown") and kos.is_empty() and seen.splats == [false],
		"stuck %d frames (want >= %d incl. hitlag), bonus %.1f%%, after: %s, KOs %d"
			% [stuck, r.wall_splat_frames, dmg, _compact(after.slice(0, 40)), kos.size()])


func _case_splat_ko_grunt() -> void:
	await _new_room()
	var g := _still(BATON, 4.5)
	var gid := g.fighter_id
	await _frames(5)
	var seen := await _wall_launch(g, 160.0, 90, -1, 40.0)
	var k := _ko_of(gid)
	var splat_frames: int = seen.states.filter(func(s): return s == &"wall_splat").size()
	var at_wall: bool = not k.is_empty() and absf(k.point.x - 6.5) < 1.0 and k.side == &"right"
	_check("Wall splat KO: a grunt at 40% splatted on a wall is KO'd at the wall when the splat ends",
		seen.splats == [true] and at_wall and splat_frames >= world.rules.wall_splat_frames,
		"splats %s, KO %s at %s side %s, stuck %d frames" % [seen.splats, not k.is_empty(),
			k.get("point", Vector3.ZERO), k.get("side", &""), splat_frames])


## Playtest: run walls are plain Melee walls (no splat, no stun, no KO).
## run.tscn uses combat/run_combat_rules.tres with wall_splats off.
func _case_run_walls_are_plain() -> void:
	var run_rules: CombatRules = load("res://combat/run_combat_rules.tres")
	var scene := (load("res://scenes/run.tscn") as PackedScene).instantiate()
	var uses_it: bool = scene.get_node("CombatWorld").rules == run_rules
	scene.free()
	await _new_room()
	world.rules.wall_splats = false
	var hard := await _wall_launch(dummy, 160.0, 140)
	world.rules.wall_splats = true
	_check("Run walls: no splats (run_combat_rules.tres); a hard launch only bounces, no KO",
		uses_it and not run_rules.wall_splats and hard.bounced.has(&"wall")
			and not hard.states.has(&"wall_splat") and hard.splats.is_empty() and kos.is_empty(),
		"run scene uses it %s, wall_splats %s, bounced %s, splat %s, KOs %s"
			% [uses_it, run_rules.wall_splats, hard.bounced, hard.states.has(&"wall_splat"), kos])


## The rule: KO at stats.wall_splat_ko_percent (after the bonus) or
## stats.wall_splat_ko_speed. A fresh grunt and an elite at 60% drop instead.
func _case_splat_ko_rule() -> void:
	await _new_room()
	var g := _still(BATON, 4.5)
	await _frames(5)
	var fresh := await _wall_launch(g, 160.0, 90)
	var fresh_ko := not _ko_of(g.fighter_id).is_empty()
	await _new_room()
	var e := _still(ELITE, 4.5)
	await _frames(5)
	var elite := await _wall_launch(e, 260.0, 90, -1, 60.0)
	var elite_ko := not _ko_of(e.fighter_id).is_empty()
	await _new_room()
	var fast := _still(BATON, 4.5)
	var fast_id := fast.fighter_id
	await _frames(5)
	var fast_seen := await _wall_launch(fast, 260.0, 90)
	var fast_ko := not _ko_of(fast_id).is_empty()
	_check("Wall splat KO rule: fresh grunt and elite at 60% drop; a grunt splatted at wall_splat_ko_speed dies at 0%",
		fresh.splats == [false] and not fresh_ko and elite.splats == [false] and not elite_ko
			and fast_seen.splats == [true] and fast_ko,
		"grunt 0%%: splat %s KO %s (%.0f%%); elite 60%%: splat %s KO %s (%.0f%%); grunt 0%% at %.1f u/f: splat %s KO %s"
			% [fresh.splats, fresh_ko, fresh.percent, elite.splats, elite_ko, elite.percent,
			260.0 * world.rules.launch_speed * cos(deg_to_rad(20.0)), fast_seen.splats, fast_ko])


func _case_tech_beats_splat() -> void:
	await _new_room()
	var seen := await _wall_launch(dummy, 160.0, 40, 0)
	_check("Wall splat: a tech in the window still wall-techs (no splat, no bonus damage)",
		seen.states.has(&"wall_tech") and not seen.states.has(&"wall_splat") and dummy.percent == 0.0,
		"states %s, percent %.1f" % [_compact(seen.states), dummy.percent])


func _case_kill_volume_ko() -> void:
	await _new_room()
	var v := room.get_node_or_null("PitKillVolume") as KillVolume
	dummy.respawn(Vector3(-11.0, -5.0, 0.0))
	var start := world.tick
	await _frames(90)
	var k := _ko_of(dummy.fighter_id)
	var bottom := world.blast_zones.bottom
	var ok: bool = v != null and not k.is_empty() and k.side == &"bottom" and k.point.y > bottom + 1.0 \
		and v.rect().has_point(Vector2(k.point.x, k.point.y))
	_check("Kill volume: falling into the pit's kill volume is a KO right there (above the bottom blast line)",
		ok and fighter.kos == 0, "volume %s, KO %s at %s (blast line y %.0f), side %s"
			% [v != null, not k.is_empty(), k.get("point", Vector3.ZERO), bottom, k.get("side", &"")])


# --- Milestone 3: trap framework -------------------------------------------------------------

## Player at `px` facing `face` grabs a still grunt (at `percent`) standing
## 1.2 m in front, then (if `dthrow`) down throws `wait` frames later (or
## presses grab again if `regrab`). Optionally attacks (pummel) at
## `pummel_at`. Returns [grunt id, per-frame rows].
func _grab_play(px: float, face: int, dthrow: bool, frames := 160, wait := 18, pummel_at := -1,
		percent := 50.0, regrab := false) -> Array:
	var g := _still(BATON, px + 1.2 * face, -face)
	g.percent = percent
	var gid := g.fighter_id
	fighter.global_position = Vector3(px, 0.0, 0.0)
	fighter.facing = face
	await _frames(10)
	hits.clear()
	kos.clear()
	var second := {"y": -1.0} if dthrow else ({"grab": true} if regrab else {})
	var steps := [[1, {"grab": true}], [wait, {}], [1, second]]
	if pummel_at >= 0:
		steps.append_array([[pummel_at, {}], [1, {"attack": true}]])
	steps.append([frames, {}])
	input.load_steps(steps)
	var rows: Array = []
	var gw: WeakRef = weakref(g)
	await _run(frames, func(_i):
		var gg: Fighter = gw.get_ref()
		rows.append({"state": fighter.state, "move": fighter.current_move.id if fighter.current_move else &"",
			"g_state": gg.state if gg != null else &"gone",
			"g_pos": gg.global_position if gg != null else Vector3.ZERO,
			"g_percent": gg.percent if gg != null else -1.0,
			"g_hitlag": gg.hitlag_frames if gg != null else 0,
			"g_launch": gg.launch_vel if gg != null else Vector2.ZERO}))
	return [gid, rows]


func _case_trap_finisher_ko() -> void:
	await _new_room()
	var trap := _trap("TrashCompactor")
	var out := await _grab_play(0.0, -1, true)
	var rows: Array = out[1]
	var threw := rows.any(func(r): return r.move == &"trap_throw")
	var held := rows.any(func(r): return r.g_state == &"grabbed")
	var k := _ko_of(out[0])
	_check("Trap finisher: down throw a grunt at 50% (finish at 40%) in a trap's range = trap throw and a KO; the trap is spent",
		held and threw and not k.is_empty() and trap.state == Trap.SPENT and fighter.kos == 0,
		"held %s, trap throw %s, KO %s, trap %s" % [held, threw, not k.is_empty(), trap.state])


## Grab again next to a trap, even past the finish percent: the same frames
## as never pressing it (only a down throw finishes).
func _case_grab_again_does_nothing() -> void:
	await _new_room()
	var pressed: Array = (await _grab_play(0.0, -1, false, 120, 18, 10, 80.0, true))[1]
	await _new_room()
	var plain: Array = (await _grab_play(0.0, -1, false, 120, 18, 10, 80.0, false))[1]
	var mismatch := -1
	for i in plain.size():
		if pressed[i].state != plain[i].state or pressed[i].g_state != plain[i].g_state \
				or pressed[i].g_percent != plain[i].g_percent:
			mismatch = i
			break
	var pummeled := pressed.any(func(r): return r.move == &"pummel")
	_check("Grab again while holding (next to a trap, 80%): changes nothing (hold, pummel and release are frame-identical)",
		mismatch == -1 and pummeled and kos.is_empty() and _trap("TrashCompactor").is_armed(),
		"first mismatch at %d, pummeled %s, KOs %d" % [mismatch, pummeled, kos.size()])


## Under the finish percent, a down throw next to a trap is a plain down throw.
func _case_trap_needs_finish_percent() -> void:
	await _new_room()
	var trap := _trap("TrashCompactor")
	# Grabber in range, throwing away from the trap (so the plain throw can't
	# fly into the hazard box and set it off by impact).
	var out := await _grab_play(-1.0, 1, true, 120, 18, -1, 30.0)
	var rows: Array = out[1]
	var threw := rows.any(func(r): return r.move == &"trap_throw")
	var dthrew := rows.any(func(r): return r.move == &"dthrow")
	_check("Trap threshold: a grunt at 30% (finish at 40%) down thrown next to a trap gets a plain down throw; the trap stays armed",
		dthrew and not threw and kos.is_empty() and trap.is_armed(),
		"dthrow %s, trap throw %s, KOs %d, trap %s" % [dthrew, threw, kos.size(), trap.state])


func _case_spent_trap_does_nothing() -> void:
	await _new_room()
	var trap := _trap("TrashCompactor")
	trap.state = Trap.SPENT
	var out := await _grab_play(0.0, -1, true, 120)
	var rows: Array = out[1]
	var threw := rows.any(func(r): return r.move == &"trap_throw")
	var still_held := rows.any(func(r): return r.move == &"dthrow")  # a plain down throw instead
	# A spent trap doesn't fire on impact either.
	var g2 := _still(BATON, -1.0)
	await _frames(5)
	g2.take_hit(140.0, 30.0, -1, 0)
	await _frames(20)
	_check("Spent trap: a down throw at 50% is a plain down throw, and it doesn't fire on a tumbling enemy",
		not threw and still_held and kos.is_empty() and trap.state == Trap.SPENT,
		"trap throw %s, plain dthrow %s, KOs %d, trap %s" % [threw, still_held, kos.size(), trap.state])


## A tumbling grunt launched into the armed fence sets it off (credited to
## the launcher). A tumbling dummy (no team) doesn't.
func _case_trap_impact_ko() -> void:
	await _new_room()
	var fence := _trap("ElectricFence")
	dummy.respawn(Vector3(-3.0, 0.05, 0.0))
	await _frames(8)
	dummy.take_hit(120.0, 20.0, -1, 0)
	await _frames(40)
	var dummy_safe := fence.is_armed() and kos.is_empty()
	var g := _still(BATON, -3.0)
	var gid := g.fighter_id
	await _frames(8)
	g.take_hit(120.0, 20.0, -1, 0)
	g.start_body_launch(fighter.fighter_id)
	var st := {"credit": -1}
	world.fighter_ko.connect(func(f: Fighter, _p: Vector3, _s: StringName) -> void:
		if f.fighter_id == gid:
			st.credit = int(f.last_hit.get("attacker", -1)))
	await _frames(200)
	var k := _ko_of(gid)
	var credit: int = st.credit
	_check("Trap impact: a grunt launched into an armed fence is killed by it (player credited); the dummy isn't",
		dummy_safe and not k.is_empty() and fence.state != Trap.ARMED and credit == fighter.fighter_id,
		"dummy left it armed %s, grunt KO %s, fence %s, credit %d" % [dummy_safe, not k.is_empty(), fence.state, credit])


# --- Ledge finisher --------------------------------------------------------------------------

## Down throw a grunt at `percent` by the main floor's right ledge (x 8, a
## clear drop below). Returns [grunt id, rows, whether the cue showed].
func _ledge_play(percent: float, frames := 140) -> Array:
	var cue := {"kind": &""}
	world.tick_started.connect(func(_t: int) -> void:
		if world.finishers.has(fighter.fighter_id):
			cue.kind = world.finishers[fighter.fighter_id])
	var out := await _grab_play(6.5, 1, true, frames, 18, -1, percent)
	return [out[0], out[1], cue.kind]


func _case_ledge_finisher_ko() -> void:
	await _new_room()
	var credit := {"by": -1, "move": &""}
	world.fighter_ko.connect(func(f: Fighter, _p: Vector3, _s: StringName) -> void:
		if f != fighter:
			credit.by = int(f.last_hit.get("attacker", -1))
			credit.move = f.last_hit.get("move", &""))
	var out := await _ledge_play(70.0)
	var rows: Array = out[1]
	var threw := rows.any(func(r): return r.move == &"trap_throw")
	var r := _release_index(rows)
	var spiked: bool = r >= 0 and rows.slice(r).any(func(row): return row.g_launch.y < -3.0)
	var past: bool = r >= 0 and rows[r].g_pos.x > 8.0
	var k := _ko_of(out[0])
	_check("Ledge finisher: a grunt at 70% (finish at 60%) down thrown at a ledge is put past it and spiked down; bottom KO credited to the player; the cue showed",
		threw and past and spiked and not k.is_empty() and k.side == &"bottom" and credit.by == fighter.fighter_id
			and credit.move == &"ledge_finisher" and out[2] == &"ledge" and fighter.kos == 0,
		"finisher throw %s, past ledge %s, spiked %s, KO %s side %s at %s, credit %d (%s), cue %s"
			% [threw, past, spiked, not k.is_empty(), k.get("side", &""), k.get("point", Vector3.ZERO), credit.by,
				credit.move, out[2]])


func _case_ledge_needs_finish_percent() -> void:
	await _new_room()
	var out := await _ledge_play(50.0, 100)
	var rows: Array = out[1]
	var threw := rows.any(func(r): return r.move == &"trap_throw")
	var dthrew := rows.any(func(r): return r.move == &"dthrow")
	_check("Ledge threshold: a grunt at 50% (finish at 60%) down thrown at a ledge gets a plain down throw; no cue",
		dthrew and not threw and kos.is_empty() and out[2] == &"",
		"dthrow %s, finisher %s, KOs %d, cue %s" % [dthrew, threw, kos.size(), out[2]])


## Solid ground under the drop: not a kill ledge. Far from any ledge: plain.
func _case_ledge_needs_clear_drop() -> void:
	await _new_room()
	var shelf := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 1.0, 2.0)
	shape.shape = box
	shelf.add_child(shape)
	room.add_child(shelf)
	shelf.global_position = Vector3(10.0, -4.0, 0.0)
	var out := await _ledge_play(90.0, 100)
	var shelf_rows: Array = out[1]
	var shelf_finisher := shelf_rows.any(func(r): return r.move == &"trap_throw")
	await _new_room()
	var mid: Array = (await _grab_play(3.0, 1, true, 100, 18, -1, 90.0))[1]
	var mid_finisher := mid.any(func(r): return r.move == &"trap_throw")
	_check("Ledge finisher needs a clear drop (ground under the ledge = plain down throw) and the grabber at the ledge (mid-stage = plain)",
		not shelf_finisher and not mid_finisher and shelf_rows.any(func(r): return r.move == &"dthrow"),
		"finisher over a shelf %s, mid-stage %s" % [shelf_finisher, mid_finisher])


## Bosses and players have no finish percent: never finished.
func _case_boss_never_finished() -> void:
	await _new_room()
	var boss_stats := load("res://fighter/brawler_stats.tres") as FighterStats
	var grunt_stats := load("res://enemies/stats/grunt_stats.tres") as FighterStats
	_check("Finish percents: grunts 40% trap / 60% ledge; the brawler stats (player, placeholder boss) never",
		boss_stats.trap_finish_percent < 0.0 and boss_stats.ledge_finish_percent < 0.0
			and grunt_stats.trap_finish_percent == 40.0 and grunt_stats.ledge_finish_percent == 60.0,
		"brawler %.0f / %.0f, grunt %.0f / %.0f" % [boss_stats.trap_finish_percent, boss_stats.ledge_finish_percent,
			grunt_stats.trap_finish_percent, grunt_stats.ledge_finish_percent])


# --- Milestone 4: the three traps -----------------------------------------------------------

## Index of the first row where the trap throw released (the victim left the hold).
static func _release_index(rows: Array) -> int:
	for i in range(1, rows.size()):
		if rows[i - 1].g_state == &"grabbed" and rows[i].g_state != &"grabbed":
			return i
	return -1


func _case_fence_shock_then_launch() -> void:
	await _new_room()
	var fence := _trap("ElectricFence")
	var out := await _grab_play(-3.0, -1, true, 260)
	var rows: Array = out[1]
	var r := _release_index(rows)
	var frozen := 0
	if r >= 0:
		for i in range(r, rows.size()):
			if rows[i].g_hitlag <= 0:
				break
			frozen += 1
	var still: bool = r >= 0 and rows[r].g_pos.distance_to(rows[r + frozen - 1].g_pos) < 0.001
	var launched: bool = r >= 0 and r + frozen + 2 < rows.size() and rows[r + frozen + 1].g_launch.length() > 5.0 \
		and rows[r + frozen + 1].g_launch.y > 0.0
	var k := _ko_of(out[0])
	_check("Electrified fence: the shock freezes the victim (long hitlag), then launches it up and away; KO",
		frozen >= fence.victim_hitlag - 1 and still and launched and not k.is_empty() and fence.state == Trap.SPENT,
		"frozen %d frames (fence %d), still %s, launched %s, KO %s (%s), fence %s"
			% [frozen, fence.victim_hitlag, still, launched, not k.is_empty(), k.get("side", &""), fence.state])


func _case_fan_blows_away() -> void:
	await _new_room()
	var fan := _trap("VentFan")
	var fence := _trap("ElectricFence")
	var out := await _grab_play(-5.0, -1, true, 160)
	var rows: Array = out[1]
	var r := _release_index(rows)
	var lv: Vector2 = Vector2.ZERO
	for i in range(maxi(r, 0), rows.size()):
		if rows[i].g_launch.length() > 0.0:
			lv = rows[i].g_launch
			break
	var flat := lv.x > 8.0 and absf(lv.y) < lv.x * 0.35
	var k := _ko_of(out[0])
	_check("Vent fan: the victim is blown away flat along the fan's facing and KO'd off the side; the fence next to it is untouched",
		flat and not k.is_empty() and k.side == &"right" and fan.state != Trap.ARMED and fence.is_armed(),
		"first launch %s, KO %s side %s at %s, fan %s, fence %s"
			% [lv, not k.is_empty(), k.get("side", &""), k.get("point", Vector3.ZERO), fan.state, fence.state])


func _case_compactor_lid_slam() -> void:
	await _new_room()
	var trap := _trap("TrashCompactor") as TrashCompactor
	var out := await _grab_play(0.0, -1, true, 100)
	var rows: Array = out[1]
	var r := _release_index(rows)
	var k := _ko_of(out[0])
	var held_in := true
	var inside := Vector3(trap.global_position.x + trap.absorb_point.x, trap.absorb_point.y, 0.0)
	for i in range(r, mini(r + trap.ko_delay - 1, rows.size())):
		if rows[i].g_state == &"ko" or rows[i].g_pos.distance_to(inside) > 0.01:
			held_in = false
	var lid := trap.lid_angle()
	_check("Trash compactor: the victim is pulled in and held while the lid slams; KO when it shuts",
		r >= 0 and held_in and not k.is_empty() and k.side == &"bottom" and absf(k.point.x - inside.x) < 0.01
			and is_zero_approx(lid),
		"held in %s for %d frames, KO %s side %s at %s, lid %.0f deg" % [held_in, trap.ko_delay, not k.is_empty(),
			k.get("side", &""), k.get("point", Vector3.ZERO), lid])


func _case_traps_in_room_and_rearm() -> void:
	await _new_room()
	var names := ["VentFan", "ElectricFence", "TrashCompactor"]
	var placed := true
	for n in names:
		var t := _trap(n)
		placed = placed and t != null and absf(t.global_position.y) < 0.01 and absf(t.global_position.x) < 8.0 \
			and not t.range_rect().has_point(Vector2(0.0, 0.5)) and t.is_armed()
	for n in names:
		_trap(n).state = Trap.SPENT
	room._want_reset = true
	await _frames(2)
	var rearmed := names.all(func(n): return _trap(n).is_armed())
	var actions: Dictionary = InputBindings.ACTIONS
	_check("Test room: fan, fence and compactor stand on the main floor, clear of the spawn; R re-arms them",
		placed and rearmed and actions.has("debug_reset"), "placed %s, re-armed %s" % [placed, rearmed])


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
