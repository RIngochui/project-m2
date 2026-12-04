class_name BlastZones
extends Resource
## A room's blast lines in meters (world x / y). Crossing one is a KO; the
## room's CombatWorld checks every fighter once per tick, after hits.
##
## Melee: the top line only KOs a fighter in a damage state (hitstun or
## tumble), so a jump or recovery can poke above it safely.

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
