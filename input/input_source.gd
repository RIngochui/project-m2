class_name InputSource
extends RefCounted
## Base class for anything that drives a fighter: the player, a scripted test,
## or (later) enemy AI. Fighters only ever read from an InputSource, so enemies
## can reuse the exact same movement code as the player.
##
## Everything is sampled once per physics tick, so timing is counted in frames
## the way Melee frame data is.

enum Btn { JUMP = 1, DODGE = 2, ATTACK = 4, SPECIAL = 8, GRAB = 16 }
const ALL_BUTTONS := [Btn.JUMP, Btn.DODGE, Btn.ATTACK, Btn.SPECIAL, Btn.GRAB]

## Stick thresholds, in the same 0..1 range as Melee analog values.
const DEADZONE := 0.2
const SMASH_THRESHOLD := 0.8   # stick must pass this to count as a flick
const SMASH_START_MAX := 0.3   # ...starting from inside this, within SMASH_WINDOW frames
const SMASH_WINDOW := 2
const HISTORY := 16
## Tap jump: stick this far up keeps a stick-started jump "held" (full hop).
const TAP_JUMP_HOLD := 0.66
## Tap jump (Melee rule): the stick must reach TAP_JUMP_HOLD up within
## TAP_JUMP_WINDOW frames of rising past TAP_JUMP_START. Only the vertical
## axis counts, so rolling the stick from a held side up to up still jumps.
const TAP_JUMP_START := 0.2875
const TAP_JUMP_WINDOW := 4

## Tap jump: flicking the stick up counts as a jump press, like Melee's
## default. A slow tilt up never jumps, so up-tilts stay possible.
var tap_jump := false

var tick := 0
var _sticks: Array[Vector2] = []
## C-stick history (+y = up), same deadzone as the main stick.
var _csticks: Array[Vector2] = []
var _buttons: Array[int] = []
var _press_tick := {}
var _consumed_tick := {}
var _jump_from_tap := false


func _init() -> void:
	for b in ALL_BUTTONS:
		_press_tick[b] = -1000
		_consumed_tick[b] = -1000


## Called by the fighter exactly once per tick, before its state logic runs.
func poll() -> void:
	tick += 1
	var s := _read_stick()
	if s.length() < DEADZONE:
		s = Vector2.ZERO
	var held := _read_buttons()
	var c := _read_cstick()
	if c.length() < DEADZONE:
		c = Vector2.ZERO
	var extra := _read_presses()
	var prev_held := _buttons[0] if not _buttons.is_empty() else 0
	_sticks.push_front(s)
	_buttons.push_front(held)
	_csticks.push_front(c)
	if _sticks.size() > HISTORY:
		_sticks.pop_back()
		_buttons.pop_back()
		_csticks.pop_back()
	for b in ALL_BUTTONS:
		if ((held & b) and not (prev_held & b)) or (extra & b):
			_press_tick[b] = tick
			if b == Btn.JUMP:
				_jump_from_tap = false
	if tap_jump and _press_tick[Btn.JUMP] != tick and _tap_jump_flick():
		_press_tick[Btn.JUMP] = tick
		_jump_from_tap = true


# --- Override in subclasses ---------------------------------------------------

func _read_stick() -> Vector2:
	return Vector2.ZERO


func _read_buttons() -> int:
	return 0


## Second stick (C-stick), +y = up. Read after the buttons and before
## _read_presses(). Default: centered, so existing sources need no change.
func _read_cstick() -> Vector2:
	return Vector2.ZERO


## Buttons newly pressed this tick even though the logical button was already
## held, e.g. pressing L while R is still held. Lets two physical buttons
## mapped to one action each give a press (Melee wavedash out of shield).
func _read_presses() -> int:
	return 0


# --- Queries ------------------------------------------------------------------

## Stick with +y = up.
func stick(frames_ago := 0) -> Vector2:
	if frames_ago < _sticks.size():
		return _sticks[frames_ago]
	return Vector2.ZERO


## For JUMP with tap jump, a jump started by the stick stays held while the
## stick stays up, so holding up gives a full hop.
func held(b: int) -> bool:
	if not _buttons.is_empty() and (_buttons[0] & b) != 0:
		return true
	return b == Btn.JUMP and _jump_from_tap and stick().y >= TAP_JUMP_HOLD


## True if the latest jump press came from tap jump (stick flicked up).
func jump_from_tap() -> bool:
	return _jump_from_tap


func pressed(b: int) -> bool:
	return _press_tick[b] == tick


## True if the button was pressed within the last `window` frames and that
## press hasn't been used yet. Use consume() once an action acts on it.
func buffered(b: int, window := 1) -> bool:
	var t: int = _press_tick[b]
	return t > tick - window and t > _consumed_tick[b]


func consume(b: int) -> void:
	_consumed_tick[b] = _press_tick[b]


## Flick ("smash input") along x this frame: returns -1, 1, or 0.
## Fires once, on the frame the stick crosses SMASH_THRESHOLD, if it started
## from near neutral within the last SMASH_WINDOW frames. This is what makes
## the fighter dash instead of walk.
func flick_x() -> int:
	return _flick(0)


## Flick along y this frame: -1 = down, 1 = up.
func flick_y() -> int:
	return _flick(1)


## The most recent flick along `axis` (0 = x, 1 = y) within the last `window`
## frames, this one included: -1, 1, or 0. Melee smash attacks accept the
## attack press a few frames after the flick.
func flicked_within(axis: int, window: int) -> int:
	for ago in mini(window, HISTORY - SMASH_WINDOW - 1):
		var f := _flick(axis, ago)
		if f != 0:
			return f
	return 0


## C-stick position, +y = up.
func cstick(frames_ago := 0) -> Vector2:
	if frames_ago < _csticks.size():
		return _csticks[frames_ago]
	return Vector2.ZERO


## Melee C-stick: a press in a direction on the frame the C-stick is pushed
## past SMASH_THRESHOLD (from inside it). Returns the main axis as (+-1, 0) or
## (0, +-1), or ZERO on other frames.
func cstick_press() -> Vector2i:
	var now := cstick(0)
	var prev := cstick(1)
	if now.length() < SMASH_THRESHOLD or prev.length() >= SMASH_THRESHOLD:
		return Vector2i.ZERO
	if absf(now.x) >= absf(now.y):
		return Vector2i(int(signf(now.x)), 0)
	return Vector2i(0, int(signf(now.y)))


## True on the frame the stick reaches TAP_JUMP_HOLD up, if it was below
## TAP_JUMP_START at most TAP_JUMP_WINDOW frames ago.
func _tap_jump_flick() -> bool:
	if stick().y < TAP_JUMP_HOLD or stick(1).y >= TAP_JUMP_HOLD:
		return false
	for i in range(1, TAP_JUMP_WINDOW + 1):
		if stick(i).y < TAP_JUMP_START:
			return true
	return false


func _flick(axis: int, ago := 0) -> int:
	var now: float = stick(ago)[axis]
	var prev: float = stick(ago + 1)[axis]
	if absf(now) < SMASH_THRESHOLD or (absf(prev) >= SMASH_THRESHOLD and signf(prev) == signf(now)):
		return 0
	for i in range(1, SMASH_WINDOW + 1):
		var past: float = stick(ago + i)[axis]
		if absf(past) <= SMASH_START_MAX or signf(past) != signf(now):
			return int(signf(now))
	return 0
