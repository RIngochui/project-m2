extends SceneTree
## Run flow tests on scenes/run.tscn: the arena grid, fights and wave sets,
## rewards and item slots in play, exits and backtracking, carried damage and
## stocks. Enemies are KO'd through CombatWorld.ko so the cases don't depend
## on how a fight plays out; the player is driven by a ScriptedInput.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/run_flow_tests.gd
## Exit code is the number of failed cases.

const SEED := 4242
const SAVE := "user://test_run_flow_save.json"

var room: RunRoom
var fighter: Fighter
var world: CombatWorld
var input: ScriptedInput
var failures := 0
var results: Array[String] = []
var entered: Array[Vector2i] = []


func _initialize() -> void:
	room = (load("res://scenes/run.tscn") as PackedScene).instantiate()
	room.auto_start = false
	room.save_path = SAVE
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	fighter = room.get_node("Fighter")
	world = room.get_node("CombatWorld")
	fighter.use_player_input = false
	input = ScriptedInput.new()
	fighter.input = input
	root.add_child(room)
	room.arena_entered.connect(func(c: Vector2i) -> void: entered.append(c))
	_run_all.call_deferred()


func _run_all() -> void:
	await _case_start()
	await _case_same_seed_same_run()
	await _case_waves_then_reward()
	await _case_reward_applies_item()
	await _case_exit_right_carries_percent()
	await _case_backtrack_is_a_new_fight()
	await _case_top_exit_and_hatch()
	await _case_full_slots_replace()
	await _case_stocks_end_the_run()
	await _case_ui()
	await _case_pause()
	await _case_overhead_percents()
	await _case_playtest_log()
	await _case_bomb_arena()
	await _case_power_core()
	await _case_enemies_cross_the_pit()
	await _case_boss()
	await _case_unlocked_character()
	await _case_character_select()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame


func _start(seed := SEED) -> void:
	input.load_steps([])
	entered.clear()
	room.start_run(seed)
	await _frames(2)


## KOs every enemy now (as if launched off the top).
## Fresh run, a bomb arena, the player beside the bomb at `pct`%; the timer
## runs out. Returns {dmg, ko, kb}.
func _bomb_player_at(r: RunRules, pct: float, shield: bool, dodge := false) -> Dictionary:
	await _start()
	room.rules = r
	# An arena with one solid floor (no pit to fall in after a weak launch).
	for cx in range(1, 16):
		room._enter(Vector2i(cx, 0), &"left")
		await _frames(3)
		if room.arena.layout.floor_blocks.size() == 1:
			break
	var f := room.fighter
	var stocks := room.run.stocks
	f.respawn(room.bomb_prop.global_position + Vector3(1.0, 0.05, 0))
	f.invincible_frames = 0
	await _frames(2)
	f.percent = pct
	input.load_steps([[400, {"dodge": true}]] if shield else [])
	if dodge:  # spot dodge so the intangible frames cover the blast front
		input.load_steps([[r.bomb_fuse_frames - 3, {}], [1, {"dodge": true, "y": -1.0}], [60, {}]])
	room.bomb_left = 2
	var got := {}
	var ko_info := []
	var on_ko := func(k: Fighter, at: Vector3, side: StringName) -> void:
		if k == f:
			ko_info.append([String(side), snappedf(at.x, 0.1), snappedf(at.y, 0.1), String(f.last_hit.get("move", "")), room.bomb_state])
	world.fighter_ko.connect(on_ko)
	for i in r.bomb_fuse_frames + r.bomb_blast_frames + 220:
		await physics_frame
		if got.is_empty() and f.last_hit.get("move") == &"bomb":
			got = f.last_hit.duplicate()
	await process_frame
	world.fighter_ko.disconnect(on_ko)
	input.load_steps([])
	return {"ko_at": ko_info, "dmg": snappedf(float(got.get("damage", 0.0)), 0.1), "kb": snappedf(float(got.get("kb", 0.0)), 0.1),
		"ko": room.run.stocks < stocks}


