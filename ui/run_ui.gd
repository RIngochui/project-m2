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

@export var room_path: NodePath = ^".."

var room: RunRoom
var hud: RunHud
var reward: RewardScreen
var summary: RunSummary


func _ready() -> void:
	room = get_node(room_path)
	hud = RunHud.new()
	add_child(hud)
	reward = RewardScreen.new()
	add_child(reward)
	summary = RunSummary.new()
	add_child(summary)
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
	if Input.is_action_just_pressed(&"move_left") or Input.is_action_just_pressed(&"ui_left"):
		return -1
	if Input.is_action_just_pressed(&"move_right") or Input.is_action_just_pressed(&"ui_right"):
		return 1
	if Input.is_action_just_pressed(&"attack") or Input.is_action_just_pressed(&"ui_accept"):
		return &"ok"
	if Input.is_action_just_pressed(&"special") or Input.is_action_just_pressed(&"ui_cancel"):
		return &"back"
	for n in range(1, 10):
		if Input.is_key_pressed(KEY_0 + n) and not _digit_held.get(n, false):
			_digit_held[n] = true
			return 10 + n
		if not Input.is_key_pressed(KEY_0 + n):
			_digit_held[n] = false
	return 0


static var _digit_held := {}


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
