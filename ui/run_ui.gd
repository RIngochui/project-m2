class_name RunUI
extends CanvasLayer
## Everything on screen during a run: the HUD (percent, stocks, waves cleared,
## item slots, a small map), the reward screen and the end-of-run summary.
## Display only: it reads the RunRoom and sends choices back through its
## methods (choose_reward, start_run), which apply them on the next physics
## tick. Menu keys are read here because this is UI, not gameplay.
##
## Menu controls: left/right (A/D, arrows, stick) to move, attack (J / A
## button) or 1-4 to pick, special (K / X button) to go back or skip.

## Frames a menu ignores input after opening, so a held attack doesn't pick.
const MENU_GRACE := 20
## Menu stick: push past this to move one card...
const STICK_PRESS := 0.7
## ...and come back under this before the next move (no wobble repeats).
const STICK_RELEASE := 0.3
## Held past STICK_PRESS: first repeat after this many frames, then every
## STICK_REPEAT_EVERY frames.
const STICK_REPEAT_DELAY := 24
const STICK_REPEAT_EVERY := 9

@export var room_path: NodePath = ^".."

var room: RunRoom
var hud: RunHud
var reward: RewardScreen
var summary: RunSummary
var pause: PauseMenu
var overhead: OverheadPercents


func _ready() -> void:
	room = get_node(room_path)
	hud = RunHud.new()
	add_child(hud)
	reward = RewardScreen.new()
	add_child(reward)
	summary = RunSummary.new()
	add_child(summary)
	pause = PauseMenu.new()
	add_child(pause)
	pause.room = room
	overhead = OverheadPercents.new()
	overhead.name = "OverheadPercents"
	room.add_child.call_deferred(overhead)
	overhead.world = room.get_node_or_null(^"CombatWorld") as CombatWorld
	overhead.player = room.get_node_or_null(^"Fighter") as Fighter  # room.fighter is @onready, not set yet
	overhead.enabled = GameSettings.load_file(pause.options.settings_path).enemy_percent
	pause.options.closed.connect(func() -> void:
		overhead.enabled = pause.options.settings.enemy_percent)
	hud.room = room
	reward.room = room
	summary.room = room
	room.reward_offered.connect(reward.open)
	room.run_over.connect(summary.open)
	room.phase_changed.connect(func(p: StringName) -> void:
		if p == &"fight" or p == &"explore":
			reward.hide()
			summary.hide())


## Shared menu input for the screens: -1 / +1 for left / right, &"ok",
## &"back", or a digit 1-9 as an int >= 10 (10 + n). 0 = nothing.
static func menu_input() -> Variant:
	var step := _stick_step()
	if step != 0:
		Sfx.ui(&"menu_move")
		return step
	if Input.is_action_just_pressed(&"attack") or Input.is_action_just_pressed(&"ui_accept"):
		Sfx.ui(&"menu_ok")
		return &"ok"
	if Input.is_action_just_pressed(&"special") or Input.is_action_just_pressed(&"ui_cancel"):
		Sfx.ui(&"menu_back")
		return &"back"
	for n in range(1, 10):
		if Input.is_key_pressed(KEY_0 + n) and not _digit_held.get(n, false):
			_digit_held[n] = true
			return 10 + n
		if not Input.is_key_pressed(KEY_0 + n):
			_digit_held[n] = false
	return 0


static var _digit_held := {}
## Per axis: direction the stick is latched in (0 = released) and frames held.
static var _latch := {&"x": [0, 0], &"y": [0, 0]}


## Left/right from the stick or keys: -1, 0 or 1.
static func _stick_step() -> int:
	return _axis_step(&"x", Input.get_axis(&"move_left", &"move_right"), Input.get_axis(&"ui_left", &"ui_right"))


## Up/down from the stick or keys: -1 = up, 1 = down, 0 = nothing.
static func menu_vertical() -> int:
	var step := _axis_step(&"y", Input.get_axis(&"move_up", &"move_down"), Input.get_axis(&"ui_up", &"ui_down"))
	if step != 0:
		Sfx.ui(&"menu_move")
	return step


## A firm press threshold, a release threshold (hysteresis) and
## hold-to-repeat, so stick wobble doesn't skip items. Keys read as full presses.
static func _axis_step(key: StringName, a: float, b: float) -> int:
	var x := b if absf(b) > absf(a) else a
	var st: Array = _latch[key]
	if st[0] != 0:
		if x * st[0] < STICK_RELEASE:
			st[0] = 0  # released (or reversed): the next push moves again
		else:
			st[1] += 1
			var past: int = st[1] - STICK_REPEAT_DELAY
			if past >= 0 and past % STICK_REPEAT_EVERY == 0:
				return st[0]
			return 0
	if absf(x) >= STICK_PRESS:
		st[0] = 1 if x > 0.0 else -1
		st[1] = 0
		return st[0]
	return 0


## A panel style used by the screens.
static func panel(color := Color(0.08, 0.09, 0.12, 0.92), border := Color(0.5, 0.55, 0.65)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(6)
	s.set_content_margin_all(14)
	return s


static func label(text: String, size := 18, color := Color(0.93, 0.94, 1.0)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.add_theme_color_override(&"font_outline_color", Color.BLACK)
	l.add_theme_constant_override(&"outline_size", 4)
	return l
