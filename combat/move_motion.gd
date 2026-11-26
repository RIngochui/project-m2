class_name MoveMotion
extends Resource
## Fighter movement during part of a move, for lunges (dash attack) and
## specials. Velocity is in units/frame, +x forward (mirrored by facing).

## First move frame this applies on (inclusive).
@export var start := 1
## Last move frame this applies on (inclusive).
@export var end := 1
## Velocity in units/frame. +x is forward, +y is up.
@export var velocity := Vector2.ZERO
## Off: velocity replaces the fighter's velocity and normal friction or
## gravity is skipped on these frames. On: it is added after normal physics.
@export var additive := false
