class_name RunRoom
extends Node3D
## Plays a run: builds the arena for the current grid cell, runs its wave set,
## offers the reward, opens the exits, and moves to the next arena when the
## player walks (or jumps, or drops) out. Owns the RunState.
##
## Flow, one arena at a time (`phase`):
##   &"fight"   barriers closed, waves spawn one after another (RunRules)
##   &"reward"  set cleared: pick 1 of 3 (choose_reward), the fight is over
##   &"explore" exits open; leaving through one enters the next arena
##   &"boss"    1v1 with the boss in its open arena (after enough clears,
##              the next exit leads here); beating it wins and unlocks it
##   &"over"    the run ended (run.result is &"won" or &"lost")
## Every arena entry is a fight, cleared or not: re-entering a cleared arena
## spawns a new wave set, built from total waves cleared like any other.
##
## Determinism: arena layouts, waves, offers and enemy AI are all seeded from
## the run seed + cell + how many times that cell was cleared (RunState
## .cell_seed). Gameplay runs in _physics_process; UI requests (reward picks)
## arrive as calls and are applied on the next physics tick.

signal phase_changed(phase: StringName)
## Rewards are on offer (the reward screen shows them).
signal reward_offered(items: Array[ItemData])
## A new arena was entered (the HUD map updates).
signal arena_entered(cell: Vector2i)
signal run_over(result: StringName)
## The boss fight started.
signal boss_started(boss: BossData)
## A wave of the current fight spawned: its number (1-based) and enemy kinds.
signal wave_started(index: int, kinds: Array)
## The reward screen's choice was applied (&"" = skipped).
signal reward_chosen(item: StringName, replace: int)
## Bomb defusal arena: the timer started (frames), was beaten, or ran out.
signal bomb_armed(frames: int)
signal bomb_defused
## A wave was cleared in a bomb fight: the timer gained `frames`.
signal bomb_extended(frames: int)
signal bomb_exploded
## A power core floated in (rooftop arenas).
signal core_spawned
## The player broke the power core: Overdrive for `frames`.
signal core_broken(frames: int)
## The power core escaped unbroken.
signal core_escaped

@export var rules: RunRules = preload("res://run/run_rules.tres")
@export var item_pool: ItemPool = preload("res://run/item_pool.tres")
@export var arena_sets: Array[ArenaSet] = [
	preload("res://run/arenas/set_docks.tres"), preload("res://run/arenas/set_rooftops.tres"),
]
## The boss at the end of the run.
@export var boss: BossData = preload("res://run/bosses/placeholder_boss.tres")
## Playable characters (character select lists them; unlocked by Unlocks
## unless `starter`).
@export var characters: Array[CharacterData] = [
	preload("res://run/characters/jax.tres"), preload("res://run/characters/sparring_bot.tres"),
]
## The character the first run on ready uses (character select sets it).
@export var start_character: StringName = &"jax"
## Where unlocks are saved (tests point this elsewhere).
@export var save_path := Unlocks.DEFAULT_PATH
## Seed for the run. 0 = pick one from the clock when the run starts (the
## only non-seeded choice; everything after derives from it).
@export var run_seed := 0
## Blast lines sit this far outside each arena's camera bounds (meters).
@export var blast_margin := 4.0
## Hit feedback tuning. Null = defaults.
@export var juice_settings: JuiceSettings
## Attack tokens the enemies share.
@export var max_tokens := 3
## Frames between one wave dying and the next spawning.
@export var wave_gap_frames := 45
## Start a run on ready (off for tests, which call start_run themselves).
@export var auto_start := true
## Scene the summary's "character select" goes to. Empty = just a new run.
@export_file("*.tscn") var character_select_scene := "res://scenes/character_select.tscn"

