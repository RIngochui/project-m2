class_name BlastZones
extends Resource
## A room's blast lines in meters (world x / y). Crossing one is a KO; the
## room's CombatWorld checks every fighter once per tick, after hits.
##
## Melee: the top line only KOs a fighter in a damage state (hitstun or
## tumble), so a jump or recovery can poke above it safely.
##
## Rooms derive their blast lines from their camera bounds (from_bounds), so
## the camera and the blast lines can't drift apart: the camera never shows
## past the bounds, and the lines sit `margin` beyond them.

## Left blast line (x, meters). Past it = KO.
@export var left := -28.0
## Right blast line (x, meters).
@export var right := 28.0
## Bottom blast line (y, meters).
@export var bottom := -14.0
## Top blast line (y, meters).
@export var top := 18.0
## Melee rule: crossing the top only KOs while in hitstun or tumble. Off = any crossing KOs.
@export var top_needs_damage_state := true


## Blast lines `margin` meters outside the camera `bounds` (meters, gameplay
## plane; position = bottom-left corner, y up).
static func from_bounds(bounds: Rect2, margin: float) -> BlastZones:
	var z := BlastZones.new()
	z.left = bounds.position.x - margin
	z.right = bounds.end.x + margin
	z.bottom = bounds.position.y - margin
	z.top = bounds.end.y + margin
	return z


## The blast rectangle (meters), for drawing and checks.
func rect() -> Rect2:
	return Rect2(left, bottom, right - left, top - bottom)


## Which line `pos` is past (&"left", &"right", &"bottom", &"top"), or &"" if
## none. `damaged` = the fighter is in hitstun or tumble (for the top rule).
func crossed(pos: Vector3, damaged: bool) -> StringName:
	if pos.x < left:
		return &"left"
	if pos.x > right:
		return &"right"
	if pos.y < bottom:
		return &"bottom"
	if pos.y > top and (damaged or not top_needs_damage_state):
		return &"top"
	return &""


## `pos` pulled back onto the blast rectangle: where the KO effect goes.
func exit_point(pos: Vector3) -> Vector3:
	return Vector3(clampf(pos.x, left, right), clampf(pos.y, bottom, top), 0.0)
