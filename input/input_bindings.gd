class_name InputBindings
extends RefCounted
## The default bindings for every input action, readable in one table.
## InputSetup registers them at startup; GameSettings puts an action back to
## them before applying a remap. Keyboard and any standard gamepad work out
## of the box.

const ACTIONS := {
	"move_left":  {"keys": [KEY_A, KEY_LEFT],  "axis": [JOY_AXIS_LEFT_X, -1.0]},
	"move_right": {"keys": [KEY_D, KEY_RIGHT], "axis": [JOY_AXIS_LEFT_X, 1.0]},
	"move_up":    {"keys": [KEY_W, KEY_UP],    "axis": [JOY_AXIS_LEFT_Y, -1.0]},
	"move_down":  {"keys": [KEY_S, KEY_DOWN],  "axis": [JOY_AXIS_LEFT_Y, 1.0]},
	# Melee layout by position: right (B on Xbox) / top (Y) jump, left (X) special,
	# bottom (A) attack, L / R triggers (and LB) shield-airdodge, RB = Z (grab).
	# Stick flick up also jumps (tap jump).
	"jump":     {"keys": [KEY_SPACE, KEY_I], "buttons": [JOY_BUTTON_B, JOY_BUTTON_Y]},
	"dodge":    {"keys": [KEY_SHIFT, KEY_O], "buttons": [JOY_BUTTON_LEFT_SHOULDER],
				 "triggers": [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]},
	"attack":   {"keys": [KEY_J], "buttons": [JOY_BUTTON_A]},
	"special":  {"keys": [KEY_K], "buttons": [JOY_BUTTON_X]},
	"grab":     {"keys": [KEY_L], "buttons": [JOY_BUTTON_RIGHT_SHOULDER]},
	# C-stick: right stick, or T F G H / numpad 8 4 2 6 on a keyboard.
	"cstick_left":  {"keys": [KEY_F, KEY_KP_4], "axis": [JOY_AXIS_RIGHT_X, -1.0]},
	"cstick_right": {"keys": [KEY_H, KEY_KP_6], "axis": [JOY_AXIS_RIGHT_X, 1.0]},
	"cstick_up":    {"keys": [KEY_T, KEY_KP_8], "axis": [JOY_AXIS_RIGHT_Y, -1.0]},
	"cstick_down":  {"keys": [KEY_G, KEY_KP_2], "axis": [JOY_AXIS_RIGHT_Y, 1.0]},
	# Keyboard only: hold to walk instead of dash (a keyboard can't tilt a stick).
	"walk_mod": {"keys": [KEY_CTRL], "buttons": []},
	"pause":    {"keys": [KEY_ESCAPE], "buttons": [JOY_BUTTON_START]},
	# Debug
	"debug_pause":   {"keys": [KEY_P], "buttons": []},
	"debug_step":    {"keys": [KEY_PERIOD], "buttons": []},
	"debug_overlay": {"keys": [KEY_F1], "buttons": []},
	"debug_record":  {"keys": [KEY_F2], "buttons": []},
	"debug_replay":  {"keys": [KEY_F3], "buttons": []},
	"debug_hitboxes": {"keys": [KEY_F4], "buttons": []},
	"debug_dummy_mode": {"keys": [KEY_F5], "buttons": []},
	"debug_dummy_percent": {"keys": [KEY_F6], "buttons": []},
	"debug_wave":    {"keys": [KEY_F7], "buttons": []},
	"debug_reset":   {"keys": [KEY_R], "buttons": [JOY_BUTTON_BACK]},
}


## Puts `action` back to its default bindings (clears any remap).
static func bind_defaults(action: String) -> void:
	var def: Dictionary = ACTIONS[action]
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	InputMap.action_erase_events(action)
	for k in def.get("keys", []):
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)
	for b in def.get("buttons", []):
		var jb := InputEventJoypadButton.new()
		jb.button_index = b
		InputMap.action_add_event(action, jb)
	if def.has("axis"):
		var jm := InputEventJoypadMotion.new()
		jm.axis = def.axis[0]
		jm.axis_value = def.axis[1]
		InputMap.action_add_event(action, jm)
	for t in def.get("triggers", []):
		var tm := InputEventJoypadMotion.new()
		tm.axis = t
		tm.axis_value = 1.0
		InputMap.action_add_event(action, tm)
