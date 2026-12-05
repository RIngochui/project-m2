class_name Unlocks
extends RefCounted
## What persists between runs: unlocked characters. Nothing else (items and
## power last one run). A small versioned JSON file in user://.
##
##   {"version": 1, "unlocked": ["sparring_bot"]}

const VERSION := 1
const DEFAULT_PATH := "user://save.json"


static func load_file(path := DEFAULT_PATH) -> Dictionary:
	var empty := {"version": VERSION, "unlocked": []}
	if not FileAccess.file_exists(path):
		return empty
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return empty
	var d: Dictionary = json.data
	# Older versions migrate here when the format changes.
	if not d.get("unlocked") is Array:
		d["unlocked"] = []
	d["version"] = VERSION
	return d


static func is_unlocked(id: StringName, path := DEFAULT_PATH) -> bool:
	return (load_file(path).unlocked as Array).has(String(id))


static func unlocked(path := DEFAULT_PATH) -> Array[StringName]:
	var out: Array[StringName] = []
	for s: String in load_file(path).unlocked:
		out.append(StringName(s))
	return out


## Adds `id` and writes the file. True if it was newly unlocked.
static func unlock(id: StringName, path := DEFAULT_PATH) -> bool:
	var d := load_file(path)
	var list: Array = d.unlocked
	if list.has(String(id)):
		return false
	list.append(String(id))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("Unlocks: can't write %s" % path)
		return false
	f.store_string(JSON.stringify(d, "  "))
	return true