var run: RunState
var map: RunMap
var arena: Arena
var phase: StringName = &""
## Waves of the current fight (arrays of archetypes) and which one is up.
var waves: Array = []
var wave_index := 0
var enemies: Array[Fighter] = []
var offer: Array[ItemData] = []
var director: AttackDirector
var juice: Juice
## Playtest recording (only with `-- --record`; see PlaytestLog).
var playtest_log: PlaytestLog
## Bomb defusal (RunRules bomb_*): frames left (-1 = no bomb this fight),
## the timer's full length, &"armed" / &"defused" / &"exploded" (&"" = none).
var bomb_left := -1
var bomb_total := 0
var bomb_state: StringName = &""
var bomb_prop: BombProp
## Ticks into the fuse (bomb_state &"fuse") or the blast (&"blast").
var bomb_frame := 0
## Center of the blast.
var bomb_at := Vector3.ZERO
## Fighter instance ids the blast front has reached (each is hit once).
var _bomb_reached := {}
var blast_zones: BlastZones
## Power core (rooftop arenas): frames until it floats in (-1 = none this
## fight), and the core itself while it's around.
var core_wait := -1
var power_core: PowerCore
## Overdrive frames left (0 = off). Mirrored to fighter.power_frames.
var overdrive_left := 0
## Enemy AI randomness, reseeded for every fight.
var rng := RandomNumberGenerator.new()
## The player's stats before items (items are applied on top of a copy).
var base_stats: FighterStats
var _gap_left := 0
var _pending_choice := {}
## The player's input while a menu is up (they get a neutral one meanwhile).
var _held_input: InputSource
## A new run was asked for (summary screen); started on the next tick.
var _want_new_run := false
## The boss fighter during the boss fight, and its stocks left.
var boss_fighter: Fighter
var boss_stocks := 0
## The character being played.
var character: CharacterData

@onready var fighter: Fighter = $Fighter
@onready var camera: FightCamera = $Camera
@onready var world: CombatWorld = $CombatWorld
@onready var environment: WorldEnvironment = get_node_or_null(^"WorldEnvironment")


func _ready() -> void:
	map = RunMap.new(arena_sets)
	base_stats = fighter.stats
	fighter.fighter_id = 0
	camera.target = fighter
	world.fighter_ko.connect(_on_fighter_ko)
	director = AttackDirector.new()
	director.name = "AttackDirector"
	director.max_tokens = max_tokens
	director.set_physics_process(false)
	add_child(director)
	world.tick_started.connect(func(_t: int) -> void: director.step())
	world.tick_started.connect(_bomb_tick)
	juice = Juice.new()
	juice.name = "Juice"
	juice.settings = juice_settings
	add_child(juice)
	juice.setup(world, camera, self)
	juice.watch_fighter(fighter)
	world.slow_motion.enabled = fighter.input is PlayerInput
	if PlaytestLog.wanted():
		playtest_log = PlaytestLog.new()
		playtest_log.name = "PlaytestLog"
		add_child(playtest_log)
		playtest_log.attach(self)
	if auto_start:
		start_run(run_seed if run_seed != 0 else new_seed(), start_character)


## Starts a fresh run with `seed` in the first arena.
func start_run(seed: int, who: StringName = &"jax") -> void:
	_hold_input(false)
	_pending_choice = {}
	offer = []
	run = RunState.create(seed, rules, who)
	overdrive_left = 0
	if playtest_log != null:
		playtest_log.log_event("run_start", {"seed": seed, "character": String(who)})
	world.set_physics_process(true)
	_apply_character(find_character(who))
	fighter.stats = base_stats
	fighter.set_body_size(character.height, EnemyLook.radius_for(character.height))
	fighter.kos = 0
	_enter(Vector2i.ZERO, &"left", true)


func _physics_process(_delta: float) -> void:
	if _want_new_run:
		_want_new_run = false
		start_run(new_seed(), run.character if run != null else &"jax")
		return
	if run == null or phase == &"over" or get_tree().paused:
		return
	run.frames += 1
	_tick_overdrive()
	match phase:
		&"fight": _tick_fight()
		&"reward": _tick_reward()
		&"explore": _tick_explore()


func find_character(id: StringName) -> CharacterData:
	for c in characters:
		if c.id == id:
			return c
	return characters[0] if not characters.is_empty() else null


## Characters you may pick: starters plus unlocked ones.
func playable_characters() -> Array[CharacterData]:
	var out: Array[CharacterData] = []
	for c in characters:
		if c.starter or Unlocks.is_unlocked(c.id, save_path):
			out.append(c)
	return out


