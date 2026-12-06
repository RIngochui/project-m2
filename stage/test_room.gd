extends Node3D
## Gray-box room for tuning fighter movement and combat: the training room.
## Sets up blast zones and spawn points (the CombatWorld does the KOs), the
## fight camera, hit feedback (Juice), frame advance, the debug overlay,
## input recording (F2 record / stop, F3 replay the last recording), the
## training dummy (F5 / F6), the
## hitbox view (F4, on by default), reset (R), the percent HUD, the frame data
## readout and the combo counter.
##
## Traps (Phase 3): a vent fan, an electrified fence and a trash compactor on
## the left half of the main floor, and a kill volume in the pit by the
## pillar. Grab an enemy at its finish percent next to a trap (or at a ledge
## over the pit) and down throw to finish it (docs/DESIGN.md, Finishers).
## R re-arms every trap.
##
## Crowd mode (F7): spawns a wave of enemies (three grunt types and an elite)
## that fight the player, with an AttackDirector handing out attack tokens.
## F7 again clears them. KO'd enemies are removed. Enemy AI randomness comes
## from one RandomNumberGenerator seeded with room_seed.
##
## Camera and blast lines: camera_bounds is the one source. The FightCamera
## never shows past it, and the blast lines are it grown by blast_margin
## (BlastZones.from_bounds), computed once on ready.
##
## Juice (combat/juice.gd, tuned by juice_settings): screen shake, KO flash,
## hit sparks, and slow motion when the last enemy of an F7 wave is KO'd.
## Slow motion only runs with a live player (same check as the recorder), so
## scripted tests run at full speed unless they enable world.slow_motion.
##
## Everything training-related here is read-only display: it listens to
## CombatWorld.hit_landed / fighter_ko and Fighter.move_started (all emitted in
## physics) and keeps its own display records. Debug keys are read in
## _process but applied in the next physics tick.

## Camera bounds (meters, gameplay plane; position = bottom-left corner): the
## camera never shows past this rectangle.
@export var camera_bounds := Rect2(-24.0, -10.0, 48.0, 24.0)
## Blast lines sit this far outside the camera bounds (meters). Cross one and
## you're KO'd (the top one only in hitstun or tumble).
@export var blast_margin := 4.0
## Hit feedback tuning: shake, KO flash, sparks, slow motion. Null = defaults.
@export var juice_settings: JuiceSettings
@export var fighter_path: NodePath = ^"Fighter"
@export var spawn_path: NodePath = ^"Spawn"
## Optional standing training dummy. It respawns where it started.
@export var dummy_path: NodePath = ^"Dummy"
## Seed of the room's RandomNumberGenerator (all enemy AI randomness). Same
## seed and same player inputs = same fight. A run will set this from its seed.
@export var room_seed := 1
## The crowd F7 spawns, in order (fighter ids follow it). Empty = three grunt
## types and an elite.
@export var wave: Array[EnemyArchetype] = []
## Where the wave spawns (x, meters, on the main floor), by wave index.
@export var wave_spawn_x: Array[float] = [-4.5, 5.5, 6.8, -6.5]
## Most fighters in the room at once, player and dummy included.
@export var max_fighters := 8
## Attack tokens the enemies share (AttackDirector.max_tokens).
@export var max_tokens := 3

const DEFAULT_WAVE := [
	preload("res://enemies/archetypes/baton_grunt.tres"),
	preload("res://enemies/archetypes/rusher.tres"),
	preload("res://enemies/archetypes/grabber.tres"),
	preload("res://enemies/archetypes/elite.tres"),
]

var _paused := false
var recorder: InputRecorder
var _replay: ReplayInput
var _status := ""
## Debug key requests, applied on the next physics tick so they never change
## gameplay state from _process.
var _want_record := false
var _want_replay := false
var _want_dummy_mode := false
var _want_dummy_percent := false
var _want_reset := false
var _want_wave := false
## Hands out attack tokens to the enemies. Created on ready; owned by the room.
var director: AttackDirector
## The room's blast lines, from camera_bounds + blast_margin (set on ready).
var blast_zones: BlastZones
## Hit feedback: shake, flash, sparks, slow motion. Created on ready.
var juice: Juice
## The room's one seeded RandomNumberGenerator (enemy AI).
var rng := RandomNumberGenerator.new()
## Enemies the room spawned and that are still alive.
var enemies: Array[Fighter] = []
## Percent F6 adds to the dummy.
const DUMMY_PERCENT_STEP := 30.0
## Where the dummy started; it respawns here.
var dummy_spawn := Vector3.ZERO

