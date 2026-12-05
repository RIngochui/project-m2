class_name PauseMenu
extends Control
## Pause during a run (Esc / Start): resume, restart with a new seed, back to
## character select, or quit. Up/down (or left/right) to choose, attack to
## pick, pause or special to resume.

const OPTIONS := ["Resume", "Options", "Restart run", "Character select", "Quit game"]

var room: RunRoom
var pick := 0
var _labels: Array[Label] = []
var options: OptionsMenu
## Process frame the options closed on: the same press mustn't act here too.
var _options_closed_at := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", RunUI.panel())
	panel.custom_minimum_size = Vector2(320, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 10)
	panel.add_child(v)
	var title := RunUI.label("PAUSED", 30, Color(1, 0.85, 0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	for o: String in OPTIONS:
		var l := RunUI.label(o, 22)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		_labels.append(l)
	options = OptionsMenu.new()
	add_child(options)
	options.closed.connect(func() -> void: _options_closed_at = Engine.get_process_frames())
	_highlight()


func _highlight() -> void:
	for i in _labels.size():
		_labels[i].add_theme_color_override(&"font_color", Color(1, 0.85, 0.35) if i == pick else Color(0.8, 0.82, 0.9))
		_labels[i].text = ("> %s <" if i == pick else "%s") % OPTIONS[i]


func open() -> void:
	pick = 0
	_highlight()
	visible = true
	room.set_paused(true)
	Sfx.ui(&"menu_ok")


func close() -> void:
	visible = false
	room.set_paused(false)


func _process(_delta: float) -> void:
	if room == null or options.visible or Engine.get_process_frames() == _options_closed_at:
		return
	var pause_pressed := Input.is_action_just_pressed(&"pause")
	if not visible:
		if pause_pressed and room.can_pause():
			open()
		return
	if pause_pressed:
		close()
		return
	var m: Variant = RunUI.menu_input()
	var vert := RunUI.menu_vertical()
	if m is int and (m == -1 or m == 1):
		vert = m
	if vert != 0:
		pick = posmod(pick + vert, OPTIONS.size())
		_highlight()
	elif m is StringName and m == &"ok":
		choose(pick)
	elif m is StringName and m == &"back":
		close()


## Does option `i` (public so tests can drive it).
func choose(i: int) -> void:
	match i:
		0:
			close()
		1:
			options.open()
		2:
			close()
			room.new_run()
		3:
			visible = false
			room.to_character_select()
		4:
			get_tree().quit()