## Puts `c`'s body, moves and look on the player.
func _apply_character(c: CharacterData) -> void:
	if c == null or c == character:
		return
	character = c
	base_stats = c.stats
	fighter.moveset = c.moveset
	fighter.body_color = c.body_color
	var old := fighter.get_node_or_null(^"ModelVisual")
	if old != null:
		fighter.remove_child(old)
		old.queue_free()
	for p: NodePath in [^"Visual/Body", ^"Visual/Nose"]:
		var n := fighter.get_node_or_null(p) as Node3D
		if n != null:
			n.visible = c.model_scene == null
	if c.model_scene != null:
		var v := FighterVisual.new()
		v.name = "ModelVisual"
		v.model_scene = c.model_scene
		v.placeholder_paths = [^"Visual/Body", ^"Visual/Nose"]
		fighter.add_child(v)


## A fresh run seed. The clock is the one non-seeded input; everything in the
## run derives from the seed it gives.
static func new_seed() -> int:
	return hash([Time.get_unix_time_from_system(), Time.get_ticks_usec()]) & 0x7fffffff


## True if the pause menu may open now (not over a reward or the summary).
func can_pause() -> bool:
	return phase in [&"fight", &"explore", &"boss"]


## Freezes the fight (CombatWorld and everything it ticks pause with the
## tree; this room and the UI keep running).
func set_paused(p: bool) -> void:
	get_tree().paused = p


## Summary screen: start another run with the same character next tick.
func new_run() -> void:
	_want_new_run = true


## Summary screen: back to character select (or a new run if there's none).
func to_character_select() -> void:
	set_paused(false)
	if character_select_scene != "" and ResourceLoader.exists(character_select_scene):
		get_tree().change_scene_to_file(character_select_scene)
	else:
		new_run()


## HUD text for the extra exits that are open (the way back).
func exit_hint() -> String:
	if arena == null:
		return ""
	var parts := PackedStringArray()
	if arena.side_open(-1):
		parts.append("back left")
	if arena.is_hatch_open():
		parts.append("drop through the hatch")
	var hint := (", " + ", ".join(parts)) if not parts.is_empty() else ""
	if boss_ready():
		hint += ". THE BOSS AWAITS: any exit"
	else:
		var bombs := PackedStringArray()
		for ex: StringName in [&"right", &"top"]:
			if is_bomb_arena(map.neighbor(run.cell, ex)):
				bombs.append(ex)
		if not bombs.is_empty():
			hint += ". BOMB ahead: %s" % " and ".join(bombs)
	return hint


# --- Arenas ---------------------------------------------------------------------

## Builds the arena at `c`, puts the player at the entry for `side`, and
## starts its fight.
func _enter(c: Vector2i, side: StringName, first := false) -> void:
	if not first:
		run.percent = fighter.percent
	run.enter(c)
	_clear_enemies()
	_build_arena(map.layout_for(run, c), map.set_for(c))
	_place_player(arena.entry_point(side))
	arena_entered.emit(c)
	_start_fight()


## Replaces the arena with one built from `layout`, and points the camera and
## blast lines at it.
func _build_arena(layout: ArenaLayout, look: ArenaSet) -> void:
	if arena != null:
		remove_child(arena)
		arena.queue_free()
	arena = Arena.new()
	arena.build(layout, look)
	add_child(arena)
	for t in arena.traps():
		juice.watch_trap(t)
	if environment != null and environment.environment != null and look != null:
		var env := environment.environment
		env.background_color = look.sky_horizon
		env.ambient_light_color = look.ambient_color
	var sun := get_node_or_null(^"Sun") as DirectionalLight3D
	if sun != null and look != null:
		sun.light_color = look.sun_color
		sun.light_energy = look.sun_energy
	blast_zones = BlastZones.from_bounds(layout.camera_bounds, blast_margin)
	world.blast_zones = blast_zones
	camera.bounds = layout.camera_bounds


## The player at `at` with the carried damage; respawns there too.
func _place_player(at: Vector3) -> void:
	fighter.respawn(at)
	fighter.percent = run.percent
	fighter.spawn_point = at
	fighter.invincible_frames = 0
	camera.snap()


func _start_fight() -> void:
	var visit := run.clears_at(run.cell)
	var wave_rng := RandomNumberGenerator.new()
	wave_rng.seed = run.cell_seed(run.cell, RunMap.SALT_WAVES, visit)
	waves = WavePlan.build(rules, run.waves_cleared, wave_rng)
	rng.seed = run.cell_seed(run.cell, RunMap.SALT_AI, visit)
	wave_index = 0
	arena.set_exits(false, false, false)
	_set_phase(&"fight")
	_arm_bomb()
	_arm_core()
	_spawn_wave()


