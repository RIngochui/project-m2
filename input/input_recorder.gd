class_name InputRecorder
extends InputSource
## Wraps another InputSource and passes its input through unchanged. While
## `recording` is on it also logs every tick (stick, held buttons, extra
## presses) so ReplayInput can play it back frame for frame.
##
## File format (JSON), version 1:
##   {"version": 1, "start": {"x", "y", "facing"}, "tap_jump": bool,
##    "frames": [[stick_x, stick_y, held_bits, extra_press_bits], ...]}

const VERSION := 1
const DIR := "user://recordings"
const LAST_PATH := "user://recordings/last.json"

var inner: InputSource
var recording := false
var frames: Array = []
var start := {}

var _last_stick := Vector2.ZERO
var _last_held := 0


func _init(source: InputSource) -> void:
	super()
	inner = source
	tap_jump = source.tap_jump


## Starts a fresh recording. `start_pos` and `start_facing` are where the
## fighter is respawned when the recording is replayed.
func begin(start_pos: Vector3, start_facing: int) -> void:
	frames.clear()
	start = {"x": start_pos.x, "y": start_pos.y, "facing": start_facing}
	recording = true


## Stops recording and writes the file. Returns the path, or "" on failure.
func finish() -> String:
	recording = false
	if frames.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := "%s/rec_%s.json" % [DIR, Time.get_datetime_string_from_system().replace(":", "-")]
	var text := JSON.stringify(to_dict())
	for p in [path, LAST_PATH]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f == null:
			return ""
		f.store_string(text)
	return path


func to_dict() -> Dictionary:
	return {"version": VERSION, "start": start, "tap_jump": tap_jump, "frames": frames}


func _read_stick() -> Vector2:
	_last_stick = inner._read_stick()
	return _last_stick


func _read_buttons() -> int:
	_last_held = inner._read_buttons()
	return _last_held


func _read_presses() -> int:
	var presses := inner._read_presses()
	if recording:
		frames.append([_last_stick.x, _last_stick.y, _last_held, presses])
	return presses