## Playtest: on docks_pit the grunts spawned across the 10 m pit and stood
## there. They now hop over via the middle platform and reach the player.
func _case_enemies_cross_the_pit() -> void:
	await _start(488301664)  # the playtest run that opened on docks_pit
	input.load_steps([])
	var layout := String(room.arena.layout.id)
	var player_x := room.fighter.global_position.x
	var crossed := {}
	for i in 600:
		await physics_frame
		for e in room.enemies:
			if e.is_grounded() and e.global_position.x < -5.0:
				crossed[e.get_instance_id()] = true
	await process_frame
	_check("enemies cross the docks_pit pit to reach a player waiting on the far side",
		layout == "docks_pit" and player_x < -5.0 and crossed.size() >= 2,
		"layout %s, player x %.1f, enemies across within 10 s: %d" % [layout, player_x, crossed.size()])


func _ko_enemies() -> void:
	for e in room.enemies.duplicate():
		world.ko(e, e.global_position, &"top")
	await _frames(1)


## KOs waves until the set is cleared. Returns the waves it took.
func _clear_set() -> int:
	var n := 0
	for guard in 10:
		if room.phase != &"fight":
			break
		if not room.enemies.is_empty():
			await _ko_enemies()
			n += 1
		await _frames(room.wave_gap_frames + 2)
	return n


func _names(waves: Array) -> String:
	var out := []
	for w: Array in waves:
		out.append(w.map(func(a: EnemyArchetype) -> String: return a.resource_name))
	return str(out)


# --- Cases ----------------------------------------------------------------------

func _case_start() -> void:
	await _start()
	var a := room.arena
	_check("start: first arena at (0, 0), from the docks set", room.run.cell == Vector2i.ZERO
			and a.arena_set.id == &"docks", "%s %s" % [room.run.cell, a.layout.id])
	_check("start: fight with the barriers closed", room.phase == &"fight" and not a.left_barrier.open
			and not a.right_barrier.open and not a.is_hatch_open(), room.phase)
	_check("start: first wave spawned", room.enemies.size() == (room.waves[0] as Array).size()
			and room.enemies.size() > 0, "%d enemies" % room.enemies.size())
	_check("start: player at the left entry, 3 stocks", fighter.global_position.distance_to(
			a.entry_point(&"left")) < 0.3 and room.run.stocks == 3, str(fighter.global_position))


func _case_same_seed_same_run() -> void:
	await _start(777)
	var a := [room.arena.layout.id, _names(room.waves)]
	await _start(777)
	var b := [room.arena.layout.id, _names(room.waves)]
	await _start(778)
	_check("seed: same seed, same arena and waves", str(a) == str(b), str(a))


func _case_waves_then_reward() -> void:
	await _start()
	var expected := room.waves.size()
	var first := room.enemies.duplicate()
	await _ko_enemies()
	_check("waves: no next wave during the gap", room.enemies.is_empty() and room.phase == &"fight", "")
	await _frames(room.wave_gap_frames + 2)
	_check("waves: next wave after the gap", not room.enemies.is_empty() and room.wave_index == 2
			and room.enemies[0] not in first, "%d enemies" % room.enemies.size())
	var n := 1 + await _clear_set()
	_check("waves: whole set fought", n == expected, "%d of %d" % [n, expected])
	_check("reward: offered after the set", room.phase == &"reward" and room.offer.size() == 3,
			"%s, %d items" % [room.phase, room.offer.size()])
	_check("reward: run counts the clear", room.run.waves_cleared == expected and room.run.sets_cleared == 1
			and room.run.is_cleared(Vector2i.ZERO) and room.run.enemies_kod > 0, str(room.run.to_dict()))
	_check("reward: exits stay shut until you pick", not room.arena.right_barrier.open, "")


