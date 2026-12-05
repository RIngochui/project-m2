class_name ArenaLayout
extends Resource
## One hand-built run arena as data: solid floor blocks, pass-through
## platforms, traps, where enemies spawn, where the player enters from each
## side, and the exit zones. `Arena` builds it. All values in meters on the
## gameplay plane (x right, y up); the arena's center line is x = 0 and the
## main floor top is usually y = 0.
##
## Exits: left/right are the side barriers at -half_width / +half_width (they
## open after a clear). Top = `top_exit` zone you jump up into. Bottom = the
## `hatch`: a gap in the floor with a solid lid during fights that becomes a
## drop-through platform when the way down is open.

## Unique id (the run's map and tests use it).
@export var id: StringName = &""
## Side barriers at the edges. Off for open arenas (the boss): blast lines
## on every side instead, and ledges anywhere.
@export var barriers := true
## Side barriers sit at x = -half_width and +half_width.
@export var half_width := 11.0
## Solid floor blocks (Rect2: bottom-left corner and size). Floors should run
## past the barriers so an open side exit has ground to walk out on.
@export var floor_blocks: Array[Rect2] = []
## Pass-through platforms: (center x, top y, width).
@export var platforms: Array[Vector3] = []
## Traps placed in this arena.
@export var traps: Array[ArenaTrap] = []
## Enemy spawn points (x, y of the feet). Waves cycle through them.
@export var enemy_spawns: Array[Vector2] = []
## Where the player appears when entering from each side (feet position).
@export var entry_left := Vector2(-9.0, 0.05)
@export var entry_right := Vector2(9.0, 0.05)
## Entering from below: you pop up out of the hatch.
@export var entry_bottom := Vector2(0.0, 0.05)
## Entering from above: you drop in here.
@export var entry_top := Vector2(0.0, 8.0)
## Zone you jump up into to take the top exit (only while it's open).
@export var top_exit := Rect2(-3.0, 9.0, 6.0, 4.0)
## The floor hatch (the way down): the gap in the floor, as a rect whose top
## edge is the floor surface. Size zero = no hatch.
@export var hatch := Rect2(-1.0, -2.0, 2.0, 2.0)
## What the camera may show. The blast lines sit a few meters outside it (the
## top and bottom ones are the ones that matter; the barriers KO at the sides).
@export var camera_bounds := Rect2(-15.0, -8.0, 30.0, 23.0)
