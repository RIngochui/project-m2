extends Node3D
## Gray-box room for tuning fighter movement.
## Handles blast-zone KOs, the follow camera, frame advance, the debug overlay
## and input recording (F2 record / stop, F3 replay the last recording).

## Leave these bounds and you're KO'd. In real rooms, the camera bounds will
## double as blast lines.
@export var blast_min := Vector2(-28, -14)
@export var blast_max := Vector2(28, 18)
@export var fighter_path: NodePath = ^"Fighter"
@export var spawn_path: NodePath = ^"Spawn"

var kos := 0
var _paused := false
var recorder: InputRecorder
var _replay: ReplayInput
var _status := ""
## Debug key requests, applied on the next physics tick so they never change
## gameplay state from _process.
var _want_record := false
var _want_replay := false

@onready var fighter: Fighter = get_node(fighter_path)
@onready var spawn: Marker3D = get_node(spawn_path)
@onready var camera: Camera3D = $Camera
@onready var overlay: Label = $Debug/Overlay


func _ready() -> void:
	fighter.global_position = spawn.global_position
	if fighter.input is PlayerInput:  # tests drive the fighter themselves
		recorder = InputRecorder.new(fighter.input)
		fighter.input = recorder
	camera.global_position = fighter.global_position + Vector3(0, 2.0, 16)


func _physics_process(_delta: float) -> void:
	_apply_recording_requests()
	if _replay != null and _replay.finished():
		_replay = null
		fighter.input = recorder
		_status = "replay done"
	var p := fighter.global_position
	if p.x < blast_min.x or p.x > blast_max.x or p.y < blast_min.y or p.y > blast_max.y:
		kos += 1
		fighter.respawn(spawn.global_position)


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
	if Input.is_action_just_pressed("debug_reset"):
		fighter.respawn(spawn.global_position)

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
			recorder.begin(at, fighter.facing)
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
		fighter.input = _replay
		_status = "replaying %d frames" % _replay.frames.size()


func _step_one_frame() -> void:
	get_tree().paused = false
	await get_tree().physics_frame  # frame N starts; the fighter runs in it
	await get_tree().physics_frame  # frame N+1 starts; pause before it runs
	get_tree().paused = true


func _overlay_text() -> String:
	var f := fighter
	var s := f.input.stick() if f.input else Vector2.ZERO
	var lines := PackedStringArray()
	lines.append("%s  frame %d%s" % [String(f.state).to_upper(), f.state_frame, "   [PAUSED]" if _paused else ""])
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
	lines.append("")
	lines.append("Move WASD/arrows  Jump Space  Airdodge/shield Shift  Walk hold Ctrl")
	lines.append("In shield: down = spot dodge, tap left/right = roll, Space = jump out")
	lines.append("P pause   . step frame   R reset   F1 hide   F2 record/stop   F3 replay")
	if _status != "":
		lines.append("rec: " + _status)
	return "\n".join(lines)