func _case_reward_applies_item() -> void:
	# Force a known offer so the case doesn't depend on the seed.
	room.offer = [room.item_pool.find(&"feather_pack"), room.item_pool.find(&"first_aid"),
			room.item_pool.find(&"jet_booster")]
	fighter.percent = 40.0
	room.choose_reward(0)
	await _frames(2)
	_check("reward: item in a slot", room.run.items.size() == 1 and room.run.items[0] == &"feather_pack", str(room.run.items))
	_check("reward: fighter stats changed, base untouched", fighter.stats.gravity < room.base_stats.gravity
			and is_equal_approx(room.base_stats.gravity, 0.1), "%.4f" % fighter.stats.gravity)
	_check("exits: right and top open, no way back yet", room.phase == &"explore" and room.arena.right_barrier.open
			and not room.arena.left_barrier.open and not room.arena.is_hatch_open(), room.phase)


## Puts the player by the `side` entry (layouts can have pits in the middle).
func _walk_out(side: StringName, x: float) -> void:
	var pct := fighter.percent
	fighter.respawn(room.arena.entry_point(side))
	fighter.percent = pct
	await _frames(2)
	input.load_steps([[240, {"x": x}]])


func _case_exit_right_carries_percent() -> void:
	fighter.percent = 40.0
	await _walk_out(&"right", 1.0)
	for i in 240:
		await _frames(1)
		if room.run.cell != Vector2i.ZERO:
			break
	input.load_steps([])
	_check("exit right: next arena is (1, 0)", room.run.cell == Vector2i(1, 0) and entered.back() == Vector2i(1, 0),
			str(room.run.cell))
	_check("exit right: enter by the left edge, new fight", fighter.global_position.distance_to(
			room.arena.entry_point(&"left")) < 0.3 and room.phase == &"fight" and not room.enemies.is_empty(), room.phase)
	_check("exit right: damage carried", is_equal_approx(fighter.percent, 40.0) and is_equal_approx(room.run.percent, 40.0),
			"%.1f" % fighter.percent)
	_check("exit right: neighbor layout differs", room.arena.layout != room.map.layout_for(room.run, Vector2i.ZERO), "")


func _case_backtrack_is_a_new_fight() -> void:
	var cleared_before := room.run.waves_cleared
	await _clear_set()
	room.choose_reward(0)
	await _frames(2)
	_check("backtrack: way back left opens", room.arena.left_barrier.open, "")
	await _walk_out(&"left", -1.0)
	for i in 240:
		await _frames(1)
		if room.run.cell != Vector2i(1, 0):
			break
	input.load_steps([])
	_check("backtrack: back in (0, 0), entering from the right", room.run.cell == Vector2i.ZERO
			and fighter.global_position.distance_to(room.arena.entry_point(&"right")) < 0.3, str(room.run.cell))
	_check("backtrack: a cleared arena spawns a new fight", room.phase == &"fight" and not room.enemies.is_empty(), "")
	_check("backtrack: difficulty kept climbing", room.run.waves_cleared > cleared_before, "%d waves cleared" % room.run.waves_cleared)


func _case_top_exit_and_hatch() -> void:
	await _clear_set()
	room.choose_reward(0)
	await _frames(2)
	var zone := room.arena.layout.top_exit
	fighter.respawn(Vector3(zone.get_center().x, zone.get_center().y, 0))
	await _frames(2)
	_check("top exit: up a row into the rooftops", room.run.cell == Vector2i(0, 1)
			and room.arena.arena_set.id == &"rooftops", "%s" % room.run.cell)
	_check("top exit: enter up through the hatch", fighter.global_position.distance_to(
			room.arena.entry_point(&"bottom")) < 0.3, str(fighter.global_position))
	await _clear_set()
	room.choose_reward(0)
	await _frames(2)
	_check("hatch: way down opens once the cell below is visited", room.arena.is_hatch_open()
			and not room.arena.left_barrier.open, "")


func _case_full_slots_replace() -> void:
	var run := room.run
	while run.items.size() < run.slots:
		run.items.append(&"lead_boots")
	room.apply_items()
	room.offer = [room.item_pool.find(&"brass_knuckles")]
	room.phase = &"reward"
	_check("slots: full slots need a replace", room.needs_replace(0), str(run.items))
	room.choose_reward(0, 2)
	await _frames(2)
	_check("slots: replace swaps that slot", run.items[2] == &"brass_knuckles" and run.items.size() == run.slots
			and is_equal_approx(fighter.stats.damage_dealt_mult, 1.15), str(run.items))


