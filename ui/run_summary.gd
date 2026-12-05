class_name RunSummary
extends Control
## End of run: won or lost, waves and sets cleared, enemies KO'd, time, and
## the items held. Attack starts a new run with a new seed; special goes back
## to character select (when the run room has one to go to).

var room: RunRoom
var _text: Label
var _grace := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	panel.custom_minimum_size = Vector2(460, 0)
	center.add_child(panel)
	_text = RunUI.label("", 20)
	panel.add_child(_text)


func open(result: StringName) -> void:
	var run := room.run
	var items := PackedStringArray()
	for id in run.items:
		var it := room.item_pool.find(id)
		items.append(it.display_name if it != null else String(id))
	var secs := run.frames / 60
	_text.text = "\n".join([
		"VICTORY" if result == &"won" else ("BOOM. The bomb went off" if result == &"bomb" else "RUN OVER"),
		"",
		"Waves cleared: %d" % run.waves_cleared,
		"Arenas cleared: %d" % run.sets_cleared,
		"Arenas visited: %d" % run.visited.size(),
		"Enemies KO'd: %d" % run.enemies_kod,
		"Time: %d:%02d" % [secs / 60, secs % 60],
		"Items: %s" % (", ".join(items) if not items.is_empty() else "none"),
		"Seed: %d" % run.seed,
		"",
		"attack: new run    special: character select",
	])
	_grace = RunUI.MENU_GRACE * 2
	visible = true


func _process(_delta: float) -> void:
	if not visible:
		return
	if _grace > 0:
		_grace -= 1
		RunUI.menu_input()
		return
	var m: Variant = RunUI.menu_input()
	if m is StringName and m == &"ok":
		visible = false
		room.new_run()
	elif m is StringName and m == &"back":
		visible = false
		room.to_character_select()
