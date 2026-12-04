class_name EnemyMoveChoice
extends Resource
## One attack an enemy's AI may pick once it holds an attack token. The AI
## picks among the choices that fit the target's height (weighted by
## `weight`), gets into range, and presses the inputs for `slot` (EnemyInput
## knows how each moveset slot is input, so the move itself stays MoveData in
## the enemy's Moveset).
##
## Distances are Melee units (0.1 m), horizontal, from the enemy's feet to the
## target's feet. The target is "seen" archetype.reaction_frames late.

enum Approach {
	## Stand (or walk) into range, face the target and press.
	GROUND,
	## Dash in and press while dashing or running (dash attack, dash grab).
	RUN,
	## Short hop toward the target and press the aerial `air_frame` frames
	## after leaving the ground.
	HOP,
}

## Moveset slot to play: jab_1, ftilt, dtilt, utilt, fsmash, usmash, dsmash,
## dash_attack, grab, dash_grab, nair, fair, bair, uair, dair.
@export var slot: StringName = &"jab_1"
## Relative chance of picking this among the choices that fit right now.
@export var weight := 1.0
## The AI presses the move when the target is this far away (units).
@export var range_min := 0.0
@export var range_max := 12.0
## The target's feet must be this far above the enemy's feet (units; negative
## = below) for the move to be picked.
@export var height_min := -6.0
@export var height_max := 10.0
## How the move is started (see Approach).
@export var approach := Approach.GROUND
## HOP only: frames after leaving the ground the aerial is pressed.
@export var air_frame := 3