func _case_stocks_end_the_run() -> void:
	await _start()
	fighter.percent = 55.0
	var over := []
	room.run_over.connect(func(r: StringName) -> void: over.append(r), CONNECT_ONE_SHOT)
	world.ko(fighter, fighter.global_position, &"bottom")
	await _frames(fighter.rules.respawn_delay + 2)
	_check("stocks: a KO costs one, respawn at the entry at 0%", room.run.stocks == 2 and fighter.percent == 0.0
			and fighter.global_position.distance_to(room.arena.entry_point(&"left")) < 0.3 and fighter.invincible_frames > 0,
			"%d stocks" % room.run.stocks)
	for k in 2:
		world.ko(fighter, fighter.global_position, &"bottom")
		await _frames(fighter.rules.respawn_delay + 2)
	_check("stocks: last stock lost ends the run", room.run.stocks == 0 and room.phase == &"over"
			and room.run.result == &"lost" and over == [&"lost"], "%s %s" % [room.phase, room.run.result])


func _case_ui() -> void:
	var ui: RunUI = room.get_node("UI")
	await _start()
	await _frames(2)
	_check("ui: HUD shows percent, stocks, wave", ui.hud._percent.text == "0%" and ui.hud._stocks.text.count("●") == 3
			and ui.hud._status.text.contains("wave 1/"), ui.hud._status.text)
	await _clear_set()
	await _frames(1)
	_check("ui: reward screen opens with 3 cards", ui.reward.visible and ui.reward._cards.size() == 3, "")
	_check("ui: player held still during the reward", not (fighter.input is ScriptedInput), "")
	ui.reward._pick = 1
	var want: ItemData = room.offer[1]
	ui.reward._confirm()
	await _frames(2)
	_check("ui: confirm takes that card", not ui.reward.visible and room.phase == &"explore"
			and (want.is_instant() or room.run.items.has(want.id)), want.id)
	_check("ui: player input back after the reward", fighter.input == input, "")
	# Full slots: confirming a slot item asks which slot to replace.
	while room.run.items.size() < room.run.slots:
		room.run.items.append(&"lead_boots")
	room.phase = &"reward"
	room.offer = [room.item_pool.find(&"air_fins")]
	ui.reward.open(room.offer)
	ui.reward._confirm()
	_check("ui: full slots switch to choosing a slot", ui.reward.visible and ui.reward._slot == 0
			and ui.reward._cards.size() == room.run.slots, "%d cards" % ui.reward._cards.size())
	ui.reward._slot = 3
	ui.reward._confirm()
	await _frames(2)
	_check("ui: replaced the chosen slot", room.run.items[3] == &"air_fins", str(room.run.items))
	for k in 3:
		world.ko(fighter, fighter.global_position, &"bottom")
		await _frames(fighter.rules.respawn_delay + 2)
	_check("ui: summary on run over", ui.summary.visible and ui.summary._text.text.begins_with("RUN OVER"), "")
	room.new_run()
	await _frames(3)
	_check("ui: new run from the summary", room.phase == &"fight" and room.run.stocks == 3
			and room.run.sets_cleared == 0 and not ui.summary.visible and fighter.input == input, room.phase)


