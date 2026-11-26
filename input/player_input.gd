class_name PlayerInput
extends InputSource
## Reads the keyboard or a gamepad through the actions in InputSetup.
## Each physical key, button and trigger bound to an action is tracked on its
## own, so pressing a second button while the first is held still counts as a
## press (hold R, press jump, press L = wavedash out of shield).

## Trigger travel that counts as pressed.
const TRIGGER_PRESS := 0.5

const BUTTON_ACTIONS := {
	&"jump": Btn.JUMP,
	&"dodge": Btn.DODGE,
	&"attack": Btn.ATTACK,
	&"special": Btn.SPECIAL,
	&"grab": Btn.GRAB,
}

var _held := 0
var _presses := 0
## Action -> Array[bool], one entry per bound input event, from last tick.
var _prev_sources := {}


func _init() -> void:
	super()
	tap_jump = true


func _read_stick() -> Vector2:
	var s := Input.get_vector("move_left", "move_right", "move_down", "move_up", DEADZONE)
	if Input.is_action_pressed("walk_mod"):
		s *= 0.5  # keyboard walk: stays under the flick threshold
	return s


## Right stick on a gamepad, or the C-stick keys (see InputSetup).
func _read_cstick() -> Vector2:
	return Input.get_vector("cstick_left", "cstick_right", "cstick_down", "cstick_up", DEADZONE)


## Samples every bound source; poll() calls this before _read_presses().
func _read_buttons() -> int:
	_sample_buttons()
	return _held


func _read_presses() -> int:
	return _presses


func _sample_buttons() -> void:
	_held = 0
	_presses = 0
	for action: StringName in BUTTON_ACTIONS:
		var bit: int = BUTTON_ACTIONS[action]
		var events := InputMap.action_get_events(action)
		var prev: Array = _prev_sources.get(action, [])
		var now: Array[bool] = []
		for i in events.size():
			var down := _event_down(events[i])
			now.append(down)
			if down:
				_held |= bit
				if i >= prev.size() or not prev[i]:
					_presses |= bit
		_prev_sources[action] = now


func _event_down(ev: InputEvent) -> bool:
	if ev is InputEventKey:
		return Input.is_physical_key_pressed((ev as InputEventKey).physical_keycode)
	if ev is InputEventJoypadButton:
		var jb := ev as InputEventJoypadButton
		for dev in Input.get_connected_joypads():
			if Input.is_joy_button_pressed(dev, jb.button_index):
				return true
		return false
	if ev is InputEventJoypadMotion:
		var jm := ev as InputEventJoypadMotion
		for dev in Input.get_connected_joypads():
			if Input.get_joy_axis(dev, jm.axis) * signf(jm.axis_value) >= TRIGGER_PRESS:
				return true
		return false
	return false
