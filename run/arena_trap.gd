class_name ArenaTrap
extends Resource
## A trap placed in an ArenaLayout.

enum Kind { FENCE, FAN, COMPACTOR }

## Which trap (traps/: ElectricFence, VentFan, TrashCompactor).
@export var kind := Kind.FENCE
## Position of the trap's base (meters).
@export var at := Vector2.ZERO
## Which way it faces (-1 left, 1 right).
@export_enum("Left:-1", "Right:1") var facing := 1
