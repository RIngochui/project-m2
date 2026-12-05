class_name RunHud
extends Control
## The in-run HUD: damage % and stocks (bottom left), item slots (bottom
## center), waves cleared and the fight status (top left), and a small map of
## the arena grid (top right). Rebuilt from the RunRoom every frame; display
## only.

const CELL := 18.0
const CELL_GAP := 4.0

var room: RunRoom
var _percent: Label
var _stocks: Label
var _status: Label
var _items: Label
var _map: Control
var _boss: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_percent = RunUI.label("0%", 44, Color(1, 0.95, 0.8))
	add_child(_percent)
	_stocks = RunUI.label("", 26)
	add_child(_stocks)
	_status = RunUI.label("", 20)
	_status.position = Vector2(20, 14)
	add_child(_status)
	_items = RunUI.label("", 17, Color(0.85, 0.9, 1.0))
	_items.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_items)
	_boss = RunUI.label("", 26, Color(1.0, 0.55, 0.45))
	_boss.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_boss)
	_map = Control.new()
	_map.draw.connect(_draw_map)
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_map)


func _process(_delta: float) -> void:
	if room == null or room.run == null:
		return
	var run := room.run
	# Corners from our own size (we fill the screen).
	_percent.position = Vector2(24, size.y - 104)
	_stocks.position = Vector2(26, size.y - 48)
	_items.position = Vector2(size.x - _items.size.x - 24, size.y - 44)
	_map.position = Vector2(size.x - 20, 20)
	_percent.text = "%d%%" % floori(room.fighter.percent)
	var b := room.boss_fighter
	_boss.visible = b != null
	if b != null:
		_boss.text = "%s   %d%%   %s" % [room.boss.display_name.to_upper(), floori(b.percent),
				"● ".repeat(room.boss_stocks).strip_edges()]
		_boss.position = Vector2(size.x * 0.5 - _boss.size.x * 0.5, 14)
	_stocks.text = "● ".repeat(maxi(run.stocks, 0)).strip_edges() if run.stocks > 0 else "no stocks"
	_status.text = "%s\n%s" % [_phase_text(), "Waves cleared: %d   Sets: %d/%d" % [run.waves_cleared,
			run.sets_cleared, room.rules.boss_after_sets]]
	var slots := PackedStringArray()
	for i in run.slots:
		if i < run.items.size():
			var item := room.item_pool.find(run.items[i])
			slots.append("[%s]" % (item.display_name if item != null else String(run.items[i])))
		else:
			slots.append("[ — ]")
	_items.text = "  ".join(slots)
	_map.queue_redraw()


func _phase_text() -> String:
	var set_name := room.arena.arena_set.display_name if room.arena != null and room.arena.arena_set != null else ""
	match room.phase:
		&"fight":
			var w := room.wave_progress()
			return "%s — wave %d/%d" % [set_name, w.x, w.y]
		&"reward":
			return "%s — cleared! Pick an item" % set_name
		&"explore":
			return "%s — exits open: walk out right, jump up top%s" % [set_name, room.exit_hint()]
		&"boss":
			return "Boss fight — knock it off the stage"
		&"over":
			return "Run over"
	return ""


## Visited cells as boxes (current one bright, cleared ones filled), grid
## origin at the bottom left, drawn leftward from the top-right corner.
func _draw_map() -> void:
	var run := room.run
	if run == null:
		return
	var max_x := 0
	var max_y := 0
	for c in run.visited:
		max_x = maxi(max_x, c.x)
		max_y = maxi(max_y, c.y)
	var step := CELL + CELL_GAP
	for c in run.visited:
		var pos := Vector2(-(max_x - c.x + 1) * step, (max_y - c.y) * step)
		var r := Rect2(pos, Vector2(CELL, CELL))
		var col := Color(0.35, 0.4, 0.5, 0.9)
		if run.is_cleared(c):
			col = Color(0.3, 0.65, 0.45, 0.9)
		if c == run.cell:
			col = Color(1.0, 0.85, 0.35, 1.0)
		_map.draw_rect(r, col)
		_map.draw_rect(r, Color(0, 0, 0, 0.8), false, 1.5)