func _tick_fight() -> void:
	_tick_core()
	if bomb_state == &"armed":
		bomb_left -= 1
		if is_instance_valid(bomb_prop):
			bomb_prop.frames_left = bomb_left
		if bomb_left <= 0:
			_bomb_light()
			return
	if bomb_state == &"fuse" or bomb_state == &"blast":
		return
	if bomb_state == &"exploded":
		# Fight over once the player is back in control (exits stay shut
		# while they're still flying from the blast).
		if not fighter.in_damage_state() and not fighter.is_ko():
			_open_exits()
		return
	if not enemies.is_empty():
		return
	if _gap_left > 0:
		_gap_left -= 1
		if _gap_left == 0:
			_spawn_wave()
		return
	if wave_index < waves.size():
		_gap_left = wave_gap_frames
		if bomb_state == &"armed":
			bomb_left += rules.bomb_frames_per_wave
			bomb_extended.emit(rules.bomb_frames_per_wave)
		return
	_set_cleared()


func _spawn_wave() -> void:
	var wave: Array = waves[wave_index]
	wave_index += 1
	for i in wave.size():
		var at := arena.enemy_spawn(i)
		var face := 1 if at.x < fighter.global_position.x else -1
		var e := EnemySpawner.spawn(self, wave[i], at, face, i + 1, fighter, director, rng)
		enemies.append(e)
		juice.watch_fighter(e)
	wave_started.emit(wave_index, wave.map(func(a: EnemyArchetype) -> String: return a.resource_name))


func _set_cleared() -> void:
	if is_instance_valid(power_core):
		power_core.escape()  # the fight's over: it gets away
	run.record_clear(waves.size())
	juice.wave_cleared()
	var count := rules.offer_count
	if bomb_state == &"armed":
		bomb_state = &"defused"
		if is_instance_valid(bomb_prop):
			bomb_prop.state = bomb_state
		count += rules.bomb_bonus_offers
		bomb_defused.emit()
	var offer_rng := RandomNumberGenerator.new()
	offer_rng.seed = run.cell_seed(run.cell, RunMap.SALT_OFFER, run.clears_at(run.cell) - 1)
	offer = item_pool.offer(offer_rng, count, run, run.taken)
	if offer.is_empty():
		_open_exits()
		return
	_set_phase(&"reward")
	_hold_input(true)
	reward_offered.emit(offer)


# --- Power core (rooftops) --------------------------------------------------------

## True if the arena at `c` (default: this one) has a power core.
func is_core_arena(c := Vector2i(-999, -999)) -> bool:
	if run == null or run.at_boss:
		return false
	var cell := run.cell if c == Vector2i(-999, -999) else c
	var look := map.set_for(cell)
	return look != null and look.power_cores and map.is_core(run, cell, rules.core_chance)


func _arm_core() -> void:
	if is_instance_valid(power_core):
		power_core.queue_free()
	power_core = null
	core_wait = rules.core_delay if is_core_arena() else -1


## Counts down to the core, then steps it until it's gone.
func _tick_core() -> void:
	if core_wait > 0:
		core_wait -= 1
		if core_wait == 0:
			core_wait = -1
			_spawn_core()
		return
	if not is_instance_valid(power_core):
		return
	power_core.step(fighter, world)
	if power_core.state == PowerCore.GONE:
		power_core.queue_free()
		power_core = null


func _spawn_core() -> void:
	power_core = PowerCore.new()
	power_core.name = "PowerCore"
	var core_rng := RandomNumberGenerator.new()
	core_rng.seed = run.cell_seed(run.cell, RunMap.SALT_CORE, run.clears_at(run.cell))
	add_child(power_core)
	power_core.setup(rules, arena.layout.camera_bounds, core_rng)
	power_core.hit.connect(_on_core_hit)
	power_core.broken.connect(_on_core_broken)
	power_core.escaped.connect(func() -> void: core_escaped.emit())
	core_spawned.emit()


func _on_core_hit(dmg: float, at: Vector3) -> void:
	juice.spark(at, dmg, 90.0)


