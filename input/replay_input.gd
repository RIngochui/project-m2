class_name ReplayInput
extends InputSource
## Plays back a recording made by InputRecorder, one logged tick per poll.
## After the last frame it reads neutral (no stick, no buttons).

var frames: Array = []
var start := {}
var _i := -1


func _init(data: Dictionary = {}) -> void:
	super()
	frames = data.get("frames", [])
	start = data.get("start", {})
	tap_jump = data.get("tap_jump", false)


## Loads a recording file. Returns null if it's missing or not a version this
## code understands.
static func load_file(path: String) -> ReplayInput:
	if not FileAccess.file_exists(path):
		return null
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return null
	var version := int(data.get("version", 0))
	if version < InputRecorder.MIN_VERSION or version > InputRecorder.VERSION:
		return null
	return ReplayInput.new(data)


func finished() -> bool:
	return _i >= frames.size() - 1


func start_position() -> Vector3:
	return Vector3(start.get("x", 0.0), start.get("y", 0.0), 0.0)


func start_facing() -> int:
	return int(start.get("facing", 1))


## Starting state of the other fighters ({"id", "x", "y", "facing", "percent"}).
## Empty for version 1 recordings.
func start_others() -> Array:
	return start.get("others", [])


func _frame() -> Array:
	return frames[_i] if _i >= 0 and _i < frames.size() else [0.0, 0.0, 0, 0]


func _read_stick() -> Vector2:
	_i += 1  # poll() reads the stick first, once per tick
	var f := _frame()
	return Vector2(f[0], f[1])


func _read_buttons() -> int:
	return int(_frame()[2])


func _read_cstick() -> Vector2:
	var f := _frame()
	return Vector2(f[4], f[5]) if f.size() >= 6 else Vector2.ZERO


func _read_presses() -> int:
	return int(_frame()[3])