func _case_boss() -> void:
	await _start()
	_check("boss: Sparring Bot locked before the boss", room.playable_characters().size() == 1, "")
	room.run.sets_cleared = room.rules.boss_after_sets - 1
	await _clear_set()
	room.choose_reward(-1)
	await _frames(2)
	_check("boss: ready after enough clears", room.boss_ready() and room.exit_hint().contains("BOSS"), room.exit_hint())
	fighter.percent = 25.0
	await _walk_out(&"right", 1.0)
	for i in 240:
		await _frames(1)
		if room.phase == &"boss":
			break
	input.load_steps([])
	var a := room.arena
	_check("boss: any exit leads to the boss arena", room.phase == &"boss" and a.layout.id == &"boss_stage"
			and room.run.at_boss and room.boss_fighter != null, room.phase)
	_check("boss: open arena, no barriers, ledges at both ends", a.left_barrier == null
			and a.get_children().filter(func(n: Node) -> bool: return n is Ledge).size() == 2, "")
	_check("boss: damage carried into the boss", is_equal_approx(fighter.percent, 25.0), "%.1f" % fighter.percent)
	await _frames(1)
	_check("boss: 2 stocks, HUD shows it", room.boss_stocks == 2 and (room.get_node("UI") as RunUI).hud._boss.visible, "")
	var b := room.boss_fighter
	await _frames(30)
	world.ko(b, b.global_position, &"left")
	await _frames(b.rules.respawn_delay + 2)
	_check("boss: first KO costs a stock, it comes back", room.boss_stocks == 1 and room.boss_fighter == b
			and not b.is_ko() and room.phase == &"boss", "%d" % room.boss_stocks)
	world.ko(b, b.global_position, &"right")
	await _frames(2)
	_check("boss: last stock = victory", room.phase == &"over" and room.run.result == &"won"
			and room.boss_fighter == null, room.run.result)
	_check("boss: unlocks its character (saved)", Unlocks.is_unlocked(&"sparring_bot", SAVE)
			and room.playable_characters().size() == 2, str(Unlocks.unlocked(SAVE)))
	_check("boss: summary says victory", (room.get_node("UI") as RunUI).summary._text.text.begins_with("VICTORY"), "")


func _case_unlocked_character() -> void:
	room.start_run(99, &"sparring_bot")
	await _frames(3)
	_check("character: unlocked boss is playable", room.run.character == &"sparring_bot"
			and room.character.id == &"sparring_bot" and fighter.body_color == room.character.body_color
			and fighter.get_node_or_null(^"ModelVisual") == null and (fighter.get_node(^"Visual/Body") as Node3D).visible, "")
	room.start_run(100, &"jax")
	await _frames(3)
	_check("character: back to Jax restores the model", room.character.id == &"jax"
			and fighter.get_node_or_null(^"ModelVisual") != null, "")


## Character select reads the unlocks (the boss case unlocked Sparring Bot in
## SAVE) and starts a run with the pick.
func _case_character_select() -> void:
	var sel: CharacterSelect = (load("res://scenes/character_select.tscn") as PackedScene).instantiate()
	sel.save_path = SAVE
	root.add_child(sel)
	await _frames(1)
	var kinds := sel.entries.map(func(e: Dictionary) -> String:
		return "train" if e.kind == &"training" else ("locked" if e.locked else String(e.character.id)))
	_check("select: Jax, unlocked boss, training room", str(kinds) == str(["jax", "sparring_bot", "train"]), str(kinds))
	Unlocks.load_file(SAVE)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	sel.build_entries()
	_check("select: locked without the unlock", sel.entries[1].locked, "")
	sel.pick = 1
	_check("select: a locked pick does nothing", sel.confirm() == null and is_instance_valid(sel), "")
	sel.pick = 0
	var run := sel.confirm() as RunRoom
	await _frames(3)
	_check("select: starting swaps to a run with the pick", run != null and current_scene == run
			and run.run != null and run.run.character == &"jax" and run.phase == &"fight", "")
	if run != null:
		run.queue_free()
		await _frames(2)


func _case_pause() -> void:
	var ui: RunUI = room.get_node("UI")
	await _start()
	await _frames(5)
	var t := world.tick
	var frames := room.run.frames
	ui.pause.open()
	await _frames(20)
	_check("pause: the fight freezes", paused and world.tick == t and room.run.frames == frames, "tick %d -> %d" % [t, world.tick])
	ui.pause.choose(0)
	await _frames(5)
	_check("pause: resume carries on", not paused and world.tick > t and not ui.pause.visible, "")
	room.run.waves_cleared = 7
	ui.pause.open()
	ui.pause.choose(2)
	await _frames(3)
	_check("pause: restart starts a fresh run", not paused and room.run.waves_cleared == 0 and room.phase == &"fight", "")
	room.phase = &"reward"
	_check("pause: not over the reward screen", not room.can_pause(), "")
	room.phase = &"fight"


