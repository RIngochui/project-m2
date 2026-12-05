class_name ArenaSet
extends Resource
## A family of arena layouts with one look. Each row of the run grid uses one
## set (row 0 the first, row 1 the next, wrapping), and the seed picks a
## layout from it per cell.

@export var id: StringName = &""
## Shown on the map and HUD.
@export var display_name := ""
## Floor block color.
@export var floor_color := Color(0.32, 0.34, 0.4)
## Background color.
@export var sky_color := Color(0.09, 0.1, 0.13)
@export var layouts: Array[ArenaLayout] = []