func _on_core_broken() -> void:
	juice.spark(power_core.global_position, 40.0, 90.0)
	juice.shake(0.25, 14)
	overdrive_left = rules.core_boost_frames
	apply_items()
	OverdriveAura.attach(fighter)
	core_broken.emit(overdrive_left)


## Overdrive counts down in the fight and while exploring (not while picking
## a reward); when it ends the stats go back to base + items.
func _tick_overdrive() -> void:
	if overdrive_left > 0 and (phase == &"fight" or phase == &"explore"):
		overdrive_left -= 1
		if overdrive_left == 0:
			apply_items()
	fighter.power_frames = overdrive_left


# --- Bomb defusal -----------------------------------------------------------------

## True if the arena at `c` (default: this one) is a bomb defusal arena.
## Only arena sets with bombs (not rooftops: no truck up there).
func is_bomb_arena(c := Vector2i(-999, -999)) -> bool:
	if run == null or run.at_boss:
		return false
	var cell := run.cell if c == Vector2i(-999, -999) else c
	var look := map.set_for(cell)
	if look != null and not look.bombs:
		return false
	return map.is_bomb(run, cell, rules.bomb_chance)


## Starts the timer and places the bomb if this is a bomb arena.
func _arm_bomb() -> void:
	bomb_state = &""
	bomb_left = -1
	if is_instance_valid(bomb_prop):
		bomb_prop.queue_free()
	bomb_prop = null
	if not is_bomb_arena():
		return
	var n := 0
	for w: Array in waves:
		n += w.size()
	bomb_total = rules.bomb_base_frames + rules.bomb_frames_per_enemy * n
	bomb_left = bomb_total
	bomb_state = &"armed"
	bomb_prop = BombProp.new()
	bomb_prop.name = "Bomb"
	bomb_prop.frames_left = bomb_left
	arena.add_child(bomb_prop)
	bomb_prop.position = _bomb_spot()
	bomb_armed.emit(bomb_total)


## Behind the fight on the main floor, as near the middle as it can be
## while staying clear of block edges and traps. The truck is ~4.5 m long:
## it tries to fit whole on one floor block first.
func _bomb_spot() -> Vector3:
	for pass_i in 3:  # whole truck clear of traps; then next to a trap; then any floor
		var trap_gap := 3.0 if pass_i == 0 else 0.0
		var edge := 2.4 if pass_i < 2 else 1.2
		var best_d := INF
		var best := Vector3.ZERO
		var lim := arena.layout.half_width - edge
		for r: Rect2 in arena.layout.floor_blocks:
			if absf(r.end.y) > 0.01:
				continue
			var x := maxf(r.position.x + edge, -lim)
			while x <= minf(r.end.x - edge, lim):
				var clear := true
				for t in arena.traps():
					if absf(t.global_position.x - arena.global_position.x - x) < trap_gap:
						clear = false
				if clear and absf(x) < best_d:
					best_d = absf(x)
					best = Vector3(x, r.end.y, -0.75)
				x += 0.5
		if best_d < INF:
			return best
	return Vector3(0, 0, -0.75)


## Timer out: the fuse starts (gameplay ticks, so slow motion stretches it).
func _bomb_light() -> void:
	bomb_state = &"fuse"
	bomb_left = 0
	bomb_frame = 0
	bomb_at = fighter.global_position
	if is_instance_valid(bomb_prop):
		bomb_prop.state = bomb_state
		bomb_at = bomb_prop.global_position + Vector3(0, 1, 0)


## Fuse and blast, one gameplay tick at a time (CombatWorld.tick_started).
func _bomb_tick(_t: int) -> void:
	if phase != &"fight" or (bomb_state != &"fuse" and bomb_state != &"blast"):
		return
	bomb_frame += 1
	if bomb_state == &"fuse":
		if is_instance_valid(bomb_prop):
			bomb_prop.fuse = float(bomb_frame) / rules.bomb_fuse_frames
		if bomb_frame == rules.bomb_fuse_frames - rules.bomb_slow_ticks:
			world.slow_motion.start(rules.bomb_slow_ticks * rules.bomb_slow_factor, rules.bomb_slow_factor)
		if bomb_frame >= rules.bomb_fuse_frames:
			_bomb_explode()
		return
	_bomb_blast_step()


func _bomb_explode() -> void:
	bomb_state = &"blast"
	bomb_frame = 0
	_bomb_reached.clear()
	if is_instance_valid(bomb_prop):
		bomb_prop.state = bomb_state
	juice.explosion(bomb_at)
	bomb_exploded.emit()
	_bomb_blast_step()