## Playtest request: enemy percents above their heads, toggled in Options.
func _case_overhead_percents() -> void:
	var ui: RunUI = room.get_node("UI")
	await _start()
	await _frames(5)
	var ov := ui.overhead
	ov.enabled = true
	await _frames(2)
	var enemies := world.fighters_sorted().filter(func(f: Fighter) -> bool: return f != room.fighter)
	var e: Fighter = enemies[0] if not enemies.is_empty() else null
	if e != null:
		e.percent = 87.0
	await _frames(2)
	var l: Label3D = ov.labels.get(e.get_instance_id()) if e != null else null
	var above := l != null and l.global_position.y > e.global_position.y + e.body_height()
	var player_none := not ov.labels.has(room.fighter.get_instance_id())
	_check("overhead %: a label per enemy above its head, none for the player",
		e != null and l != null and l.text == "87%" and above and player_none and ov.labels.size() == enemies.size(),
		"%d labels for %d enemies, text %s" % [ov.labels.size(), enemies.size(), l.text if l != null else "-"])
	ov.enabled = false
	await _frames(2)
	_check("overhead %: off in Options = no labels", ov.labels.is_empty(), "")
	ov.enabled = true
	_check("overhead %: colour goes white -> red", OverheadPercents.percent_color(0.0).is_equal_approx(Color(1, 1, 1))
		and OverheadPercents.percent_color(200.0).g < 0.3, "")


## Playtest recording: off unless launched with --record; when on, the
## session file gets the run, arenas, waves, hits, KOs and item choices.
func _case_playtest_log() -> void:
	var off := not PlaytestLog.wanted() and room.playtest_log == null
	var folder := ProjectSettings.globalize_path("user://test_playtests")
	var log := PlaytestLog.new()
	room.add_child(log)
	room.playtest_log = log
	log.attach(room, folder)
	await _start()
	await _frames(40)
	var e: Fighter = room.enemies[0]
	e.take_hit(30.0, 45.0, 1, 0, 5.0)
	world.hit_landed.emit(room.fighter, e, HitboxData.new(), false)
	await _clear_set()
	await _frames(3)
	if room.phase == &"reward":
		room.choose_reward(0, 0)
		await _frames(3)
	var log_dir := log.dir
	var path := log_dir + "/events.jsonl"
	room.playtest_log = null
	log.queue_free()
	await _frames(2)
	var kinds := {}
	for line in FileAccess.get_file_as_string(path).split(String.chr(10), false):
		var d: Variant = JSON.parse_string(line)
		if d is Dictionary:
			kinds[d.e] = int(kinds.get(d.e, 0)) + 1
	var want := ["session", "run_start", "arena", "wave", "hit", "ko", "sample", "wave_end", "offer", "choose", "session_end"]
	var missing := want.filter(func(k: String) -> bool: return not kinds.has(k))
	_check("playtest log: off without --record; records run, arenas, waves, hits, KOs, samples, items",
		off and missing.is_empty(), "missing %s; got %s" % [missing, kinds])
	for f in DirAccess.get_files_at(log_dir):
		DirAccess.remove_absolute(log_dir + "/" + f)
	DirAccess.remove_absolute(log_dir)


