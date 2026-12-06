extends SceneTree
## Run tests: the run's data layer (RunState, items and slots, offers, the
## wave plan) and, as Phase 4 grows, side barriers, the arena grid and run flow.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/run_tests.gd
## Exit code is the number of failed cases.

const RULES := preload("res://run/run_rules.tres")
const POOL := preload("res://run/item_pool.tres")
const JAX_STATS := preload("res://fighter/brawler_stats.tres")
const SETS: Array[ArenaSet] = [preload("res://run/arenas/set_docks.tres"), preload("res://run/arenas/set_rooftops.tres")]
## Highest a standing jump plus double jump reaches with base stats (m), less
## a margin: top exits must sit within this of a surface below them.
const JUMP_REACH := 5.2

var failures := 0
var results: Array[String] = []
var room: Node3D
var fighter: Fighter
var dummy: Fighter
var world: CombatWorld
var input: ScriptedInput
## Every KO during the current case: {id, side, point}.
var kos: Array = []


func _initialize() -> void:
	room = (load("res://scenes/test_room.tscn") as PackedScene).instantiate()
	fighter = room.get_node("Fighter")
	dummy = room.get_node("Dummy")
	world = room.get_node("CombatWorld")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	dummy.input = ScriptedInput.new()
	world.fighter_ko.connect(func(f: Fighter, point: Vector3, side: StringName) -> void:
		kos.append({"id": f.fighter_id, "side": side, "point": point}))
	root.add_child(room)
	_run_all.call_deferred()


func _run_all() -> void:
	_case_run_state_roundtrip()
	_case_cell_seeds()
	_case_item_data()
	_case_slots_and_replace()
	_case_instant_items()
	_case_offers()
	_case_no_duplicate_stat_items()
	_case_wave_plan_seeded()
	_case_wave_plan_scales_with_waves_cleared()
	_case_damage_mult_stat()
	_case_arena_data()
	_case_arena_build()
	_case_unlocks_file()
	_case_dressing()
	_case_prop_kits()
	await _case_body_scale()
	await _case_barrier_blocks_movement()
	await _case_barrier_kos_in_hitstun()
	await _case_barrier_kos_player_too()
	await _case_barrier_no_zap_lock()
	await _case_barrier_throw_exploit()
	await _case_barrier_ko_during_cooldown()
	await _case_open_barrier_is_an_exit()
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


