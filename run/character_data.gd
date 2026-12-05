class_name CharacterData
extends Resource
## A playable character: body, moves and look. Jax is always playable; bosses
## unlock theirs when beaten (Unlocks). RunRoom applies it to the player.

## Unique id (saved in the unlocks file and RunState.character).
@export var id: StringName = &""
@export var display_name := ""
## One line for character select.
@export_multiline var description := ""
## Movement, weight, shield and hurtboxes.
@export var stats: FighterStats
@export var moveset: Moveset
## Imported .glb played by a FighterVisual. Empty = the coloured capsule.
@export var model_scene: PackedScene
## Capsule colour (and tint when there's no model).
@export var body_color := Color(0.35, 0.55, 0.9)
## Collision capsule height in meters (the hurtboxes in `stats` should match).
@export var height := 1.6
## Always playable (no unlock needed).
@export var starter := false
