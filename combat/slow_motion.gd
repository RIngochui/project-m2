class_name SlowMotion
extends RefCounted
## Frame-counted slow motion for a room: the CombatWorld asks advance() once
## per physics frame and only runs a gameplay tick when it says so. During
## slow motion that is one tick every `factor` physics frames, for `frames_left`
## physics frames. Physics still runs at 60/s and every gameplay tick is the
## same 60-tick step as always, so the fight plays out exactly as it would at
## full speed, just spread over more real frames. Nothing reads wall-clock time.
##
## Off unless `enabled`: the test room turns it on only for a live player, so
## headless tests run at full speed unless a test turns it on itself.
##
## Visual helpers (visual_scale, alpha) let effects and fighter visuals slow
## down and interpolate between ticks; they never feed back into gameplay.

## start() does nothing while false.
var enabled := false
## Physics frames of slow motion left (0 = full speed).
var frames_left := 0
## One gameplay tick every `factor` physics frames while active.
var factor := 1
## Physics frames since the last gameplay tick (0 = this frame ran one).
var since_tick := 0
## Gameplay ticks skipped since this gate was made (for the overlay and tests).
var skipped := 0
var _phase := 0


## Slows the game for `frames` physics frames, one gameplay tick every
## `slow_factor` frames. A new call replaces a running slow motion. The first
## physics frame after the call runs a tick, so the slowdown starts smoothly.
func start(frames: int, slow_factor: int) -> void:
	if not enabled or frames <= 0 or slow_factor <= 1:
		return
	frames_left = frames
	factor = slow_factor
	_phase = 0


## Ends slow motion now.
func stop() -> void:
	frames_left = 0
	factor = 1
	_phase = 0


func is_active() -> bool:
	return frames_left > 0


## Called once per physics frame by the CombatWorld. True = run a gameplay
## tick this frame.
func advance() -> bool:
	if frames_left <= 0:
		since_tick = 0
		return true
	var run := _phase == 0
	_phase = (_phase + 1) % factor
	frames_left -= 1
	if frames_left == 0:
		factor = 1
		_phase = 0
	if run:
		since_tick = 0
	else:
		since_tick += 1
		skipped += 1
	return run


## How fast gameplay time runs compared to real time (1 = full speed). For
## effects that should slow down with the fight.
func visual_scale() -> float:
	return 1.0 / float(factor) if is_active() else 1.0


## How far the visuals are from the last gameplay tick toward the next one
## (0..1), given the engine's physics interpolation `fraction` for this
## rendered frame. 1 when not slowed.
func alpha(fraction: float) -> float:
	if not is_active():
		return 1.0
	return clampf((float(since_tick) + fraction) / float(factor), 0.0, 1.0)
