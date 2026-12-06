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
var _bomb: Label
## Power core / Overdrive readout under the top center.
var _core: Label
## "CORE ESCAPED" frames left to show.
var _escaped_left := 0
## "+10s" after a wave clear in a bomb fight: frames left to show it.
var _bonus_left := 0
var _bonus_text := ""
## Bomb cells seen on the map get a red dot.
const BOMB_DOT := Color(1.0, 0.25, 0.2)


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
	_bomb = RunUI.label("", 40, Color(1.0, 0.3, 0.25))
	_bomb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bomb.add_theme_constant_override(&"outline_size", 8)
	_bomb.add_theme_color_override(&"font_outline_color", Color(0.1, 0.02, 0.02))
	add_child(_bomb)
	_core = RunUI.label("", 30, Color(1.0, 0.85, 0.3))
	_core.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_core.add_theme_constant_override(&"outline_size", 8)
	_core.add_theme_color_override(&"font_outline_color", Color(0.12, 0.08, 0.02))
	add_child(_core)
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
	if not room.bomb_extended.is_connected(_on_bomb_extended):
		room.bomb_extended.connect(_on_bomb_extended)
	_update_bomb()
	if not room.core_escaped.is_connected(_on_core_escaped):
		room.core_escaped.connect(_on_core_escaped)
	_update_core()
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


## Big countdown at the top center during a bomb fight; red and pulsing in
## the last 10 seconds; "DEFUSED" once cleared.
func _update_bomb() -> void:
	var st := room.bomb_state
	_bomb.visible = st != &"" and room.boss_fighter == null and (st == &"armed" or room.phase != &"explore")
	if not _bomb.visible:
		return
	if st == &"defused":
		_bomb.text = "BOMB DEFUSED"
		_bomb.add_theme_color_override(&"font_color", Color(0.4, 1.0, 0.5))
	elif st == &"fuse":
		var blink := fmod(Time.get_ticks_msec() * 0.012, 1.0) < 0.5
		_bomb.text = "!!  BOMB  !!"
		_bomb.add_theme_color_override(&"font_color", Color(1, 1, 1) if blink else Color(1.0, 0.25, 0.2))
	elif st == &"blast" or st == &"exploded":
		_bomb.text = "BOOM"
		_bomb.add_theme_color_override(&"font_color", Color(1.0, 0.6, 0.2))
	else:
		var s := ceili(maxi(room.bomb_left, 0) / 60.0)
		_bomb.text = "BOMB  %d:%02d" % [s / 60, s % 60]
		if _bonus_left > 0:
			_bonus_left -= 1
			_bomb.text += "   " + _bonus_text
		var col := Color(1.0, 0.85, 0.4)
		if s <= 10:
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
			col = Color(1.0, 0.25, 0.2).lerp(Color(1, 1, 1), pulse * 0.4)
		_bomb.add_theme_color_override(&"font_color", col)
	_bomb.position = Vector2(size.x * 0.5 - _bomb.size.x * 0.5, 12)


## "POWER CORE 0:14" while one floats around (break it!), then "OVERDRIVE"
## with a countdown bar while the boost lasts; "CORE ESCAPED" briefly.
func _update_core() -> void:
	var text := ""
	var col := Color(1.0, 0.85, 0.3)
	var pc := room.power_core
	if room.overdrive_left > 0:
		var n := ceili(room.overdrive_left / 60.0)
		text = "OVERDRIVE  " + "▮".repeat(n)
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.015)
		col = Color(1.0, 0.78, 0.2).lerp(Color.WHITE, pulse * 0.5)
	elif is_instance_valid(pc) and (pc.state == PowerCore.FLOAT or pc.state == PowerCore.ARRIVE):
		var s := ceili(maxi(pc.rules.core_life - pc.frame, 0) / 60.0)
		text = "POWER CORE  0:%02d  — break it!" % s
		col = Color(0.4, 0.95, 1.0)
	elif _escaped_left > 0:
		_escaped_left -= 1
		text = "CORE ESCAPED"
		col = Color(0.7, 0.75, 0.8)
	_core.visible = text != ""
	_core.text = text
	_core.add_theme_color_override(&"font_color", col)
	_core.position = Vector2(size.x * 0.5 - _core.size.x * 0.5, 62)


func _on_core_escaped() -> void:
	_escaped_left = 120


func _on_bomb_extended(frames: int) -> void:
	_bonus_text = "+%ds" % (frames / 60)
	_bonus_left = 120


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
		if room.is_bomb_arena(c):
			_map.draw_circle(r.get_center(), CELL * 0.22, BOMB_DOT)