## Training readout (display only). The player's last move started.
var last_move: MoveData = null
## The player's last hit: {move, frame, stun, shielded, advantage, aerial,
## throw}. Advantage is FrameData.advantage; empty until a hit lands.
var last_hit_info := {}
## Combo counters by target fighter_id (see combo_of).
var combos := {}

@onready var fighter: Fighter = get_node(fighter_path)
@onready var spawn: Marker3D = get_node(spawn_path)
@onready var camera: FightCamera = $Camera
@onready var overlay: Label = $Debug/Overlay
@onready var dummy: Fighter = get_node_or_null(dummy_path)
@onready var hitbox_view: Node3D = get_node_or_null(^"HitboxView")
@onready var world: CombatWorld = get_node_or_null(^"CombatWorld")
@onready var percent_label: Label = get_node_or_null(^"Debug/Percent")


func _ready() -> void:
	fighter.global_position = spawn.global_position
	fighter.spawn_point = spawn.global_position
	if fighter.input is PlayerInput:  # tests drive the fighter themselves
		recorder = InputRecorder.new(fighter.input)
		fighter.input = recorder
	if dummy != null:
		dummy_spawn = dummy.global_position
		dummy.spawn_point = dummy_spawn
		if not (dummy.input is ScriptedInput):  # tests drive the dummy themselves
			dummy.input = DummyInput.new(dummy)
	blast_zones = BlastZones.from_bounds(camera_bounds, blast_margin)
	_place_blast_markers()
	camera.bounds = camera_bounds
	camera.target = fighter
	camera.snap()
	if world != null:
		world.blast_zones = blast_zones
		world.hit_landed.connect(_on_hit_landed)
		world.fighter_ko.connect(_on_fighter_ko)
		world.slow_motion.enabled = recorder != null  # live player only; tests opt in
	fighter.move_started.connect(_on_move_started)
	rng.seed = room_seed
	director = AttackDirector.new()
	director.name = "AttackDirector"
	director.max_tokens = max_tokens
	director.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(director)
	if world != null:
		# Step with the fighters (before them), so slow motion pauses it too.
		director.set_physics_process(false)
		world.tick_started.connect(func(_t: int) -> void: director.step())
		juice = Juice.new()
		juice.name = "Juice"
		juice.settings = juice_settings
		add_child(juice)
		juice.setup(world, camera, self)
		juice.watch_fighter(fighter)
		if dummy != null:
			juice.watch_fighter(dummy)
		for t in traps():
			juice.watch_trap(t)
	if wave.is_empty():
		wave.assign(DEFAULT_WAVE)


## Moves the blast line markers (if the scene has them) onto blast_zones.
func _place_blast_markers() -> void:
	var r := blast_zones.rect()
	var c := r.get_center()
	_place_marker(^"BlastBottom", Vector3(c.x, r.position.y, 0.0), Vector3(r.size.x, 0.1, 0.1))
	_place_marker(^"BlastTop", Vector3(c.x, r.end.y, 0.0), Vector3(r.size.x, 0.1, 0.1))
	_place_marker(^"BlastLeft", Vector3(r.position.x, c.y, 0.0), Vector3(0.1, r.size.y, 0.1))
	_place_marker(^"BlastRight", Vector3(r.end.x, c.y, 0.0), Vector3(0.1, r.size.y, 0.1))


func _place_marker(path: NodePath, at: Vector3, size: Vector3) -> void:
	var m := get_node_or_null(path) as MeshInstance3D
	if m == null:
		return
	var box: BoxMesh = (m.mesh as BoxMesh).duplicate() if m.mesh is BoxMesh else BoxMesh.new()
	box.size = size
	m.mesh = box
	m.position = at


func _physics_process(_delta: float) -> void:
	_apply_recording_requests()
	_apply_dummy_requests()
	_apply_reset_request()
	if _want_wave:
		_want_wave = false
		toggle_wave()
	if _replay != null and _replay.finished():
		_replay = null
		fighter.input = recorder
		_status = "replay done"


