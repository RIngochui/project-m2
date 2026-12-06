class_name RunMap
extends RefCounted
## The arena grid as rules, no nodes: which arena set and layout each cell
## gets, and which exits a cleared arena opens. Cells are Vector2i (x right,
## y up); the run starts at (0, 0).
##
## - Row y uses arena set y % sets.size(), so going up changes the set and
##   going right stays in it.
## - The layout in a cell is picked from the run seed (only the seed and the
##   cell: the same cell is the same arena however you got there), never the
##   same as the cell to its left when the set has more than one layout.
## - A cleared arena opens right and top (new ground, branching), and the way
##   back left / down to any cell next to it you've visited. Row 0 has no
##   way down.

## RunState.cell_seed salts.
const SALT_LAYOUT := 1
const SALT_WAVES := 2
const SALT_OFFER := 3
const SALT_AI := 4
const SALT_MODE := 5
const SALT_CORE := 6

const DIRS := {
	&"right": Vector2i(1, 0), &"left": Vector2i(-1, 0), &"top": Vector2i(0, 1), &"bottom": Vector2i(0, -1),
}
## The side of the new arena you come in through, by the exit you took.
const ENTRY_SIDE := {&"right": &"left", &"left": &"right", &"top": &"bottom", &"bottom": &"top"}

var sets: Array[ArenaSet] = []


func _init(arena_sets: Array[ArenaSet]) -> void:
	sets = arena_sets


func set_for(c: Vector2i) -> ArenaSet:
	return sets[posmod(c.y, sets.size())]


func layout_for(run: RunState, c: Vector2i) -> ArenaLayout:
	var s := set_for(c)
	var n := s.layouts.size()
	# Walk the row from x = 0 so each pick compares with its left neighbor's
	# actual (possibly shifted) pick, not its raw one.
	var prev := -1
	var i := 0
	for x in range(mini(c.x, 0), c.x + 1):
		i = _raw_pick(run, Vector2i(x, c.y), n)
		if n > 1 and i == prev:
			i = (i + 1) % n
		prev = i
	return s.layouts[i]


func _raw_pick(run: RunState, c: Vector2i, n: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = run.cell_seed(c, SALT_LAYOUT)
	return rng.randi_range(0, n - 1)


## True if the arena at `c` is a bomb defusal arena (never the first one).
func is_bomb(run: RunState, c: Vector2i, chance: float) -> bool:
	if c == Vector2i.ZERO or chance <= 0.0:
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = run.cell_seed(c, SALT_MODE)
	return rng.randf() < chance


## True if the arena at `c` has a power core (never the first arena).
func is_core(run: RunState, c: Vector2i, chance: float) -> bool:
	if c == Vector2i.ZERO or chance <= 0.0:
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = run.cell_seed(c, SALT_CORE)
	return rng.randf() < chance


## Exits a cleared arena at `c` opens: {&"right": bool, &"top": .., &"left": .., &"bottom": ..}.
func exits(run: RunState, c: Vector2i) -> Dictionary:
	return {
		&"right": true,
		&"top": true,
		&"left": run.visited.has(c + DIRS[&"left"]),
		&"bottom": c.y > 0 and run.visited.has(c + DIRS[&"bottom"]),
	}


func neighbor(c: Vector2i, exit: StringName) -> Vector2i:
	return c + DIRS[exit]