## Bomb defusal arenas: seeded per cell (never the first), a timer sized by
## the waves, defusing gives a bigger pick, the timer running out loses the
## arena (a Kamikazee-style blast that wipes the enemies and hurts you).
## Rooftops: no bombs; a power core floats in, the player's aerials break it,
## Overdrive boosts the stats for core_boost_frames, then they go back. An
## unbroken core escapes when its time is up.
func _case_power_core() -> void:
	var base_rules := room.rules
	await _start()
	var r: RunRules = base_rules.duplicate()
	r.bomb_chance = 1.0
	r.core_chance = 1.0
	r.core_delay = 10
	r.core_range = Vector2.ZERO  # holds still so the test can hit it
	r.core_boost_frames = 60
	room.rules = r
	var roof := Vector2i(1, 1)
	var dock := Vector2i(1, 0)
	var sets_ok := not room.is_bomb_arena(roof) and room.is_bomb_arena(dock) and room.is_core_arena(roof) 		and not room.is_core_arena(dock)
	var st := {"spawned": 0, "broken": 0, "escaped": 0}
	room.core_spawned.connect(func() -> void: st.spawned += 1)
	room.core_broken.connect(func(_f: int) -> void: st.broken += 1)
	room.core_escaped.connect(func() -> void: st.escaped += 1)
	room._enter(roof, &"left")
	await _frames(r.core_delay + PowerCore.ARRIVE_FRAMES + 4)
	var pc := room.power_core
	var floating: bool = is_instance_valid(pc) and pc.state == PowerCore.FLOAT and room.bomb_state == &""
	for e in room.enemies:
		e.global_position = Vector3(-30.0, 0.0, 0.0)  # out of the way
	var fair := room.fighter.moveset.get_move(&"fair")
	var base_mult := room.fighter.stats.damage_dealt_mult
	var tries := 0
	while is_instance_valid(pc) and pc.state == PowerCore.FLOAT and tries < 5:
		tries += 1
		room.fighter.facing = 1
		room.fighter.start_move(fair, &"air_attack")
		for i in fair.total_frames:
			room.fighter.global_position = pc.global_position - Vector3(1.0, 1.1, 0.0)
			room.fighter.vel = Vector2.ZERO
			await _frames(1)
			if not is_instance_valid(pc) or pc.state != PowerCore.FLOAT:
				break
	await _frames(1)
	var boosted := room.overdrive_left > 0 and is_equal_approx(room.fighter.stats.damage_dealt_mult, base_mult * 1.5) 		and room.fighter.power_frames > 0
	await _frames(r.core_boost_frames + 5)
	var back := room.overdrive_left == 0 and is_equal_approx(room.fighter.stats.damage_dealt_mult, base_mult)
	# A second visit: nobody touches it, it escapes after core_life.
	r.core_life = 60
	room._enter(roof, &"left")
	await _frames(r.core_delay + 60 + PowerCore.LEAVE_FRAMES + 10)
	var escaped: bool = st.escaped == 1 and not is_instance_valid(room.power_core)
	_check("power core: rooftops have cores (no bombs), docks bombs; break it with aerials -> Overdrive (x1.5 damage) that wears off; unbroken it escapes",
		sets_ok and floating and st.spawned == 2 and st.broken == 1 and boosted and back and escaped,
		"sets %s, floating %s, spawned %d, broken %d in %d fairs, boosted %s, back %s, escaped %s"
			% [sets_ok, floating, st.spawned, st.broken, tries, boosted, back, escaped])
	room.rules = base_rules


