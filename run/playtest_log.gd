class_name PlaytestLog
extends Node
## Records a playtest so it can be studied afterwards: one JSON event per
## line (fights, hits, KOs and their causes, items, timings, a position
## sample every half second) plus the player's raw input for every fight
## frame (InputRecorder format). Off unless the game was started with
## `--record` after `--` on the command line:
##     godot --path . -- --record
## Files go to `playtests/<date-time>/` in the project folder (git
## ignores it), or the folder given as `--record=<dir>`.
##
## Read-only on the game: it listens to signals and reads state. Summarize
## with `python tools/playtest_report.py`.

const DEFAULT_DIR := "res://playtests"
## Physics ticks between position samples.
const SAMPLE_EVERY := 30

var room: RunRoom
var dir := ""
var recorder: InputRecorder
var _file: FileAccess
var _ticks := 0
var _wave_damage := 0.0
var _wave_start := 0
## fighter instance id -> who last hit it (for KO causes).
var _last_by := {}


## True if this launch asked for recording.
static func wanted() -> bool:
	return _arg() != ""


static func _arg() -> String:
	for a in OS.get_cmdline_user_args():
		if a == "--record" or a.begins_with("--record="):
			return a
	return ""


## Folder for this session (from --record=<dir>, else res://playtests).
static func base_dir() -> String:
	var a := _arg()
	var d := a.substr(9) if a.begins_with("--record=") else DEFAULT_DIR
	return ProjectSettings.globalize_path(d) if d.begins_with("res://") or d.begins_with("user://") else d


## Hooks up to `r` and starts a session file. Call after the room is ready.
func attach(r: RunRoom, folder := "") -> void:
	room = r
	var base := folder if folder != "" else base_dir()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	dir = "%s/%s" % [base, stamp]
	DirAccess.make_dir_recursive_absolute(dir)
	_file = FileAccess.open(dir + "/events.jsonl", FileAccess.WRITE)
	var w := r.world
	w.hit_landed.connect(_on_hit)
	w.fighter_ko.connect(_on_ko)
	w.tick_started.connect(_on_tick)
	r.arena_entered.connect(_on_arena)
	r.reward_offered.connect(_on_offer)
	r.reward_chosen.connect(_on_chosen)
	r.wave_started.connect(_on_wave)
	r.run_over.connect(_on_over)
	r.bomb_armed.connect(func(frames: int) -> void: log_event("bomb_armed", {"frames": frames}))
	r.bomb_defused.connect(func() -> void: log_event("bomb_defused", {"frames_left": r.bomb_left, "of": r.bomb_total}))
	r.core_spawned.connect(func() -> void: log_event("core_spawned", {}))
	r.core_broken.connect(func(frames: int) -> void: log_event("core_broken", {
		"after": r.power_core.frame if is_instance_valid(r.power_core) else -1, "boost": frames}))
	r.core_escaped.connect(func() -> void: log_event("core_escaped", {
		"hp_left": snappedf(r.power_core.hp_left, 0.1) if is_instance_valid(r.power_core) else -1.0}))
	r.bomb_exploded.connect(func() -> void: log_event("bomb_exploded", {"enemies_left": r.enemies.size(), "wave": r.wave_index}))
	r.boss_started.connect(func(b: BossData) -> void: log_event("boss_start", {"boss": String(b.resource_path.get_file())}))
	r.fighter.barrier_shocked.connect(func(side: int, ko: bool) -> void:
		log_event("player_barrier", {"side": side, "ko": ko, "percent": r.fighter.percent}))
	_watch(r.fighter)
	if r.fighter.input is PlayerInput:
		recorder = InputRecorder.new(r.fighter.input)
		r.fighter.input = recorder
		recorder.begin(r.fighter.global_position, r.fighter.facing)
	log_event("session", {"date": Time.get_datetime_string_from_system(), "version": 1})


func log_event(kind: String, data := {}) -> void:
	if _file == null:
		return
	var e := {"e": kind, "f": room.run.frames if room != null and room.run != null else 0}
	e.merge(data)
	_file.store_line(JSON.stringify(e))
	_file.flush()


## Who a fighter is in the log: "player", or the enemy archetype name.
func who(f: Fighter) -> String:
	if f == null:
		return "?"
	if f == room.fighter:
		return "player"
	if f == room.boss_fighter:
		return "boss"
	var ai := f.input as EnemyInput
	if ai != null and ai.archetype != null:
		return ai.archetype.resource_name if ai.archetype.resource_name != "" else ai.archetype.display_name
	return "enemy"


func _on_tick(_t: int) -> void:
	_ticks += 1
	if _ticks % SAMPLE_EVERY != 0 or room.run == null or room.phase == &"over":
		return
	var p := room.fighter
	log_event("sample", {
		"x": snappedf(p.global_position.x, 0.01), "y": snappedf(p.global_position.y, 0.01),
		"state": String(p.state), "percent": p.percent, "enemies": room.enemies.size(),
		"phase": String(room.phase),
	})