## R: everyone back to their spawn at 0%, KO counts and combos cleared,
## traps re-armed.
func _apply_reset_request() -> void:
	if not _want_reset:
		return
	_want_reset = false
	fighter.respawn(spawn.global_position)
	fighter.kos = 0
	if dummy != null:
		dummy.respawn(dummy_spawn)
		dummy.kos = 0
	for e in enemies:
		e.respawn(e.spawn_point)
	director.clear()
	_rearm_traps()
	for c: ComboCounter in combos.values():
		c.reset()
	last_hit_info = {}


func _rearm_traps() -> void:
	for t in traps():
		t.rearm()


## The room's traps (any order; the CombatWorld sorts them for gameplay).
func traps() -> Array[Trap]:
	var out: Array[Trap] = []
	for n in get_tree().get_nodes_in_group(&"traps"):
		var t := n as Trap
		if t != null and is_ancestor_of(t):
			out.append(t)
	return out


# --- Training readout (display only) -------------------------------------------------------

func _on_move_started(m: MoveData) -> void:
	last_move = m


## Combo counter for hits on `target` (created on first use).
func combo_of(target: Fighter) -> ComboCounter:
	if not combos.has(target.fighter_id):
		combos[target.fighter_id] = ComboCounter.new()
	return combos[target.fighter_id]


## Records the combo and, for the player's hits, the frame advantage.
func _on_hit_landed(attacker: Fighter, target: Fighter, _hitbox: HitboxData, shielded: bool) -> void:
	var rec := target.last_hit
	var dmg: float = rec.get("damage", 0.0)
	if not shielded:
		combo_of(target).record(rec.get("combo", false), dmg)
	var m := attacker.current_move
	if attacker != fighter or m == null or rec.get("env", false):
		return  # body hits and traps aren't the move's frame data
	var is_throw := m.throw_hit != null
	if not shielded and not rec.has("kb"):
		return  # pummel: the target stays held, no stun to compare
	var frame: int = rec.get("move_frame", 0)
	if is_throw:
		frame = m.throw_release_frame
	var stun: int = Knockback.shield_stun(world.rules, dmg) if shielded else int(rec.get("hitstun", 0))
	var diff: int = 0 if is_throw else int(rec.get("hitlag", 0)) - Knockback.hitlag(world.rules, dmg)
	last_hit_info = {
		"move": m.id, "frame": frame, "stun": stun, "shielded": shielded, "throw": is_throw,
		"aerial": m.usable_in_air and not m.usable_on_ground,
		"advantage": FrameData.advantage(m, frame, stun, attacker.hit_follow_up(), diff),
	}


## A KO'd enemy is gone for good; the last one of a wave starts the slow
## motion. (The KO burst, flash and shake are Juice's.)
func _on_fighter_ko(f: Fighter, _at: Vector3, _side: StringName) -> void:
	if f in enemies:
		enemies.erase(f)
		director.release(f)
		f.queue_free()
		if enemies.is_empty() and juice != null:
			juice.wave_cleared()


# --- Crowd mode (F7) -----------------------------------------------------------------------

## F7: spawn a wave if no enemies are left, else clear them.
func toggle_wave() -> void:
	if enemies.is_empty():
		spawn_wave()
	else:
		clear_wave()


## Spawns `wave` at wave_spawn_x, facing the player, without going over
## max_fighters. Returns the enemies spawned.
func spawn_wave() -> Array[Fighter]:
	var out: Array[Fighter] = []
	for i in wave.size():
		var x: float = wave_spawn_x[i % wave_spawn_x.size()]
		var e := spawn_enemy(wave[i], Vector3(x, 0.05, 0.0))
		if e == null:
			break
		out.append(e)
	return out


## One enemy of `archetype` at `at` fighting the player, or null if the room
## is full (max_fighters).
func spawn_enemy(archetype: EnemyArchetype, at: Vector3) -> Fighter:
	var all := _all_fighters()
	if all.size() >= max_fighters:
		return null
	var id := 0
	for f in all:
		id = maxi(id, f.fighter_id + 1)
	var face := 1 if at.x < fighter.global_position.x else -1
	var e := EnemySpawner.spawn(self, archetype, at, face, id, fighter, director, rng)
	enemies.append(e)
	if juice != null:
		juice.watch_fighter(e)
	return e


