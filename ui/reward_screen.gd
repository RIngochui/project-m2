class_name RewardScreen
extends Control
## Pick 1 of 3 after a cleared wave set. Left/right picks a card, attack (or
## 1-3) takes it. With every slot full, taking a slot item asks which slot it
## replaces (left/right, attack to replace, special to go back); special on
## the cards skips the reward. Sends the choice to RunRoom.choose_reward.

var room: RunRoom
var _items: Array[ItemData] = []
var _cards: Array[PanelContainer] = []
var _pick := 0
## -1 = choosing a card; >= 0 = choosing which slot to replace.
var _slot := -1
var _grace := 0
var _row: HBoxContainer
var _title: Label
var _hint: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override(&"separation", 18)
	center.add_child(box)
	_title = RunUI.label("Pick one", 30)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override(&"separation", 16)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_row)
	_hint = RunUI.label("", 16, Color(0.75, 0.8, 0.9))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_hint)


func open(items: Array[ItemData]) -> void:
	_items = items
	_pick = 0
	_slot = -1
	_grace = RunUI.MENU_GRACE
	_build_cards()
	visible = true


func _build_cards() -> void:
	for c in _row.get_children():
		c.queue_free()
	_cards.clear()
	var entries: Array = []
	if _slot < 0:
		_title.text = "Cleared! Pick one"
		for i in _items.size():
			var it := _items[i]
			var tag := "used now" if it.is_instant() else "takes a slot"
			entries.append(["%d. %s" % [i + 1, it.display_name], "%s\n\n(%s)" % [it.description, tag]])
		_hint.text = "←/→ choose    attack or 1-%d: take    special: skip" % _items.size()
	else:
		_title.text = "Slots full: replace which one with %s?" % _items[_pick].display_name
		for i in room.run.items.size():
			var held := room.item_pool.find(room.run.items[i])
			entries.append(["Slot %d" % (i + 1), held.display_name if held != null else String(room.run.items[i])])
		_hint.text = "←/→ choose    attack: replace    special: back"
	for i in entries.size():
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(230, 170) if _slot < 0 else Vector2(150, 90)
		var v := VBoxContainer.new()
		card.add_child(v)
		var name := RunUI.label(entries[i][0], 21, Color(1, 0.9, 0.6))
		v.add_child(name)
		var desc := RunUI.label(entries[i][1], 16)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(card.custom_minimum_size.x - 30, 0)
		v.add_child(desc)
		_row.add_child(card)
		_cards.append(card)
	_highlight()


func _highlight() -> void:
	var cur := _pick if _slot < 0 else _slot
	for i in _cards.size():
		var on := i == cur
		_cards[i].add_theme_stylebox_override(&"panel", RunUI.panel(
				Color(0.14, 0.16, 0.22, 0.97) if on else Color(0.08, 0.09, 0.12, 0.9),
				Color(1.0, 0.85, 0.35) if on else Color(0.4, 0.45, 0.55)))


func _process(_delta: float) -> void:
	if not visible:
		return
	if _grace > 0:
		_grace -= 1
		RunUI.menu_input()  # swallow presses during the grace frames
		return
	var m: Variant = RunUI.menu_input()
	var count := _cards.size()
	if m is int and (m == -1 or m == 1) and count > 0:
		if _slot < 0:
			_pick = posmod(_pick + m, count)
		else:
			_slot = posmod(_slot + m, count)
		_highlight()
	elif m is int and m >= 11 and m - 11 < count:
		if _slot < 0:
			_pick = m - 11
		else:
			_slot = m - 11
		_confirm()
	elif m is StringName and m == &"ok":
		_confirm()
	elif m is StringName and m == &"back":
		if _slot >= 0:
			_slot = -1
			_build_cards()
		else:
			room.choose_reward(-1)
			visible = false


func _confirm() -> void:
	if _slot < 0 and room.needs_replace(_pick):
		_slot = 0
		_build_cards()
		return
	room.choose_reward(_pick, _slot)
	visible = false