func _on_hit(attacker: Fighter, target: Fighter, h: HitboxData, shielded: bool) -> void:
	var rec := target.last_hit
	var data := {
		"by": who(attacker), "to": who(target), "move": String(rec.get("move", "")),
		"damage": snappedf(float(rec.get("damage", h.damage if h != null else 0.0)), 0.1),
		"kb": snappedf(float(rec.get("kb", 0.0)), 0.1), "shield": shielded,
		"percent": snappedf(target.percent, 0.1),
	}
	if data.move == "bomb":
		data.by = "bomb"
	if String(data.move).begins_with("trap_"):
		data.move = "trap"  # trap hits carry a node id; one name is enough
	if attacker.current_move != null and data.move == "":
		data.move = String(attacker.current_move.resource_path.get_file().get_basename())
	_last_by[target.get_instance_id()] = data.by
	if target == room.fighter and not shielded:
		_wave_damage += float(data.damage)
	log_event("hit", data)


func _on_ko(f: Fighter, at: Vector3, side: StringName) -> void:
	log_event("ko", {
		"who": who(f), "side": String(side), "percent": snappedf(f.percent, 0.1),
		"x": snappedf(at.x, 0.01), "y": snappedf(at.y, 0.01),
		"last_hit_by": String(_last_by.get(f.get_instance_id(), "")),
		"stocks": room.run.stocks if f == room.fighter else -1,
	})


func _on_arena(cell: Vector2i) -> void:
	if room.arena != null:
		for t in room.arena.traps():
			if not t.fired.is_connected(_on_trap):
				t.fired.connect(_on_trap.bind(t))
	log_event("arena", {
		"cell": [cell.x, cell.y], "layout": String(room.arena.layout.id) if room.arena != null else "",
		"cleared_before": room.run.clears_at(cell), "waves_cleared": room.run.waves_cleared,
		"stocks": room.run.stocks, "percent": room.fighter.percent,
	})


func _on_trap(victim: Fighter, by: Fighter, t: Trap) -> void:
	log_event("trap", {"trap": t.get_script().resource_path.get_file().get_basename(), "victim": who(victim), "by": who(by)})
	if victim != null:
		_last_by[victim.get_instance_id()] = "trap"


const TECH_STATES := [&"tech_in_place", &"tech_roll", &"wall_tech", &"ceiling_tech"]


## Techs and floor/wall bounces, for "why didn't that spike bounce?".
func _watch(f: Fighter) -> void:
	if f.state_changed.is_connected(_on_state.bind(f)):
		return
	f.state_changed.connect(_on_state.bind(f))
	f.bounced.connect(func(surface: StringName) -> void:
		log_event("bounce", {"who": who(f), "surface": String(surface), "percent": f.percent}))


func _on_state(_from: StringName, to: StringName, f: Fighter) -> void:
	if to in TECH_STATES:
		log_event("tech", {"who": who(f), "kind": String(to), "percent": f.percent,
			"last_move": String(f.last_hit.get("move", ""))})
	elif to == &"grabbed":
		log_event("grabbed", {"who": who(f), "airborne": not f.is_grounded(), "percent": f.percent})


func _on_wave(index: int, kinds: Array) -> void:
	for e in room.enemies:
		_watch(e)
	if index > 1:
		log_event("wave_end", {"wave": index - 1, "frames": room.run.frames - _wave_start, "damage_taken": _wave_damage})
	_wave_start = room.run.frames
	_wave_damage = 0.0
	log_event("wave", {"wave": index, "of": room.waves.size(), "enemies": kinds, "waves_cleared": room.run.waves_cleared})


func _on_offer(items: Array[ItemData]) -> void:
	log_event("wave_end", {"wave": room.wave_index, "frames": room.run.frames - _wave_start, "damage_taken": _wave_damage, "set_done": true})
	log_event("offer", {"items": items.map(func(i: ItemData) -> String: return String(i.id)),
		"held": room.run.items.map(func(i: StringName) -> String: return String(i))})


func _on_chosen(item: StringName, replace: int) -> void:
	log_event("choose", {"item": String(item), "replace": replace,
		"held": room.run.items.map(func(i: StringName) -> String: return String(i))})


func _on_over(result: StringName) -> void:
	var r := room.run
	log_event("run_over", {
		"result": String(result), "waves_cleared": r.waves_cleared, "sets_cleared": r.sets_cleared,
		"enemies_kod": r.enemies_kod, "frames": r.frames,
		"items": r.items.map(func(i: StringName) -> String: return String(i)),
	})
	save_inputs()


## Writes the raw inputs so far (called at run end and when the room closes).
func save_inputs() -> void:
	if recorder == null or recorder.frames.is_empty():
		return
	var f := FileAccess.open(dir + "/inputs.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(recorder.to_dict()))


func _exit_tree() -> void:
	save_inputs()
	log_event("session_end", {"frames": room.run.frames if room != null and room.run != null else 0})
	_file = null
