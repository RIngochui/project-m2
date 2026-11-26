class_name HurtboxData
extends Resource
## One hurtbox: a capsule (or a circle when start == end) in the gameplay
## plane, in units from the fighter's feet. +x is forward and is mirrored when
## the fighter faces left.

## Name for debugging (body, head, ...).
@export var name: StringName = &"body"
## One end of the capsule's center line, in units.
@export var start := Vector2(0.0, 4.0)
## The other end of the capsule's center line, in units.
@export var end := Vector2(0.0, 10.0)
## Capsule radius in units.
@export var radius := 3.5