func _case_bomb_arena() -> void:
	var ui: RunUI = room.get_node("UI")
	var base_rules := room.rules
	await _start()
	var bombs := 0
	var first := room.map.is_bomb(room.run, Vector2i.ZERO, 1.0)
	for x in 20:
		for y in 10:
			if room.map.is_bomb(room.run, Vector2i(x, y), base_rules.bomb_chance):
				bombs += 1
	var again := room.map.is_bomb(room.run, Vector2i(3, 2), 0.5) == room.map.is_bomb(room.run, Vector2i(3, 2), 0.5)
	_check("bomb: about bomb_chance of arenas, seeded per cell, never the first",
		not first and bombs > 30 and bombs < 90 and again, "%d of 200" % bombs)
	var r: RunRules = base_rules.duplicate()
	r.bomb_chance = 1.0
	room.rules = r
	room._enter(Vector2i(1, 0), &"left")
	await _frames(3)
	var n := 0
	for w: Array in room.waves:
		n += w.size()
	# The bomb stands on solid floor in every layout (not over a pit).
	var off_floor := []
	for set: ArenaSet in room.arena_sets:
		for l: ArenaLayout in set.layouts:
			room._build_arena(l, set)
			var at := room._bomb_spot()
			var ok := false
			for fb: Rect2 in l.floor_blocks:
				if at.x > fb.position.x + 0.5 and at.x < fb.end.x - 0.5 and absf(fb.end.y - at.y) < 0.01:
					ok = true
			if not ok:
				off_floor.append(l.id)
	_check("bomb: always placed on solid floor", off_floor.is_empty(), "off floor in %s" % [off_floor])
	room._enter(Vector2i(1, 0), &"left")
	await _frames(3)
	var armed := room.bomb_state == &"armed" and room.bomb_total == r.bomb_base_frames + r.bomb_frames_per_enemy * n 		and is_instance_valid(room.bomb_prop) and room.bomb_left < room.bomb_total and ui.hud._bomb.visible
	# Clearing a wave (not the last) adds bomb_frames_per_wave to the timer.
	var before := room.bomb_left
	await _ko_enemies()
	await _frames(2)
	var extended := room.bomb_left - before
	await _clear_set()
	await _frames(3)
	_check("bomb: armed on entry (timer = base + per enemy, bomb in the arena, HUD countdown); defusing offers one more item",
		armed and room.bomb_state == &"defused" and room.offer.size() == r.offer_count + r.bomb_bonus_offers
			and absi(extended - r.bomb_frames_per_wave) <= 4,
		"armed %s, state %s, offer %d, wave clear added %d frames" % [armed, room.bomb_state, room.offer.size(), extended])
	room.choose_reward(-1)
	await _frames(3)
	# Running out: a Kamikazee-style blast. Every enemy is wiped, the run goes
	# on, the fight ends with no reward once the player is back in control.
	room._enter(Vector2i(2, 0), &"left")
	await _frames(3)
	var spawned := room.wave_index
	var cleared_before := room.run.waves_cleared
	var enemies_before := room.enemies.size()
	var stocks0 := room.run.stocks
	room.fighter.percent = 0.0
	room.bomb_left = 2
	await _frames(3)
	var fused := room.bomb_state == &"fuse"
	await _frames(r.bomb_fuse_frames + r.bomb_blast_frames + 4)
	var wiped := room.enemies.is_empty() and room.bomb_state == &"exploded"
	for i in 400:
		if room.phase != &"fight":
			break
		await _frames(1)
	_check("bomb: timer out = fuse, then a blast that wipes every enemy; the run goes on, exits open, no reward",
		fused and enemies_before > 0 and wiped and room.phase == &"explore" and room.offer.is_empty()
			and room.run.waves_cleared == cleared_before + spawned and room.run.stocks == stocks0,
		"fuse %s, enemies %d -> %d, state %s, phase %s, offer %d, waves cleared +%d (spawned %d), stocks %d -> %d"
			% [fused, enemies_before, room.enemies.size(), room.bomb_state, room.phase, room.offer.size(),
				room.run.waves_cleared - cleared_before, spawned, stocks0, room.run.stocks])
	# The player takes the hit: survivable at low %, a stock at high %.
	var results := {}
	for pct in [0.0, 50.0, 70.0, 90.0, 110.0, 130.0]:
		results[pct] = await _bomb_player_at(r, pct, false)
	var low: Dictionary = results[0.0]
	_check("bomb: the blast hits the player (unblockable, near damage); 0-50% survive, 110%+ lose a stock",
		not low.ko and not results[50.0].ko and low.dmg >= r.bomb_damage_far and low.dmg <= r.bomb_damage_near + 0.01
			and results[110.0].ko and results[130.0].ko,
		"by start %%: %s" % [results])
	var shielded := await _bomb_player_at(r, 0.0, true)
	var dodged := await _bomb_player_at(r, 0.0, false, true)
	_check("bomb: shield doesn't block it; a spot dodge timed to the blast front avoids it (Kamikazee)",
		shielded.dmg > 0.0 and dodged.dmg == 0.0, "shield %s, dodge %s" % [shielded, dodged])
	room.rules = base_rules
	await _start()
	_check("bomb: no bomb in the first arena", room.bomb_state == &"" and not is_instance_valid(room.bomb_prop), "")