## Blast front radius after `frame` ticks.
func bomb_radius(frame: int) -> float:
	return rules.bomb_blast_reach * minf(1.0, float(frame) / rules.bomb_blast_frames)


func _bomb_blast_step() -> void:
	var radius := bomb_radius(bomb_frame)
	if is_instance_valid(bomb_prop):
		bomb_prop.blast_radius = radius
	for f in world.fighters_sorted():
		var id := f.get_instance_id()
		if f.is_ko() or _bomb_reached.has(id) or not (f == fighter or f in enemies):
			continue
		var center := f.global_position + Vector3(0, f.body_height() * 0.5, 0)
		var d := Vector2(center.x - bomb_at.x, center.y - bomb_at.y).length()
		if d > radius:
			continue
		_bomb_reached[id] = true
		if f == fighter:
			if not f.is_intangible():  # a dodge timed to the front avoids it
				_bomb_hit_player(d)
		else:
			world.ko(f, center, &"right" if center.x >= bomb_at.x else &"left")
	if bomb_frame < rules.bomb_blast_frames:
		return
	# Over: the remaining waves are gone and no reward is offered.
	bomb_state = &"exploded"
	if is_instance_valid(bomb_prop):
		bomb_prop.state = bomb_state
	for e in enemies.duplicate():
		world.ko(e, e.global_position + Vector3(0, 0.7, 0), &"top")
	run.record_clear(wave_index)
	wave_index = waves.size()
	_gap_left = 0


## Unblockable blast hit on the player, damage by distance, launched away
## from the bomb with the Melee knockback formula.
func _bomb_hit_player(distance: float) -> void:
	var r := world.rules
	var dmg := lerpf(rules.bomb_damage_near, rules.bomb_damage_far, clampf(distance / rules.bomb_blast_reach, 0.0, 1.0))
	var dir := 1 if fighter.global_position.x >= bomb_at.x else -1
	var p := floorf(fighter.percent) + dmg
	fighter.percent = minf(fighter.percent + dmg, r.max_percent)
	var kb := Knockback.knockback(r, p, dmg, fighter.stats.weight, rules.bomb_knockback_growth, rules.bomb_base_knockback, 0.0)
	var hitlag := Knockback.hitlag(r, dmg, 1.0)
	fighter.last_hit = {
		"tick": world.tick, "attacker": -1, "move": &"bomb", "move_frame": 0, "priority": 0, "group": 0,
		"damage": dmg, "shielded": false, "hitlag": hitlag, "kb": kb, "hitstun": Knockback.hitstun(r, kb),
		"angle": float(rules.bomb_angle), "launch_angle": Knockback.world_angle(rules.bomb_angle, dir),
		"di": 0.0, "combo": false, "env": true,
	}
	fighter.take_hit(kb, float(rules.bomb_angle), dir, hitlag, dmg)
	fighter.hits_taken += 1
	var h := HitboxData.new()
	h.damage = dmg
	h.angle = rules.bomb_angle
	world.hit_landed.emit(fighter, fighter, h, false)


# --- Rewards --------------------------------------------------------------------

## The reward screen's answer: take offer[index]; with every slot full,
## `replace` is the slot it goes into (-1 = skip the item). Applied next tick.
func choose_reward(index: int, replace := -1) -> void:
	_pending_choice = {"index": index, "replace": replace}


## True if taking offer[index] needs a slot to replace.
func needs_replace(index: int) -> bool:
	return index >= 0 and index < offer.size() and not offer[index].is_instant() and run.slots_full()


func _tick_reward() -> void:
	if _pending_choice.is_empty():
		return
	var c := _pending_choice
	_pending_choice = {}
	var i: int = c.index
	reward_chosen.emit(offer[i].id if i >= 0 and i < offer.size() else &"", c.replace)
	if i >= 0 and i < offer.size():
		var item := offer[i]
		var hp_before := run.percent
		run.percent = fighter.percent
		if item_pool.take(item, run, c.replace):
			if item.is_instant():
				run.taken[item.id] = int(run.taken.get(item.id, 0)) + 1
			fighter.percent = run.percent
			apply_items()
		else:
			run.percent = hp_before
	offer = []
	_hold_input(false)
	_open_exits()