func clear_wave() -> void:
	for e in enemies:
		e.remove_from_group(&"fighters")  # out of this tick's lists right away
		e.queue_free()
	enemies.clear()
	director.clear()


func _all_fighters() -> Array[Fighter]:
	var out: Array[Fighter] = [fighter]
	out.append_array(_others())
	return out


## Bottom HUD: every fighter's percent and KOs.
func _percent_text() -> String:
	var parts := PackedStringArray()
	var crowd := PackedStringArray()
	var all: Array[Fighter] = [fighter]
	all.append_array(_others())
	for f in all:
		if f.input is EnemyInput:
			var e := f.input as EnemyInput
			crowd.append("%s %.0f%%%s" % [e.archetype.display_name.to_upper(), f.percent, "*" if e.has_token() else ""])
			continue
		var who := "YOU" if f == fighter else ("DUMMY" if f == dummy else "FIGHTER %d" % f.fighter_id)
		var note := ""
		if f.is_ko():
			note = "  (respawning)"
		elif f.invincible_frames > 0:
			note = "  (invincible %d)" % f.invincible_frames
		parts.append("%s %.0f%%  KOs %d%s" % [who, f.percent, f.kos, note])
	var text := "        ".join(parts)
	if not crowd.is_empty():
		text = "      ".join(crowd) + "\n" + text  # the label grows upward
	return text


func _frame_data_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("FRAME DATA  " + (FrameData.describe(last_move) if last_move != null else "(no move yet)"))
	if last_hit_info.is_empty():
		lines.append("    last hit: none")
	else:
		var h := last_hit_info
		var notes := ""
		if h.throw:
			notes = "   (throw: from the release frame)"
		elif h.aerial:
			notes = "   (aerial: from its full length; landing changes it)"
		lines.append("    last hit: %s frame %d   %s %+d   (defender %s %d)%s" % [h.move, h.frame,
			"on shield" if h.shielded else "on hit", h.advantage, "shieldstun" if h.shielded else "hitstun",
			h.stun, notes])
	if dummy != null:
		var c := combo_of(dummy)
		var live := "   LIVE" if dummy.is_stunned() and c.hits > 0 else ""
		lines.append("    combo on dummy: %d hits, %.0f%%%s   best %d hits, %.0f%%" % [c.hits, c.damage, live,
			c.best_hits, c.best_damage])
	return lines


## F5 cycles the dummy's behaviour, F6 adds percent. Applied in the physics
## tick like every debug request.
func _apply_dummy_requests() -> void:
	if dummy == null:
		return
	if _want_dummy_mode and dummy.input is DummyInput:
		(dummy.input as DummyInput).next_mode()
	if _want_dummy_percent:
		dummy.percent = minf(dummy.percent + DUMMY_PERCENT_STEP, dummy.rules.max_percent)
	_want_dummy_mode = false
	_want_dummy_percent = false


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("debug_pause"):
		_paused = not _paused
		get_tree().paused = _paused
	if Input.is_action_just_pressed("debug_step") and _paused:
		_step_one_frame()
	if Input.is_action_just_pressed("debug_overlay"):
		overlay.visible = not overlay.visible
	if Input.is_action_just_pressed("debug_record"):
		_want_record = true
	if Input.is_action_just_pressed("debug_replay"):
		_want_replay = true
	if Input.is_action_just_pressed("debug_dummy_mode"):
		_want_dummy_mode = true
	if Input.is_action_just_pressed("debug_dummy_percent"):
		_want_dummy_percent = true
	if Input.is_action_just_pressed("debug_hitboxes") and hitbox_view != null:
		hitbox_view.visible = not hitbox_view.visible
	if Input.is_action_just_pressed("debug_reset"):
		_want_reset = true
	if Input.is_action_just_pressed("debug_wave"):
		_want_wave = true

	if overlay.visible:
		overlay.text = _overlay_text()
	if percent_label != null:
		percent_label.text = _percent_text()


