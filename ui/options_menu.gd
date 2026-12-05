class_name OptionsMenu
extends Control
## Options: sound and music volume, fullscreen, and button remapping.
## Up/down picks a row, left/right changes a value, attack on a control row
## waits for the next key or gamepad button and binds it (Esc cancels).
## Special (or the Back row) saves and closes. Opens over the title screen
## and the pause menu.

signal closed

## Where settings are saved (tests point this elsewhere).
var settings_path := GameSettings.DEFAULT_PATH
var settings: GameSettings
var pick := 0
## Remappable action being listened for ("" = not listening).
var listening := ""
## Row ids in order: &"sfx", &"music", &"fullscreen", one per remappable
## action (its action name), &"reset", &"back".
var rows: Array = []
var _labels: Array[Label] = []
var _values: Array[Label] = []
var _hint: Label
var _grace := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", RunUI.panel())
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 6)
	panel.add_child(v)
	var title := RunUI.label("OPTIONS", 30, Color(1, 0.85, 0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	rows = [&"sfx", &"music", &"fullscreen", &"enemy_percent"]
	for r: Array in GameSettings.REMAPPABLE:
		rows.append(StringName(r[0]))
	rows.append_array([&"reset", &"back"])
	for i in rows.size():
		var row := HBoxContainer.new()
		v.add_child(row)
		var l := RunUI.label("", 20)
		l.custom_minimum_size = Vector2(230, 0)
		row.add_child(l)
		_labels.append(l)
		var val := RunUI.label("", 20)
		row.add_child(val)
		_values.append(val)
	_hint = RunUI.label("", 15, Color(0.7, 0.75, 0.85))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_hint)


func open() -> void:
	settings = GameSettings.load_file(settings_path)
	pick = 0
	listening = ""
	_grace = RunUI.MENU_GRACE
	visible = true
	refresh()


## Saves and closes.
func close() -> void:
	listening = ""
	if settings != null:
		settings.save()
	visible = false
	closed.emit()


func refresh() -> void:
	for i in rows.size():
		var on := i == pick
		var col := Color(1, 0.85, 0.35) if on else Color(0.82, 0.84, 0.92)
		_labels[i].text = ("> " if on else "   ") + _row_name(rows[i])
		_values[i].text = _row_value(rows[i])
		_labels[i].add_theme_color_override(&"font_color", col)
		_values[i].add_theme_color_override(&"font_color", col)
	if listening != "":
		_hint.text = "Press a key or gamepad button for %s   (Esc: cancel)" % _action_name(listening)
	else:
		_hint.text = "↑/↓ choose    ←/→ change    attack: rebind    special: back"


func _row_name(id: StringName) -> String:
	match id:
		&"sfx":
			return "Sound effects"
		&"music":
			return "Music"
		&"fullscreen":
			return "Fullscreen"
		&"enemy_percent":
			return "Enemy % overhead"
		&"reset":
			return "Reset controls"
		&"back":
			return "Back"
	return _action_name(String(id))


func _row_value(id: StringName) -> String:
	match id:
		&"sfx":
			return _bar(settings.sfx_volume)
		&"music":
			return _bar(settings.music_volume)
		&"fullscreen":
			return "On" if settings.fullscreen else "Off"
		&"enemy_percent":
			return "On" if settings.enemy_percent else "Off"
		&"reset", &"back":
			return ""
	if listening == String(id):
		return "press a key or button..."
	return GameSettings.binding_text(String(id))


static func _bar(v: int) -> String:
	return "◀ " + "■".repeat(v) + "□".repeat(GameSettings.VOLUME_STEPS - v) + " ▶"


static func _action_name(action: String) -> String:
	for r: Array in GameSettings.REMAPPABLE:
		if r[0] == action:
			return r[1]
	return action


## Left/right on row `id` (public so tests can drive it).
func change(id: StringName, dir: int) -> void:
	match id:
		&"sfx":
			settings.sfx_volume = clampi(settings.sfx_volume + dir, 0, GameSettings.VOLUME_STEPS)
			settings.apply_audio()
			Sfx.ui(&"menu_move")
		&"music":
			settings.music_volume = clampi(settings.music_volume + dir, 0, GameSettings.VOLUME_STEPS)
			settings.apply_audio()
		&"fullscreen":
			settings.fullscreen = not settings.fullscreen
			settings.apply_window()
		&"enemy_percent":
			settings.enemy_percent = not settings.enemy_percent
	refresh()


## Attack on row `id` (public so tests can drive it).
func activate(id: StringName) -> void:
	match id:
		&"sfx", &"music", &"fullscreen", &"enemy_percent":
			change(id, 1)
		&"reset":
			settings.reset_bindings()
		&"back":
			close()
			return
		_:
			listening = String(id)
	refresh()


## Binds the next key or button while listening.
func _input(event: InputEvent) -> void:
	if not visible or listening == "" or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		listening = ""
	elif settings.remap(listening, event):
		listening = ""
		Sfx.ui(&"menu_ok")
	else:
		return
	get_viewport().set_input_as_handled()
	_grace = RunUI.MENU_GRACE  # the bound button mustn't also act on the menu
	refresh()


func _process(_delta: float) -> void:
	if not visible or listening != "":
		return
	if _grace > 0:
		_grace -= 1
		RunUI.menu_input()
		RunUI.menu_vertical()
		return
	var vert := RunUI.menu_vertical()
	var m: Variant = RunUI.menu_input()
	if Input.is_action_just_pressed(&"pause"):
		close()
	elif vert != 0:
		pick = posmod(pick + vert, rows.size())
		refresh()
	elif m is int and (m == -1 or m == 1):
		change(rows[pick], m)
	elif m is StringName and m == &"ok":
		activate(rows[pick])
	elif m is StringName and m == &"back":
		close()