## While a menu is up the player stands still: menu presses mustn't jump or
## attack. The real input comes back when the menu closes.
func _hold_input(hold: bool) -> void:
	if hold and _held_input == null:
		_held_input = fighter.input
		fighter.input = InputSource.new()
	elif not hold and _held_input != null:
		fighter.input = _held_input
		_held_input = null


## Wave n of the current fight (1-based) and how many there are.
func wave_progress() -> Vector2i:
	return Vector2i(wave_index, waves.size())


## The player's stats = base stats with every held item applied.
func apply_items() -> void:
	var jumps_used := fighter.stats.air_jumps - fighter.jumps_left
	fighter.stats = item_pool.stats_for(base_stats, run)
	if overdrive_left > 0 and rules.core_boost != null:
		rules.core_boost.apply_stats(fighter.stats)
	fighter.jumps_left = maxi(0, fighter.stats.air_jumps - jumps_used)


# --- Exits ----------------------------------------------------------------------

func _open_exits() -> void:
	var ex := map.exits(run, run.cell)
	arena.set_exits(ex[&"left"], ex[&"right"], ex[&"bottom"])
	_set_phase(&"explore")


func _tick_explore() -> void:
	if fighter.is_ko():
		return
	var ex := arena.exit_taken(fighter.global_position, true)
	if ex == &"":
		return
	if boss_ready():
		_enter_boss()
		return
	_enter(map.neighbor(run.cell, ex), RunMap.ENTRY_SIDE[ex])


# --- Boss -----------------------------------------------------------------------

## Enough wave sets cleared: the next exit leads to the boss.
func boss_ready() -> bool:
	return boss != null and not run.at_boss and run.sets_cleared >= rules.boss_after_sets


func _enter_boss() -> void:
	run.percent = fighter.percent
	run.at_boss = true
	_clear_enemies()
	_arm_core()  # no core at the boss
	_build_arena(boss.arena, boss.arena_set)
	var at := arena.entry_point(&"left")
	_place_player(at)
	rng.seed = run.cell_seed(Vector2i(-1, -1), RunMap.SALT_AI)
	var b_at := arena.enemy_spawn(0)
	boss_fighter = EnemySpawner.spawn(self, boss.archetype, b_at, -1, 1, fighter, director, rng)
	boss_fighter.add_to_group(&"bosses")
	juice.watch_fighter(boss_fighter)
	boss_stocks = boss.stocks
	_set_phase(&"boss")
	boss_started.emit(boss)


func _boss_ko() -> void:
	boss_stocks -= 1
	if boss_stocks > 0:
		return  # it respawns on its own (Fighter ko state), invincible for a bit
	director.release(boss_fighter)
	boss_fighter.remove_from_group(&"fighters")
	boss_fighter.queue_free()
	boss_fighter = null
	run.enemies_kod += 1
	if boss.unlocks != null:
		Unlocks.unlock(boss.unlocks.id, save_path)
	juice.wave_cleared()
	_end(&"won")


# --- KOs ------------------------------------------------------------------------

func _on_fighter_ko(f: Fighter, _at: Vector3, _side: StringName) -> void:
	if f == boss_fighter and boss_fighter != null:
		_boss_ko()
		return
	if f == fighter:
		if overdrive_left > 0:
			overdrive_left = 0  # a KO ends Overdrive (like losing a star)
			apply_items()
		run.stocks -= 1
		if run.stocks <= 0:
			_end(&"lost")
		return
	if f in enemies:
		enemies.erase(f)
		director.release(f)
		run.enemies_kod += 1
		f.remove_from_group(&"fighters")
		f.queue_free()


func _clear_enemies() -> void:
	for e in enemies:
		e.remove_from_group(&"fighters")
		e.queue_free()
	enemies.clear()
	if boss_fighter != null:
		boss_fighter.remove_from_group(&"fighters")
		boss_fighter.queue_free()
		boss_fighter = null
	director.clear()
	_gap_left = 0


func _end(result: StringName) -> void:
	_hold_input(true)
	run.result = result
	world.set_physics_process(false)  # freeze the fight under the summary
	_set_phase(&"over")
	run_over.emit(result)


func _set_phase(p: StringName) -> void:
	phase = p
	phase_changed.emit(p)
