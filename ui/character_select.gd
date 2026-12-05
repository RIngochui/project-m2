class_name CharacterSelect
extends Control
## The game's first screen: pick a character for a run (Jax, plus bosses
## you've beaten), or go to the training room. Left/right to choose, attack
## (J / A button) or 1-9 to start. Locked characters show as "???".
##
## Starting a run swaps this scene for the run scene with the chosen
## character (RunRoom.start_character) instead of passing it through a
## global.

@export_file("*.tscn") var run_scene := "res://scenes/run.tscn"
@export_file("*.tscn") var training_scene := "res://scenes/test_room.tscn"
## Special / Esc goes back here.
@export_file("*.tscn") var title_scene := "res://scenes/title.tscn"
@export var characters: Array[CharacterData] = [
	preload("res://run/characters/jax.tres"), preload("res://run/characters/sparring_bot.tres"),
]
## Where unlocks are read from (tests point this elsewhere).
@export var save_path := Unlocks.DEFAULT_PATH

## Cards in order: one per character, then the training room.
var entries: Array[Dictionary] = []
var pick := 0
var _cards: Array[PanelContainer] = []
var _row: HBoxContainer
var _grace := RunUI.MENU_GRACE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.08, 0.11)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 24)
	center.add_child(box)
	var title := RunUI.label("PROJECT M²", 54, Color(1.0, 0.85, 0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := RunUI.label("Choose your fighter", 22)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	_row = HBoxContainer.new()
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override(&"separation", 16)
	box.add_child(_row)
	var hint := RunUI.label("←/→ choose    attack or 1-9: start    special: back", 16, Color(0.75, 0.8, 0.9))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	build_entries()


func build_entries() -> void:
	entries.clear()
	for c in characters:
		var open := c.starter or Unlocks.is_unlocked(c.id, save_path)
		entries.append({"kind": &"character", "character": c, "locked": not open})
	entries.append({"kind": &"training"})
	for n in _row.get_children():
		n.queue_free()
	_cards.clear()
	for i in entries.size():
		var e := entries[i]
		var name := "Training Room"
		var desc := "Movement, combat and crowd testing (F1 overlay, F7 crowd)."
		if e.kind == &"character":
			var c: CharacterData = e.character
			name = "???" if e.locked else c.display_name
			desc = "Beat the boss to unlock." if e.locked else c.description
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(240, 200)
		var v := VBoxContainer.new()
		card.add_child(v)
		v.add_child(RunUI.label("%d. %s" % [i + 1, name], 24, Color(1, 0.9, 0.6) if not e.get("locked", false)
				else Color(0.5, 0.5, 0.55)))
		var d := RunUI.label(desc, 16)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(210, 0)
		v.add_child(d)
		_row.add_child(card)
		_cards.append(card)
	pick = clampi(pick, 0, entries.size() - 1)
	_highlight()


func _highlight() -> void:
	for i in _cards.size():
		var on := i == pick
		_cards[i].add_theme_stylebox_override(&"panel", RunUI.panel(
				Color(0.14, 0.16, 0.22, 0.97) if on else Color(0.08, 0.09, 0.12, 0.9),
				Color(1.0, 0.85, 0.35) if on else Color(0.4, 0.45, 0.55)))


func _process(_delta: float) -> void:
	if _grace > 0:
		_grace -= 1
		RunUI.menu_input()
		return
	var m: Variant = RunUI.menu_input()
	if m is int and (m == -1 or m == 1):
		pick = posmod(pick + m, entries.size())
		_highlight()
	elif m is int and m >= 11 and m - 11 < entries.size():
		pick = m - 11
		_highlight()
		confirm()
	elif m is StringName and m == &"ok":
		confirm()
	elif m is StringName and m == &"back":
		back()


## Back to the title screen. Returns the new scene root.
func back() -> Node:
	var scene := (load(title_scene) as PackedScene).instantiate()
	var tree := get_tree()
	tree.root.add_child(scene)
	tree.current_scene = scene
	queue_free()
	return scene


## Starts the picked entry. Locked characters do nothing. Returns the new
## scene root, or null.
func confirm() -> Node:
	var e := entries[pick]
	if e.get("locked", false):
		return null
	var scene: Node
	if e.kind == &"training":
		scene = (load(training_scene) as PackedScene).instantiate()
	else:
		var run: RunRoom = (load(run_scene) as PackedScene).instantiate()
		run.start_character = (e.character as CharacterData).id
		run.save_path = save_path
		scene = run
	var tree := get_tree()
	tree.root.add_child(scene)
	tree.current_scene = scene
	queue_free()
	return scene
