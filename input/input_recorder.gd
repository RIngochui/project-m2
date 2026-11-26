class_name InputRecorder
extends InputSource
## Wraps another InputSource and passes its input through unchanged. While
## `recording` is on it also logs every tick (stick, held buttons, extra
## presses) so ReplayInput can play it back frame for frame.
##
## File format (JSON), version 3:
##   {"version": 3, "start": {"x", "y", "facing", "others": [...]}, "tap_jump": bool,
##    "frames": [[stick_x, stick_y, held_bits, extra_press_bits, cstick_x, cstick_y], ...]}
## The two C-stick values are new in version 3; older frames (4 values) replay
## with a centered C-stick.
## "others" (new in version 2) holds the starting state of every other fighter
## in the room: {"id", "x", "y", "facing", "percent"}. Version 1 files (no
## "others") still load.

const VERSION := 3
const MIN_VERSION := 1
const DIR := "user://recordings"
const LAST_PATH := "user://recordings/last.json"

var inner: InputSource
var recording := false
var frames: Array = []
var start := {}

var _last_stick := Vector2.ZERO
var _last_held := 0
var _last_cstick := Vector2.ZERO


func _init(source: InputSource) -> void:
	super()
	inner = source
	tap_jump = source.tap_jump


## Starts a fresh recording. `start_pos` and `start_facing` are where the
## fighter is respawned when the recording is replayed. `others` is the
## starting state of the other fighters (see the file format above).
func begin(start_pos: Vector3, start_facing: int, others: Array = []) -> void:
	frames.clear()
	start = {"x": start_pos.x, "y": start_pos.y, "facing": start_facing, "others": others}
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


func _read_cstick() -> Vector2:
	_last_cstick = inner._read_cstick()
	return _last_cstick


func _read_presses() -> int:
	var presses := inner._read_presses()
	if recording:
		frames.append([_last_stick.x, _last_stick.y, _last_held, presses, _last_cstick.x, _last_cstick.y])
	return presses
