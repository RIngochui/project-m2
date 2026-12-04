class_name ScreenShake
extends RefCounted
## Camera shake as a fixed pattern: no random numbers, so the same hits give
## the same shake every time (and replays look identical). Visual only: the
## camera adds offset() to its position; nothing in gameplay reads it.
##
## A shake has a strength (meters) that fades linearly to 0 over its length
## in frames. A new shake that is stronger than what is left replaces it;
## a weaker one only extends the length if it would last longer. The pattern
## is two sines at unrelated frequencies (a wobble that never lines up into a
## visible loop), leaning along `direction` (a hit's launch direction) when
## one is given.

## Pattern speed, radians per frame on x. y runs at Y_RATIO times this.
var frequency := 0.9
## y frequency relative to x. Irrational-ish so the pattern never repeats visibly.
const Y_RATIO := 1.618
## Share of the shake across the direction (0 = only along it).
const CROSS := 0.35

var strength := 0.0
var length := 0
var frame := 0
var direction := Vector2.ZERO


## Adds a shake of `meters` lasting `frames`, leaning along `dir` (zero = both axes).
func add(meters: float, frames: int, dir := Vector2.ZERO) -> void:
	if meters <= 0.0 or frames <= 0:
		return
	var left := current_strength()
	if meters >= left:
		strength = meters
		length = frames
		frame = 0
		direction = dir.normalized()
	elif frames > length - frame:
		length = frame + frames


## Advances one frame. Call once per physics frame (and not while paused).
func step() -> void:
	if frame < length:
		frame += 1


## Strength now, after fading.
func current_strength() -> float:
	if length <= 0 or frame >= length:
		return 0.0
	return strength * (1.0 - float(frame) / float(length))


## Camera offset now (meters, x and y). Zero once the shake is over.
func offset() -> Vector2:
	return pattern(current_strength(), frame, frequency, direction)


## The shake offset for `meters` of strength at `at_frame`. Pure.
static func pattern(meters: float, at_frame: int, freq: float, dir: Vector2) -> Vector2:
	if meters <= 0.0:
		return Vector2.ZERO
	var t := float(at_frame)
	var wobble := Vector2(sin(t * freq), sin(t * freq * Y_RATIO + 1.1))
	if dir == Vector2.ZERO:
		return wobble * meters
	var along := dir * wobble.x
	var across := Vector2(-dir.y, dir.x) * wobble.y * CROSS
	return (along + across) * meters
