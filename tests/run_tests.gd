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

var failures := 0
var results: Array[String] = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_case_run_state_roundtrip()
	_case_cell_seeds()
	_case_item_data()
	_case_slots_and_replace()
	_case_instant_items()
	_case_offers()
	_case_wave_plan_seeded()
	_case_wave_plan_scales_with_waves_cleared()
	_case_damage_mult_stat()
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


# --- Stat hooks -----------------------------------------------------------------

func _case_damage_mult_stat() -> void:
	var s: FighterStats = JAX_STATS.duplicate()
	_check("stats: damage and knockback dealt default to 1", s.damage_dealt_mult == 1.0 and s.knockback_dealt_mult == 1.0, "")
