extends Node3D
## Gray-box room for tuning fighter movement and combat.
## Handles blast-zone KOs, the follow camera, frame advance, the debug overlay,
## input recording (F2 record / stop, F3 replay the last recording), the
## training dummy and the hitbox view (F4, on by default).

## Leave these bounds and you're KO'd. In real rooms, the camera bounds will
## double as blast lines.
@export var blast_min := Vector2(-28, -14)
@export var blast_max := Vector2(28, 18)
@export var fighter_path: NodePath = ^"Fighter"
@export var spawn_path: NodePath = ^"Spawn"
## Optional standing training dummy. It respawns where it started.
@export var dummy_path: NodePath = ^"Dummy"

var kos := 0
var dummy_kos := 0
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
## Percent F6 adds to the dummy.
const DUMMY_PERCENT_STEP := 30.0
## Where the dummy started; it respawns here.
var dummy_spawn := Vector3.ZERO

@onready var fighter: Fighter = get_node(fighter_path)
@onready var spawn: Marker3D = get_node(spawn_path)
@onready var camera: Camera3D = $Camera
@onready var overlay: Label = $Debug/Overlay
@onready var dummy: Fighter = get_node_or_null(dummy_path)
@onready var hitbox_view: Node3D = get_node_or_null(^"HitboxView")


func _ready() -> void:
	fighter.global_position = spawn.global_position
	if fighter.input is PlayerInput:  # tests drive the fighter themselves
		recorder = InputRecorder.new(fighter.input)
		fighter.input = recorder
	camera.global_position = fighter.global_position + Vector3(0, 2.0, 16)
	if dummy != null:
		dummy_spawn = dummy.global_position
		if not (dummy.input is ScriptedInput):  # tests drive the dummy themselves
			dummy.input = DummyInput.new(dummy)


func _physics_process(_delta: float) -> void:
	_apply_recording_requests()
	_apply_dummy_requests()
	if _replay != null and _replay.finished():
		_replay = null
		fighter.input = recorder
		_status = "replay done"
	if _out_of_bounds(fighter):
		kos += 1
		fighter.respawn(spawn.global_position)
	if dummy != null and _out_of_bounds(dummy):
		dummy_kos += 1
		dummy.respawn(dummy_spawn)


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


func _out_of_bounds(f: Fighter) -> bool:
	var p := f.global_position
	return p.x < blast_min.x or p.x > blast_max.x or p.y < blast_min.y or p.y > blast_max.y


func _process(delta: float) -> void:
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
		fighter.respawn(spawn.global_position)
		if dummy != null:
			dummy.respawn(dummy_spawn)

	var target := fighter.global_position + Vector3(0, 2.0, 16)
	camera.global_position = camera.global_position.lerp(target, 1.0 - exp(-6.0 * delta))
	if overlay.visible:
		overlay.text = _overlay_text()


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
	get_tree().paused = false
	await get_tree().physics_frame  # frame N starts; the fighter runs in it
	await get_tree().physics_frame  # frame N+1 starts; pause before it runs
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
	lines.append("stick (%+.2f, %+.2f)   KOs %d" % [s.x, s.y, kos])
	var hist := PackedStringArray()
	for h in f.history:
		hist.append("%s %d" % [h[0], h[1]])
	lines.append("prev: " + "  <  ".join(hist))
	if dummy != null:
		lines.append("YOU %.0f%%   DUMMY %.0f%%   dummy %s%s   hits %d   dummy KOs %d" % [
			f.percent, dummy.percent, String(dummy.state),
			(" (hitstun %d)" % dummy.hitstun_left) if dummy.hitstun_left > 0 else "", dummy.hits_taken, dummy_kos])
		var mode := (dummy.input as DummyInput).mode_name() if dummy.input is DummyInput else "scripted"
		var held := ""
		if dummy.state == &"grabbed":
			held = "   held %d frames left" % dummy.grab_timer
		lines.append("dummy mode: %s (F5)   dummy shield %.1f%s" % [mode, dummy.shield_health, held])
		lines.append("last hit: " + _hit_text(dummy.last_hit))
	lines.append("")
	lines.append("Move WASD/arrows  Jump Space  Airdodge/shield Shift  Walk hold Ctrl")
	lines.append("In shield: down = spot dodge, tap left/right = roll, Space = jump out")
	lines.append("Attack J / A button: tap = jab, again = jab 2, mash a 3rd tap = rapid kicks,")
	lines.append("    let jab 1 and jab 2 finish before each tap = knee (jab 3); tap again after the knee = rapid")
	lines.append("    tilt + J = tilts (forward tilt angles with up/down), flick + J = smash (hold J to charge), J in jumpsquat = up smash")
	lines.append("    in the air: J + direction = aerials. C-stick (right stick / T F G H / numpad 8 4 2 6) = smash or aerial")
	lines.append("Special K / X: neutral = wind-up punch (back early to turn it), up = flame dash recovery (aim with the stick)")
	lines.append("Grab L / RB, or attack while shielding. Holding: attack = pummel, stick = throw, grab = hold action")
	lines.append("Got hit: hold the stick on the last hitlag frame to DI. Tumbling: shield just before landing = tech")
	lines.append("Lying: up = stand, left/right = roll, attack = getup attack   F5 dummy mode   F6 dummy +%.0f%%" % DUMMY_PERCENT_STEP)
	lines.append("P pause   . step frame   R reset (clears %%)   F1 hide   F2 record/stop   F3 replay   F4 hitboxes %s"
			% ("on" if hitbox_view != null and hitbox_view.visible else "off"))
	if _status != "":
		lines.append("rec: " + _status)
	return "\n".join(lines)