func _apply_recording_requests() -> void:
	if recorder == null:
		return
	if _want_record:
		_want_record = false
		if recorder.recording:
			var path := recorder.finish()
			_status = "saved %s (%d frames)" % [path, recorder.frames.size()] if path != "" else "nothing recorded"
		elif _replay == null:
			# Respawn in place so the replay starts from the same state.
			var at := fighter.global_position
			fighter.respawn(at)
			_rearm_traps()  # recordings and replays start with every trap armed
			recorder.begin(at, fighter.facing, _snapshot_others())
			_status = "recording..."
	if _want_replay:
		_want_replay = false
		if recorder.recording or _replay != null:
			return
		_replay = ReplayInput.load_file(InputRecorder.LAST_PATH)
		if _replay == null:
			_status = "no recording to replay"
			return
		fighter.respawn(_replay.start_position())
		fighter.facing = _replay.start_facing()
		_restore_others(_replay.start_others())
		_rearm_traps()
		fighter.input = _replay
		_status = "replaying %d frames" % _replay.frames.size()


## Every fighter in the room except the player.
func _others() -> Array[Fighter]:
	var out: Array[Fighter] = []
	for n in get_tree().get_nodes_in_group(&"fighters"):
		var f := n as Fighter
		if f != null and f != fighter and is_ancestor_of(f):
			out.append(f)
	return out


## Respawns the other fighters in place (keeping their percent) and returns
## their state, so a replay can start them exactly the same way.
func _snapshot_others() -> Array:
	var out: Array = []
	for f in _others():
		var p := f.global_position
		var pct := f.percent
		var face := f.facing
		f.respawn(p)
		f.facing = face
		f.percent = pct
		out.append({"id": f.fighter_id, "x": p.x, "y": p.y, "facing": face, "percent": pct})
	return out


func _restore_others(others: Array) -> void:
	for o: Dictionary in others:
		for f in _others():
			if f.fighter_id == int(o.get("id", -1)):
				f.respawn(Vector3(o.get("x", 0.0), o.get("y", 0.0), 0.0))
				f.facing = int(o.get("facing", 1))
				f.percent = float(o.get("percent", 0.0))


func _step_one_frame() -> void:
	var t := world.tick if world != null else -1
	get_tree().paused = false
	await get_tree().physics_frame  # frame N starts; the fighter runs in it
	await get_tree().physics_frame  # frame N+1 starts; pause before it runs
	while world != null and world.tick == t:  # slow motion skipped frame N: one more
		await get_tree().physics_frame
	get_tree().paused = true


## One-line summary of a CombatWorld hit record.
func _hit_text(h: Dictionary) -> String:
	if h.is_empty():
		return "none"
	if not h.has("move"):
		return "none"
	var t := "%s hitbox %d on frame %d, %.0f%%, hitlag %d" % [h.move, h.priority, h.move_frame, h.damage, h.hitlag]
	if h.shielded:
		return t + " (shield)"
	if not h.has("kb"):
		return t + " (pummel)"
	return t + "
    KB %.1f   hitstun %d   angle %.0f   launch %.1f deg (DI %+.1f)%s" % [
		h.kb, h.hitstun, h.angle, h.get("launch_angle", 0.0), h.get("di", 0.0),
		"   TUMBLE" if h.kb >= dummy.rules.tumble_threshold else ""]