func _rng(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r


# --- Run state ------------------------------------------------------------------

func _case_run_state_roundtrip() -> void:
	var r := RunState.create(1234, RULES)
	r.enter(Vector2i(1, 0))
	r.record_clear(2)
	r.enter(Vector2i(1, 1))
	r.percent = 42.5
	r.items.append(&"feather_pack")
	r.enemies_kod = 7
	var copy := RunState.from_dict(JSON.parse_string(JSON.stringify(r.to_dict())))
	_check("run state: starts with rules' stocks and slots", RunState.create(1, RULES).stocks == RULES.start_stocks
			and RunState.create(1, RULES).slots == RULES.start_slots, "3 stocks, 4 slots")
	_check("run state: survives JSON", copy.to_dict() == r.to_dict(), str(copy.to_dict()))
	_check("run state: cleared and visited cells", copy.is_cleared(Vector2i(1, 0)) and not copy.is_cleared(Vector2i(1, 1))
			and copy.visited.size() == 3 and copy.cell == Vector2i(1, 1), str(copy.visited))
	_check("run state: waves and sets counted", copy.waves_cleared == 2 and copy.sets_cleared == 1, "")


func _case_cell_seeds() -> void:
	var a := RunState.create(99, RULES)
	var b := RunState.create(99, RULES)
	var c := RunState.create(100, RULES)
	var same := a.cell_seed(Vector2i(2, 1), 0) == b.cell_seed(Vector2i(2, 1), 0)
	var differ := a.cell_seed(Vector2i(2, 1), 0) != c.cell_seed(Vector2i(2, 1), 0) \
			and a.cell_seed(Vector2i(2, 1), 0) != a.cell_seed(Vector2i(1, 2), 0) \
			and a.cell_seed(Vector2i(2, 1), 0) != a.cell_seed(Vector2i(2, 1), 1) \
			and a.cell_seed(Vector2i(2, 1), 0, 0) != a.cell_seed(Vector2i(2, 1), 0, 1)
	_check("cell seeds: same run seed, same cell = same seed", same, "")
	_check("cell seeds: differ by run, cell, salt and visit", differ, "")


# --- Items ----------------------------------------------------------------------

func _case_item_data() -> void:
	var ids := {}
	var ok := true
	for i in POOL.items:
		if i.id == &"" or ids.has(i.id) or i.display_name == "" or i.description == "":
			ok = false
		ids[i.id] = true
		for key: StringName in i.stat_mult.keys() + i.stat_add.keys():
			if not key in JAX_STATS:
				ok = false
				results.append("    unknown stat %s on %s" % [key, i.id])
	_check("items: unique ids, names, descriptions, real stats", ok and POOL.items.size() >= 10, "%d items" % POOL.items.size())
	for need: StringName in [&"first_aid", &"feather_pack", &"lead_boots", &"grip_sneakers", &"brass_knuckles",
			&"jet_booster", &"extra_life", &"extra_slot"]:
		_check("items: has %s" % need, POOL.find(need) != null, "")
	var base_gravity: float = JAX_STATS.gravity
	var base_jumps: int = JAX_STATS.air_jumps
	var run := RunState.create(1, RULES)
	run.items.append(&"feather_pack")
	run.items.append(&"feather_pack")
	run.items.append(&"jet_booster")
	var s := POOL.stats_for(JAX_STATS, run)
	_check("items: stacks multiply", is_equal_approx(s.gravity, JAX_STATS.gravity * 0.85 * 0.85),
			"gravity %.4f -> %.4f" % [JAX_STATS.gravity, s.gravity])
	_check("items: int stats stay ints", s.air_jumps == JAX_STATS.air_jumps + 1 and typeof(s.air_jumps) == TYPE_INT,
			"air_jumps %d" % s.air_jumps)
	_check("items: base stats untouched", JAX_STATS.gravity == base_gravity and JAX_STATS.air_jumps == base_jumps, "")


func _case_slots_and_replace() -> void:
	var run := RunState.create(1, RULES)
	var feather := POOL.find(&"feather_pack")
	var boots := POOL.find(&"lead_boots")
	for k in 4:
		POOL.take(feather if k % 2 == 0 else boots, run)
	_check("slots: four items fill four slots", run.items.size() == 4 and run.slots_full(), str(run.items))
	var knuckles := POOL.find(&"brass_knuckles")
	var refused := not POOL.take(knuckles, run)
	_check("slots: full slots refuse without a replace", refused and run.items.size() == 4 and run.count_of(&"brass_knuckles") == 0, "")
	var ok := POOL.take(knuckles, run, 1)
	_check("slots: replace swaps the chosen slot", ok and run.items[1] == &"brass_knuckles" and run.items.size() == 4,
			str(run.items))
	POOL.take(POOL.find(&"extra_slot"), run)
	_check("slots: extra slot adds one, takes none", run.slots == 5 and run.items.size() == 4 and not run.slots_full(), "")
	_check("slots: then a fifth item fits", POOL.take(feather, run) and run.items.size() == 5, "")


func _case_instant_items() -> void:
	var run := RunState.create(1, RULES)
	run.percent = 50.0
	POOL.take(POOL.find(&"first_aid"), run)
	_check("instant: healing lowers carried %", is_equal_approx(run.percent, 20.0) and run.items.is_empty(), "%.1f" % run.percent)
	POOL.take(POOL.find(&"med_kit"), run)
	_check("instant: healing stops at 0", run.percent == 0.0, "")
	POOL.take(POOL.find(&"extra_life"), run)
	_check("instant: extra stock", run.stocks == RULES.start_stocks + 1 and run.items.is_empty(), "")
	for k in 4:
		run.items.append(&"lead_boots")
	_check("instant: works with full slots", POOL.take(POOL.find(&"first_aid"), run), "")


## Playtest: duplicate stat items stacked into broken builds. Every stat
## item is one per run: once held it's never offered again.
func _case_no_duplicate_stat_items() -> void:
	var run := RunState.create(5, RULES)
	var held: Array[StringName] = [&"brass_knuckles", &"jet_booster", &"feather_pack"]
	for id in held:
		POOL.take(POOL.find(id), run)
	var dupes := 0
	var rng := _rng(9)
	for i in 300:
		for it in POOL.offer(rng, RULES.offer_count, run):
			if it.id in held:
				dupes += 1
	var all_one := POOL.items.all(func(it: ItemData) -> bool: return it.is_instant() or it.max_stacks == 1)
	_check("items: every stat item is one per run; held ones are never offered", dupes == 0 and all_one,
		"%d duplicate offers in 300, all stat items max 1: %s" % [dupes, all_one])


func _case_offers() -> void:
	var run := RunState.create(5, RULES)
	var a := POOL.offer(_rng(77), RULES.offer_count, run)
	var b := POOL.offer(_rng(77), RULES.offer_count, run)
	var ids_a := a.map(func(i: ItemData) -> StringName: return i.id)
	var ids_b := b.map(func(i: ItemData) -> StringName: return i.id)
	_check("offers: three different items", a.size() == 3 and ids_a[0] != ids_a[1] and ids_a[1] != ids_a[2]
			and ids_a[0] != ids_a[2], str(ids_a))
	_check("offers: same seed, same offer", ids_a == ids_b, str(ids_b))
	for k in 3:
		run.items.append(&"feather_pack")
	var never := true
	for s in 200:
		for i in POOL.offer(_rng(s), 3, run):
			if i.id == &"feather_pack":
				never = false
	_check("offers: maxed items aren't offered", never, "feather_pack max 3")
	var taken := {&"extra_life": 2}
	var no_life := true
	for s in 200:
		for i in POOL.offer(_rng(s), 3, run, taken):
			if i.id == &"extra_life":
				no_life = false
	_check("offers: instant items count what was taken", no_life, "extra_life max 2")


# --- Waves ----------------------------------------------------------------------

func _names(waves: Array) -> Array:
	var out := []
	for w: Array in waves:
		out.append(w.map(func(a: EnemyArchetype) -> String: return a.resource_name))
	return out


func _case_wave_plan_seeded() -> void:
	var a := WavePlan.build(RULES, 3, _rng(11))
	var b := WavePlan.build(RULES, 3, _rng(11))
	_check("waves: same seed and waves cleared = same set", str(_names(a)) == str(_names(b)), str(_names(a)))
	_check("waves: 2 waves early", a.size() == RULES.waves_early, "%d" % a.size())
	var late := WavePlan.build(RULES, RULES.late_from_waves, _rng(11))
	_check("waves: 3 waves late", late.size() == RULES.waves_late, "%d" % late.size())
	var nonempty := true
	for w: Array in a + late:
		if w.is_empty() or w.size() > RULES.max_wave_size:
			nonempty = false
	_check("waves: every wave has 1..max enemies", nonempty, "")
	var fresh := WavePlan.build(RULES, 0, _rng(3))
	var only_batons := true
	for w: Array in fresh:
		for e: EnemyArchetype in w:
			if e.resource_name != "baton_grunt":
				only_batons = false
	_check("waves: first fight is baton grunts only", only_batons, str(_names(fresh)))


func _case_wave_plan_scales_with_waves_cleared() -> void:
	var count_early := 0
	var count_late := 0
	var elites_early := 0
	var elites_late := 0
	var aggr_early := 0.0
	var aggr_late := 0.0
	for s in 40:
		for w: Array in WavePlan.build(RULES, 0, _rng(s)):
			count_early += w.size()
			for e: EnemyArchetype in w:
				elites_early += int(e.stats.front_guard)
				aggr_early = maxf(aggr_early, e.aggression)
		for w: Array in WavePlan.build(RULES, 20, _rng(s)):
			count_late += w.size()
			for e: EnemyArchetype in w:
				elites_late += int(e.stats.front_guard)
				aggr_late = maxf(aggr_late, e.aggression)
	_check("difficulty: more enemies after 20 waves", count_late > count_early * 1.5, "%d vs %d" % [count_early, count_late])
	_check("difficulty: elites appear later, never at first", elites_early == 0 and elites_late > 0,
			"%d vs %d" % [elites_early, elites_late])
	_check("difficulty: AI more aggressive", aggr_late > aggr_early, "%.2f vs %.2f" % [aggr_early, aggr_late])
	var base := preload("res://enemies/archetypes/baton_grunt.tres")
	_check("difficulty: archetype files untouched", is_equal_approx(base.aggression, 0.45), "%.2f" % base.aggression)
	# Playtest: enemies barely launched the player. Run enemies hit harder,
	# more with waves cleared, capped; the shared stats file is untouched.
	var e0: EnemyArchetype = WavePlan.build(RULES, 0, _rng(1))[0][0]
	var e40: EnemyArchetype = WavePlan.build(RULES, 40, _rng(1))[0][0]
	var k0 := e0.stats.knockback_dealt_mult
	var k40 := e40.stats.knockback_dealt_mult
	_check("difficulty: enemy knockback x1.2 at the start, grows with waves, capped at x1.5",
		is_equal_approx(k0, RULES.knockback_base_mult) and is_equal_approx(k40, RULES.knockback_max_mult)
			and is_equal_approx(base.stats.knockback_dealt_mult, 1.0), "%.2f -> %.2f (file %.2f)" % [k0, k40, base.stats.knockback_dealt_mult])


# --- Stat hooks -----------------------------------------------------------------

func _case_damage_mult_stat() -> void:
	var s: FighterStats = JAX_STATS.duplicate()
	_check("stats: damage and knockback dealt default to 1", s.damage_dealt_mult == 1.0 and s.knockback_dealt_mult == 1.0, "")


# --- Arenas ---------------------------------------------------------------------

## Surfaces you can stand on in `l`: (left x, right x, top y).
func _surfaces(l: ArenaLayout) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for r in l.floor_blocks:
		out.append(Vector3(r.position.x, r.end.x, r.end.y))
	if l.hatch.size != Vector2.ZERO:
		out.append(Vector3(l.hatch.position.x, l.hatch.end.x, l.hatch.end.y))
	for p in l.platforms:
		out.append(Vector3(p.x - p.z * 0.5, p.x + p.z * 0.5, p.y))
	return out


## True if feet at `p` stand on (or just above) a surface of `l`.
func _on_surface(l: ArenaLayout, p: Vector2) -> bool:
	for s in _surfaces(l):
		if p.x >= s.x and p.x <= s.y and p.y >= s.z - 0.01 and p.y <= s.z + 0.2:
			return true
	return false


## True if something to stand on sits under `p` (for drop-in entries).
func _surface_below(l: ArenaLayout, p: Vector2) -> bool:
	for s in _surfaces(l):
		if p.x >= s.x and p.x <= s.y and s.z <= p.y:
			return true
	return false


func _case_arena_data() -> void:
	var ids := {}
	var total := 0
	for set in SETS:
		_check("arena set %s: name and 3+ layouts" % set.id, set.display_name != "" and set.layouts.size() >= 3,
				"%d layouts" % set.layouts.size())
		for l in set.layouts:
			total += 1
			var bad: Array[String] = []
			if ids.has(l.id):
				bad.append("duplicate id")
			ids[l.id] = true
			var inner := l.half_width - 0.4
			for p in l.enemy_spawns:
				if absf(p.x) > inner or not _on_surface(l, p):
					bad.append("spawn %s" % p)
			for e in [l.entry_left, l.entry_right, l.entry_bottom]:
				if absf(e.x) > inner or not _on_surface(l, e):
					bad.append("entry %s" % e)
			if absf(l.entry_top.x) > inner or not _surface_below(l, l.entry_top):
				bad.append("top entry %s" % l.entry_top)
			if not (l.entry_left.x < -l.half_width + 2.5 and l.entry_right.x > l.half_width - 2.5):
				bad.append("side entries not by their edges")
			if l.hatch.size != Vector2.ZERO and not (l.entry_bottom.x >= l.hatch.position.x
					and l.entry_bottom.x <= l.hatch.end.x):
				bad.append("bottom entry not on the hatch")
			if l.enemy_spawns.size() < 4:
				bad.append("fewer than 4 spawns")
			# The floor runs past both barriers so open side exits have ground.
			var left_ok := false
			var right_ok := false
			for r in l.floor_blocks:
				left_ok = left_ok or (r.position.x <= -l.half_width - 1.5 and is_zero_approx(r.end.y))
				right_ok = right_ok or (r.end.x >= l.half_width + 1.5 and is_zero_approx(r.end.y))
			if not (left_ok and right_ok):
				bad.append("floor doesn't reach past the barriers")
			# Top exit: inside the camera, reachable from a surface under it.
			var cam := l.camera_bounds
			if not cam.encloses(l.top_exit):
				bad.append("top exit outside the camera")
			var reach := false
			for s in _surfaces(l):
				var overlap := s.x < l.top_exit.end.x and s.y > l.top_exit.position.x
				if overlap and l.top_exit.position.y - s.z <= JUMP_REACH and l.top_exit.position.y > s.z + 1.5:
					reach = true
			if not reach:
				bad.append("top exit out of jump reach")
			if cam.position.x > -l.half_width - 2.0 or cam.end.x < l.half_width + 2.0:
				bad.append("camera doesn't show past the barriers")
			_check("arena %s: valid layout" % l.id, bad.is_empty(), ", ".join(bad) if not bad.is_empty() else "ok")
	_check("arenas: 6+ layouts in 2+ sets", total >= 6 and SETS.size() >= 2, "%d" % total)


func _case_arena_build() -> void:
	var l: ArenaLayout = SETS[0].layouts[1]  # docks_pit: a pit and a split floor
	var a := Arena.new()
	a.build(l, SETS[0])
	a.position = Vector3(0, 200, 0)  # out of the test room's way while it exists
	var ledges: Array = []
	var blocks := 0
	var plats := 0
	for c in a.get_children():
		if c is Ledge:
			ledges.append([snappedf(c.position.x, 0.01), c.facing_out])
		elif c is StaticBody3D:
			blocks += 1
		elif c is Platform:
			plats += 1
	ledges.sort()
	root.add_child(a)
	_check("arena build: ledges only at the pit edges", str(ledges) == str([[-5.0, 1], [5.0, -1]]), str(ledges))
	_check("arena build: blocks, lid, platforms, trap, barriers", blocks == l.floor_blocks.size() + 1
			and plats == l.platforms.size() and a.traps().size() == 1 and a.left_barrier.side == -1
			and is_equal_approx(a.right_barrier.line_x(), 11.0), "%d blocks, %d platforms" % [blocks, plats])
	a.set_exits(false, true, false)
	var o := Vector3(0, 200, 0)
	_check("arena exits: right open, walk out", a.exit_taken(o + Vector3(12.0, 0.05, 0), false) == &"right"
			and a.exit_taken(o + Vector3(-12.0, 0.05, 0), false) == &"", "")
	_check("arena exits: top only when open", a.exit_taken(o + Vector3(0, 10.5, 0), false) == &""
			and a.exit_taken(o + Vector3(0, 10.5, 0), true) == &"top", "")
	_check("arena exits: hatch closed = solid lid", not a.is_hatch_open()
			and a.exit_taken(o + Vector3(-8.5, -1.5, 0), true) == &"", "")
	a.set_hatch_open(true)
	_check("arena exits: open hatch is a platform, falling through = bottom", a.is_hatch_open()
			and a.get_node_or_null(^"HatchPlatform") != null and a.get_node_or_null(^"HatchLid") == null
			and a.exit_taken(o + Vector3(-8.5, -1.5, 0), true) == &"bottom", "")
	a.set_hatch_open(false)
	root.remove_child(a)
	a.free()


## The dressing is visual only and the same every time for a layout.
func _dressing_sig(l: ArenaLayout, s: ArenaSet) -> Array:
	var a := Arena.new()
	a.build(l, s)
	var out := []
	var bodies := 0
	var caps := 0
	var ledges := 0
	for n in a.find_children("*", "", true, false):
		if n is CollisionObject3D and a.dressing.is_ancestor_of(n):
			bodies += 1
		if n.name.begins_with("LedgeCap"):
			caps += 1
		if n is Ledge:
			ledges += 1
	for n in a.dressing.get_children():
		if n is Node3D:
			out.append(snapped((n as Node3D).position, Vector3(0.001, 0.001, 0.001)))
	var sig := [out.size(), str(out.slice(0, 40)), bodies, caps, ledges]
	a.free()
	return sig


func _case_dressing() -> void:
	for set in SETS:
		var l: ArenaLayout = set.layouts[1]
		var a := _dressing_sig(l, set)
		var b := _dressing_sig(l, set)
		_check("dressing %s: built, no collision" % l.id, a[0] > 50 and a[2] == 0, "%d pieces" % a[0])
		_check("dressing %s: same every time" % l.id, str(a) == str(b), "")
		_check("dressing %s: every ledge has a hazard cap" % l.id, a[3] == a[4], "%d caps, %d ledges" % [a[3], a[4]])


## Every kit piece the game places exists in its exported .glb, and the
## boss stage shows the platform model in place of the floor box (whose
## collision stays).
func _case_prop_kits() -> void:
	var wanted := {
		&"barrier": [&"Pylon", &"Plate", &"Arrow"],
		&"rooftop": [&"Catwalk"],
		&"docks": [&"Warehouse", &"Crane", &"ContainerBlue", &"ContainerRust", &"ContainerGreen",
			&"ContainerOpen", &"LampPost", &"Bollard", &"Crate", &"CrateSteel", &"Rocks", &"Catwalk"],
		&"boss": [&"BossPlatform", &"Tower", &"Speakers", &"Searchlight", &"Billboard"],
	}
	for p in ArenaDressing.ROOF_PROPS:
		wanted[&"rooftop"].append(p[0])
	var missing: Array[String] = []
	for kit: StringName in wanted:
		for piece: StringName in wanted[kit]:
			var n := PropKit.piece(kit, piece)
			if n == null:
				missing.append("%s/%s" % [kit, piece])
			else:
				n.free()
	_check("prop kits: every placed piece exists", missing.is_empty(), ", ".join(missing))
	var boss_set: ArenaSet = load("res://run/arenas/set_boss.tres")
	var a := Arena.new()
	a.build(boss_set.layouts[0], boss_set)
	var plat := a.dressing.get_node_or_null(^"BossPlatform")
	var shown := 0
	var solid := 0
	for n in a.get_children():
		if n is StaticBody3D:
			solid += 1
			for c in n.get_children():
				if c is MeshInstance3D and (c as MeshInstance3D).visible:
					shown += 1
	_check("boss stage: platform model, floor box hidden, collision kept",
			plat != null and shown == 0 and solid == 1, "model %s, %d boxes shown, %d bodies" % [plat != null, shown, solid])
	a.free()


# --- Unlocks --------------------------------------------------------------------

func _case_unlocks_file() -> void:
	var path := "user://test_unlocks.json"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check("unlocks: nothing without a file", Unlocks.unlocked(path).is_empty(), "")
	var first := Unlocks.unlock(&"sparring_bot", path)
	var again := Unlocks.unlock(&"sparring_bot", path)
	var d := Unlocks.load_file(path)
	_check("unlocks: unlock saves once", first and not again and Unlocks.is_unlocked(&"sparring_bot", path)
			and (d.unlocked as Array).size() == 1, str(d))
	_check("unlocks: file is versioned", int(d.version) == Unlocks.VERSION, str(d))
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("not json")
	f.close()
	_check("unlocks: a broken file reads as empty", Unlocks.unlocked(path).is_empty(), "")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- Body scale -----------------------------------------------------------------

## FighterStats.body_scale grows the whole body together (hurtboxes, own
## hitboxes, shield, capsule, model) and leaves speeds alone.
func _case_body_scale() -> void:
	await _place(0.0, 4.0)
	var big: FighterStats = fighter.stats
	var small: FighterStats = big.duplicate()
	small.body_scale = 1.0
	var s := big.body_scale
	_check("body scale: Jax and enemies are 1.25x", is_equal_approx(s, 1.25), "%.2f" % s)
	var hb_big := fighter.hurtbox_shapes()
	var cap_big := ((fighter.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D).height
	var jab: HitboxData = fighter.moveset.get_move(&"jab_1").hitboxes[0]
	var hit_big := fighter.hitbox_shape(jab)
	var shield_big := fighter.shield_shape().radius
	fighter.stats = small
	fighter.apply_body_scale()
	var hb_small := fighter.hurtbox_shapes()
	var cap_small := ((fighter.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D).height
	var hit_small := fighter.hitbox_shape(jab)
	var shield_small := fighter.shield_shape().radius
	var p := Vector2(fighter.global_position.x, fighter.global_position.y) / Fighter.UNIT
	_check("body scale: hurtboxes scale about the feet", is_equal_approx(hb_big[0].radius, hb_small[0].radius * s)
			and (hb_big[0].b - p).is_equal_approx((hb_small[0].b - p) * s), "")
	_check("body scale: own hitboxes reach further", is_equal_approx(hit_big.radius, hit_small.radius * s)
			and (hit_big.a - p).is_equal_approx((hit_small.a - p) * s), "")
	_check("body scale: shield and capsule scale", is_equal_approx(shield_big, shield_small * s)
			and is_equal_approx(cap_big, cap_small * s), "capsule %.2f vs %.2f" % [cap_big, cap_small])
	# Same walk speed at either size.
	input.load_steps([[40, {"x": 1.0}]])
	await _frames(40)
	var run_small := fighter.vel.x
	fighter.stats = big
	fighter.apply_body_scale()
	await _place(0.0, 4.0)
	input.load_steps([[40, {"x": 1.0}]])
	await _frames(40)
	_check("body scale: movement speed unchanged", is_equal_approx(fighter.vel.x, run_small), "%.3f vs %.3f"
			% [fighter.vel.x, run_small])
	input.load_steps([])
	await _frames(30)


# --- Side barriers --------------------------------------------------------------

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


## Barriers at x = -5 and x = +5 (left and right edges of a small arena).
func _barriers() -> Array[SideBarrier]:
	var out: Array[SideBarrier] = []
	for side in [-1, 1]:
		var b := SideBarrier.new()
		b.side = side
		b.position = Vector3(5.0 * side, 0.0, 0.0)
		room.add_child(b)
		out.append(b)
	return out


func _clear_barriers(bs: Array[SideBarrier]) -> void:
	for b in bs:
		room.remove_child(b)
		b.free()


func _place(px: float, dx: float) -> void:
	input.load_steps([])
	fighter.respawn(Vector3(px, 0.05, 0))
	dummy.respawn(Vector3(dx, 0.05, 0))
	fighter.invincible_frames = 0
	dummy.invincible_frames = 0
	await _frames(10)
	kos.clear()


func _case_barrier_blocks_movement() -> void:
	var bs := _barriers()
	await _place(2.0, -3.0)
	input.load_steps([[90, {"x": 1.0}]])
	await _frames(90)
	var x_run := fighter.global_position.x
	var limit := bs[1].limit_x()
	_check("barrier: running stops at the barrier", x_run <= limit + 0.001 and x_run > limit - 0.3 and kos.is_empty(),
			"x %.2f, limit %.2f" % [x_run, limit])
	input.load_steps([[1, {"x": 1.0, "jump": true}], [60, {"x": 1.0}]])
	await _frames(40)
	_check("barrier: jumping into it is blocked too", fighter.global_position.x <= limit + 0.001 and kos.is_empty(),
			"x %.2f" % fighter.global_position.x)
	await _frames(40)
	_clear_barriers(bs)


## Launches the dummy right into the barrier at x = 5 and watches for 60
## frames. Returns {ko, shocks, max_x, percent, launch_x}.
func _launch_dummy(kb: float, start_percent: float) -> Dictionary:
	await _place(-3.0, 3.5)
	dummy.percent = start_percent
	var shocks: Array = []
	var cb := func(side: int, ko: bool) -> void: shocks.append([side, ko])
	dummy.barrier_shocked.connect(cb)
	dummy.take_hit(kb, 45.0, 1, 0, 0.0)
	var max_x := -100.0
	var after_launch := 0.0
	for i in 60:
		await _frames(1)
		max_x = maxf(max_x, dummy.global_position.x)
		if not shocks.is_empty() and after_launch == 0.0:
			after_launch = dummy.launch_vel.x
		if not kos.is_empty():
			break
	dummy.barrier_shocked.disconnect(cb)
	return {"ko": not kos.is_empty(), "k": kos[0] if not kos.is_empty() else {}, "shocks": shocks, "max_x": max_x,
			"percent": dummy.percent, "launch_x": after_launch}


## A weak launch into a barrier zaps and bounces back: damage, no KO.
func _case_barrier_kos_in_hitstun() -> void:
	var bs := _barriers()
	var r := await _launch_dummy(60.0, 0.0)  # ~1.8 units/frame, under barrier_ko_speed
	_check("barrier: weak launch bounces off, no KO", not r.ko and r.shocks == [[1, false]]
			and r.max_x <= bs[1].limit_x() + 0.001, str(r))
	_check("barrier: the zap deals damage and turns the launch around", is_equal_approx(r.percent,
			dummy.rules.barrier_damage) and r.launch_x < 0.0, "%.1f%%, launch x %.2f" % [r.percent, r.launch_x])
	await _frames(60)
	# Strong launch: past barrier_ko_speed = KO through the barrier.
	r = await _launch_dummy(200.0, 0.0)  # ~6 units/frame
	_check("barrier: strong launch KOs through it", r.ko and r.k.id == dummy.fighter_id and r.k.side == &"right"
			and r.shocks == [[1, true]], str(r.get("k")))
	_check("barrier: KO effect at the barrier", r.ko and absf(r.k.point.x - 5.0) < 0.01, str(r.k.get("point")))
	await _frames(int(dummy.rules.respawn_delay) + 10)
	# High damage: a weak launch at barrier_ko_percent KOs too.
	r = await _launch_dummy(60.0, dummy.rules.barrier_ko_percent)
	_check("barrier: weak launch at high % KOs", r.ko and r.k.side == &"right", str(r.get("k")))
	await _frames(int(dummy.rules.respawn_delay) + 10)
	_clear_barriers(bs)


func _case_barrier_kos_player_too() -> void:
	var bs := _barriers()
	await _place(-3.5, 3.0)
	fighter.take_hit(60.0, 45.0, -1, 0, 0.0)
	await _frames(40)
	_check("barrier: player bounces off on a weak launch", kos.is_empty() and fighter.global_position.x >= bs[0].limit_x() - 0.001
			and is_equal_approx(fighter.percent, fighter.rules.barrier_damage), "%.1f%%" % fighter.percent)
	await _frames(60)
	await _place(-3.5, 3.0)
	fighter.take_hit(200.0, 45.0, -1, 0, 0.0)
	var hit := false
	for i in 60:
		await _frames(1)
		if not kos.is_empty():
			hit = kos[0].id == fighter.fighter_id and kos[0].side == &"left"
			break
	_check("barrier: player KO'd on a strong launch, same rule", hit, str(kos))
	await _frames(int(fighter.rules.respawn_delay) + 10)
	_clear_barriers(bs)


## Playtest bug: a fighter pinned against the barrier in hitstun was zapped
## again and again (each zap's hitlag kept it in hitstun) until the % KO.
## A soft touch only blocks; one real bounce zaps once.
func _case_barrier_no_zap_lock() -> void:
	var bs := _barriers()
	var dummy_in := dummy.input as ScriptedInput
	var shocks: Array = []
	var cb := func(side: int, ko: bool) -> void: shocks.append([side, ko])
	dummy.barrier_shocked.connect(cb)
	# Against the wall, knocked softly into it, holding toward it (DI / drift).
	await _place(-3.0, bs[1].limit_x() - 0.05)
	dummy_in.load_steps([[200, {"x": 1.0}]])
	dummy.take_hit(20.0, 30.0, 1, 0, 0.0)
	await _frames(150)
	# Small hits again and again while pinned (jabs into the wall).
	for i in 6:
		dummy.take_hit(25.0, 20.0, 1, 2, 0.0)
		await _frames(12)
	var soft := shocks.size()
	var soft_pct := dummy.percent
	# A real bounce, still holding toward the wall afterwards.
	shocks.clear()
	await _place(-3.0, 3.5)
	dummy_in.load_steps([[200, {"x": 1.0}]])
	dummy.take_hit(60.0, 45.0, 1, 0, 0.0)
	await _frames(150)
	var bounce := shocks.size()
	dummy.barrier_shocked.disconnect(cb)
	dummy_in.load_steps([])
	_check("barrier: a soft touch in hitstun only blocks; one bounce zaps once, never a zap lock",
		soft == 0 and soft_pct < 20.0 and bounce == 1 and kos.is_empty(),
		"soft: %d zaps, %.0f%%; bounce: %d zaps; kos %s" % [soft, soft_pct, bounce, kos])
	await _frames(30)
	_clear_barriers(bs)


## Playtest (set 7 wave 2): five enemies piled on a barrier body-hit each
## other every ~8 frames at 999% for 75 s. Each hit's hitlag froze the rezap
## cooldown, so the barrier only blocked them. A KO impact ignores the cooldown.
func _case_barrier_ko_during_cooldown() -> void:
	var bs := _barriers()
	await _place(-3.0, bs[1].limit_x() - 0.3)
	dummy.take_hit(60.0, 10.0, 1, 0, 0.0)  # a bounce zap: starts the cooldown
	await _frames(12)
	var cooling := dummy._zap_cooldown > 0
	dummy.percent = 300.0
	dummy.global_position.x = bs[1].limit_x() - 0.3
	dummy.take_hit(120.0, 10.0, 1, 6, 0.0)  # hit back into it, mid-cooldown
	await _frames(40)
	_check("barrier: an impact that should KO goes through even during the rezap cooldown",
		cooling and not kos.is_empty(), "cooldown running %s, kos %s" % [cooling, kos])
	await _frames(30)
	_clear_barriers(bs)


## Playtest exploit: grabbing someone against the barrier held them past the
## line, and a forward throw KO'd them at 4-55%. Held fighters stay inside,
## and only the zap rule sends anyone through.
func _case_barrier_throw_exploit() -> void:
	var bs := _barriers()
	var limit := bs[1].limit_x()
	await _place(limit - 0.2, limit)
	fighter.facing = 1
	dummy.percent = 20.0
	var held_x := -100.0
	input.load_steps([[1, {"grab": true}], [10, {}], [1, {"x": 1.0}], [90, {}]])
	for i in 100:
		await _frames(1)
		if dummy.state == &"grabbed":
			held_x = maxf(held_x, dummy.global_position.x)
	_check("barrier: a held fighter stays inside; a throw into the barrier at low % bounces, no KO",
		held_x > -100.0 and held_x <= limit + 0.001 and kos.is_empty() and dummy.percent < 40.0,
		"held at x %.2f (limit %.2f), kos %s, %.0f%%" % [held_x, limit, kos, dummy.percent])
	# Even if something carries a fighter past the line, being past it isn't a KO.
	await _place(-3.0, 0.0)
	dummy.global_position.x = bs[1].line_x() + 0.3
	dummy.take_hit(30.0, 0.0, 1, 0, 0.0)
	await _frames(20)
	_check("barrier: being carried past the line is not a KO (only the zap rule sends you through)",
		kos.is_empty() and dummy.global_position.x <= limit + 0.001, "kos %s, x %.2f" % [kos, dummy.global_position.x])
	input.load_steps([])
	await _frames(30)
	_clear_barriers(bs)


func _case_open_barrier_is_an_exit() -> void:
	var bs := _barriers()
	bs[1].open = true
	await _place(2.0, -3.0)
	input.load_steps([[60, {"x": 1.0}]])
	await _frames(60)
	_check("open barrier: walk through it", fighter.global_position.x > 5.5 and kos.is_empty(),
			"x %.2f" % fighter.global_position.x)
	await _place(-3.0, 3.5)
	dummy.take_hit(200.0, 45.0, 1, 0, 0.0)
	await _frames(40)
	_check("open barrier: no barrier KO through it", kos.filter(func(k: Dictionary) -> bool:
			return absf(k.point.x - 5.0) < 0.01).is_empty(), str(kos))
	await _frames(int(dummy.rules.respawn_delay) + 10)
	input.load_steps([])
	_clear_barriers(bs)
