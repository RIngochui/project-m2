class_name GameSettings
extends RefCounted
## The player's options: sound and music volume, fullscreen, and remapped
## buttons. Saved as versioned JSON at `user://settings.json` (separate from
## the unlocks save) and applied at startup by InputSetup. Nothing here
## touches gameplay: fighters still only read their InputSource, and
## PlayerInput reads whatever the actions are bound to.
##
## A remap sets the action's keyboard key or gamepad button. The stick and
## trigger bindings stay as they are.

const DEFAULT_PATH := "user://settings.json"
const VERSION := 1
## Volume steps: 0 = muted, 10 = full.
const VOLUME_STEPS := 10
## Actions the player may remap, in menu order, with their menu names.
const REMAPPABLE := [
	["attack", "Attack"], ["special", "Special"], ["jump", "Jump"],
	["dodge", "Shield / dodge"], ["grab", "Grab"], ["pause", "Pause"],
]

var path := DEFAULT_PATH
var sfx_volume := 8
var music_volume := 7
var fullscreen := false
## Show each enemy's percent above its head.
var enemy_percent := true
## action -> physical keycode (int); only remapped actions are listed.
var keys := {}
## action -> joypad button index (int); only remapped actions are listed.
var buttons := {}


## Reads the settings file (defaults if it's missing or broken).
static func load_file(p := DEFAULT_PATH) -> GameSettings:
	var s := GameSettings.new()
	s.path = p
	if not FileAccess.file_exists(p):
		return s
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(p)) != OK or not json.data is Dictionary:
		return s
	var d: Dictionary = json.data
	s.sfx_volume = clampi(int(d.get("sfx_volume", s.sfx_volume)), 0, VOLUME_STEPS)
	s.music_volume = clampi(int(d.get("music_volume", s.music_volume)), 0, VOLUME_STEPS)
	s.fullscreen = bool(d.get("fullscreen", false))
	s.enemy_percent = bool(d.get("enemy_percent", true))
	for k: String in (d.get("keys", {}) as Dictionary):
		if _remappable(k):
			s.keys[k] = int(d.keys[k])
	for k: String in (d.get("buttons", {}) as Dictionary):
		if _remappable(k):
			s.buttons[k] = int(d.buttons[k])
	return s


func save() -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"version": VERSION, "sfx_volume": sfx_volume, "music_volume": music_volume,
		"fullscreen": fullscreen, "enemy_percent": enemy_percent, "keys": keys, "buttons": buttons,
	}, "\t"))


## Applies everything: volumes, window mode and bindings.
func apply() -> void:
	apply_audio()
	apply_window()
	apply_bindings()


func apply_audio() -> void:
	_set_bus(&"SFX", sfx_volume)
	_set_bus(&"Music", music_volume)


func apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)


## Default bindings for every remappable action, then this file's remaps.
func apply_bindings() -> void:
	for r: Array in REMAPPABLE:
		var action: String = r[0]
		InputBindings.bind_defaults(action)
		if keys.has(action):
			_replace(action, "key", int(keys[action]))
		if buttons.has(action):
			_replace(action, "button", int(buttons[action]))


## Remaps `action`'s keyboard key (event is a key) or gamepad button.
## Returns false for anything else (mouse, stick motion).
func remap(action: String, event: InputEvent) -> bool:
	if not _remappable(action):
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		keys[action] = int(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)
	elif event is InputEventJoypadButton:
		buttons[action] = (event as InputEventJoypadButton).button_index
	else:
		return false
	apply_bindings()
	return true


## Clears every remap.
func reset_bindings() -> void:
	keys.clear()
	buttons.clear()
	apply_bindings()


## "J / A" style text for the action's current key and button.
static func binding_text(action: String) -> String:
	var key := "-"
	var pad := "-"
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey and key == "-":
			var k := ev as InputEventKey
			key = OS.get_keycode_string(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)
		elif ev is InputEventJoypadButton and pad == "-":
			pad = _button_name((ev as InputEventJoypadButton).button_index)
	return "%s  /  %s" % [key, pad]


static func _button_name(b: int) -> String:
	var names := {
		JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
		JOY_BUTTON_START: "Start", JOY_BUTTON_BACK: "Back",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
		JOY_BUTTON_DPAD_UP: "D-up", JOY_BUTTON_DPAD_DOWN: "D-down",
		JOY_BUTTON_DPAD_LEFT: "D-left", JOY_BUTTON_DPAD_RIGHT: "D-right",
	}
	return names.get(b, "Button %d" % b)


static func _remappable(action: String) -> bool:
	for r: Array in REMAPPABLE:
		if r[0] == action:
			return true
	return false


## Swaps the action's key (or button) events for one new one.
static func _replace(action: String, kind: String, code: int) -> void:
	for ev in InputMap.action_get_events(action):
		if (kind == "key" and ev is InputEventKey) or (kind == "button" and ev is InputEventJoypadButton):
			InputMap.action_erase_event(action, ev)
	if kind == "key":
		var k := InputEventKey.new()
		k.physical_keycode = code as Key
		InputMap.action_add_event(action, k)
	else:
		var b := InputEventJoypadButton.new()
		b.button_index = code as JoyButton
		InputMap.action_add_event(action, b)


static func _set_bus(bus: StringName, steps: int) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, steps <= 0)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(steps, 1) / float(VOLUME_STEPS)))
