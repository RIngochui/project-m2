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
## Arenas in this set can be bomb defusal arenas (RunRules bomb_chance).
@export var bombs := true
## Arenas in this set can have a power core (RunRules core_chance).
@export var power_cores := false

@export_group("Look (visual only, ArenaDressing)")
## Which prop family dresses the arena and skyline.
@export_enum("Docks", "Rooftops", "Boss") var style := 0
## Sky gradient, top to horizon.
@export var sky_top := Color(0.1, 0.1, 0.16)
@export var sky_horizon := Color(0.5, 0.35, 0.35)
## Low sun disc on the horizon (alpha 0 = none).
@export var sun_disc := Color(1.0, 0.7, 0.4, 0.0)
## Key light colour and strength, and the ambient light.
@export var sun_color := Color(1.0, 0.85, 0.7)
@export var sun_energy := 1.0
@export var ambient_color := Color(0.6, 0.62, 0.72)
## Skyline silhouettes, nearest layer first (they fade toward the horizon).
@export var skyline_colors: Array[Color] = [Color(0.2, 0.2, 0.26), Color(0.28, 0.26, 0.32), Color(0.36, 0.32, 0.38)]
## Lit windows on the near skyline.
@export var window_color := Color(1.0, 0.8, 0.45)
## Floor top trim and the face below it.
@export var trim_color := Color(0.5, 0.52, 0.56)
## What's under the floor: dock water or the building's wall.
@export var under_color := Color(0.12, 0.16, 0.2)
## Graffiti paint colours (our own made-up tags).
@export var paint_colors: Array[Color] = [Color(0.95, 0.3, 0.55), Color(0.3, 0.85, 0.75), Color(0.98, 0.78, 0.2)]