func _overlay_text() -> String:
	var f := fighter
	var s := f.input.stick() if f.input else Vector2.ZERO
	var lines := PackedStringArray()
	var paused := "   [PAUSED]" if _paused else ""
	if f.hitlag_frames > 0:
		paused = "   hitlag %d%s" % [f.hitlag_frames, paused]
	if f.is_attacking():
		var charge := ""
		if f.current_move.charge_frame > 0:
			charge = "   charge %d/%d (x%.3f)" % [f.charge_frames(), f.rules.smash_charge_frames, f.damage_scale()]
		lines.append("%s %s  frame %d/%d%s%s" % [String(f.state).to_upper(), f.current_move.id, f.state_frame,
				f.current_move.total_frames, charge, paused])
	else:
		lines.append("%s  frame %d%s" % [String(f.state).to_upper(), f.state_frame, paused])
	var cont := f.continue_frames_left()
	var j2 := f.moveset.get_move(&"jab_2") if f.moveset != null else null
	lines.append("jab toggles %d counted, %d dropped (%s = rapid)%s" % [f.jab_toggles, f.jab_toggles_dropped,
			str(j2.toggle_chain_count) if j2 != null else "-",
			("   idle continuable: %d frames" % cont) if cont > 0 else ""])
	lines.append("vel  x %+.2f  y %+.2f  (units/frame)" % [f.vel.x, f.vel.y])
	lines.append("ground %s%s   jumps %d   airdodge %s" % [
		"yes" if f.is_grounded() else "no",
		" (platform)" if f.on_platform else "",
		f.jumps_left,
		"ready" if f.airdodge_available else "used"])
	lines.append("fastfall %s   intangible %d   facing %s" % [
		"yes" if f.fastfalling else "no", f.intangible_frames, "R" if f.facing > 0 else "L"])
	lines.append("shield %.1f / %.0f" % [f.shield_health, f.stats.shield_max])
	lines.append("stick (%+.2f, %+.2f)   KOs %d" % [s.x, s.y, f.kos])
	var hist := PackedStringArray()
	for h in f.history:
		hist.append("%s %d" % [h[0], h[1]])
	lines.append("prev: " + "  <  ".join(hist))
	if dummy != null:
		lines.append("YOU %.0f%%   DUMMY %.0f%%   dummy %s%s   hits %d   dummy KOs %d" % [
			f.percent, dummy.percent, String(dummy.state),
			(" (hitstun %d)" % dummy.hitstun_left) if dummy.hitstun_left > 0 else "", dummy.hits_taken, dummy.kos])
		var mode := (dummy.input as DummyInput).mode_name() if dummy.input is DummyInput else "scripted"
		var held := ""
		if dummy.state == &"grabbed":
			held = "   held %d frames left" % dummy.grab_timer
		lines.append("dummy mode: %s (F5)   dummy shield %.1f%s" % [mode, dummy.shield_health, held])
		lines.append("last hit: " + _hit_text(dummy.last_hit))
	lines.append_array(_frame_data_lines())
	var trap_states := PackedStringArray()
	for t in traps():
		trap_states.append("%s %s" % [t.name, t.state])
	if not trap_states.is_empty():
		lines.append("traps: " + "   ".join(trap_states))
	lines.append("")
	lines.append("Move WASD/arrows  Jump Space  Airdodge/shield Shift  Walk hold Ctrl")
	lines.append("In shield: down = spot dodge, tap left/right = roll, Space = jump out")
	lines.append("Attack J / A button: tap = jab, again = jab 2, mash a 3rd tap = rapid kicks,")
	lines.append("    let jab 1 and jab 2 finish before each tap = knee (jab 3); tap again after the knee = rapid")
	lines.append("    tilt + J = tilts (forward tilt angles with up/down), flick + J = smash (hold J to charge), J in jumpsquat = up smash")
	lines.append("    in the air: J + direction = aerials. C-stick (right stick / T F G H / numpad 8 4 2 6) = smash or aerial")
	lines.append("Special K / X: neutral = wind-up punch (back early to turn it), up = flame dash recovery (aim with the stick)")
	lines.append("    side = lunging uppercut (air: downward strike, then helpless), down = sliding flame kick (air: diving kick)")
	lines.append("Grab L / RB, or attack while shielding. Holding: attack = pummel, stick = throw, down throw at the finish % next to a trap or a ledge = finisher")
	lines.append("    traps (left half): vent fan, electric fence, trash compactor; lamp white = in range; one use each, R re-arms")
	lines.append("Got hit: hold the stick on the last hitlag frame to DI. Tumbling: shield just before landing = tech")
	lines.append("Lying: up = stand, left/right = roll, attack = getup attack   F5 dummy mode   F6 dummy +%.0f%%" % DUMMY_PERCENT_STEP)
	lines.append("P pause   . step frame   R reset (clears %%, KOs, combos)   F1 hide   F2 record/stop   F3 replay   F4 hitboxes %s"
			% ("on" if hitbox_view != null and hitbox_view.visible else "off"))
	lines.append("F7 crowd: spawn a wave (3 grunts + riot-shield elite) / clear it   enemies %d   attack tokens %d/%d in use (* in HUD)"
			% [enemies.size(), director.used(), director.max_tokens])
	var slow := world.slow_motion if world != null else null
	lines.append("camera zoom %.1f m (%.0f-%.0f)   slow motion %s" % [camera.global_position.z, camera.min_distance,
			camera.max_distance, ("%d frames left, 1/%d speed" % [slow.frames_left, slow.factor]) if slow != null
			and slow.is_active() else ("ready" if slow != null and slow.enabled else "off")])
	if _status != "":
		lines.append("rec: " + _status)
	return "\n".join(lines)
