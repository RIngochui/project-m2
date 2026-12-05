class_name RunState
extends RefCounted
## Everything about the run in progress, as plain data: the seed, where you
## are on the arena grid, which arenas you've visited and cleared, how many
## waves you've cleared (difficulty scales with it), stocks, the damage % you
## carry, and the items in your slots. Serializable (to_dict / from_dict) so a
## run can be saved, replayed from its seed, or sent over a network later.
##
## The grid: cells are Vector2i, x to the right, y up. The run starts at (0, 0).

## The run seed. Arena layouts, waves and item offers all derive from it.
var seed := 0
## The arena you're in.
var cell := Vector2i.ZERO
## Every cell you've entered.
var visited: Array[Vector2i] = [Vector2i.ZERO]
## Cell -> how many wave sets you've cleared there.
var cleared := {}
## Single waves cleared this run. Difficulty scales with this.
var waves_cleared := 0
## Wave sets (whole arena fights) cleared this run. The boss opens after enough.
var sets_cleared := 0
## Stocks left. The run ends when a KO takes the last one.
var stocks := 3
## Damage % carried into the next arena (healing items lower it).
var percent := 0.0
## Item ids in your slots (duplicates = stacks), at most `slots` of them.
var items: Array[StringName] = []
## Item slots you have (an extra-slot item adds one).
var slots := 4
## Instant item id -> times picked (they take no slot, but max_stacks still
## limits how often they're offered).
var taken := {}
## The playable character (Jax for now; bosses unlock more).
var character: StringName = &"jax"
## Enemies KO'd this run, for the summary.
var enemies_kod := 0
## Game frames spent fighting this run, for the summary.
var frames := 0
## True once you're in (or past) the boss arena.
var at_boss := false
## &"" while running, &"won" or &"lost" once over.
var result: StringName = &""


static func create(run_seed: int, rules: RunRules, who: StringName = &"jax") -> RunState:
	var r := RunState.new()
	r.seed = run_seed
	r.stocks = rules.start_stocks
	r.slots = rules.start_slots
	r.character = who
	return r


## How many of item `id` are in your slots.
func count_of(id: StringName) -> int:
	return items.count(id)


func slots_full() -> bool:
	return items.size() >= slots


func is_cleared(c: Vector2i) -> bool:
	return int(cleared.get(c, 0)) > 0


## Times you've cleared a wave set at `c` (0 = never).
func clears_at(c: Vector2i) -> int:
	return int(cleared.get(c, 0))


## A seed for one thing about one cell (`salt` keeps layout, waves and offers
## on separate streams; `visit` separates re-entries), so arenas don't depend
## on what happened before.
func cell_seed(c: Vector2i, salt: int, visit := 0) -> int:
	return hash([seed, c.x, c.y, salt, visit])


## Records a cleared wave set of `waves` waves in the current cell.
func record_clear(waves: int) -> void:
	cleared[cell] = clears_at(cell) + 1
	waves_cleared += waves
	sets_cleared += 1


## Moves to `c` and remembers it as visited.
func enter(c: Vector2i) -> void:
	cell = c
	if not visited.has(c):
		visited.append(c)


func to_dict() -> Dictionary:
	var cl := []
	for c: Vector2i in cleared:
		cl.append([c.x, c.y, cleared[c]])
	return {
		"version": 1, "seed": seed, "cell": [cell.x, cell.y],
		"visited": visited.map(func(c: Vector2i) -> Array: return [c.x, c.y]), "cleared": cl,
		"waves_cleared": waves_cleared, "sets_cleared": sets_cleared, "stocks": stocks, "percent": percent,
		"items": items.map(func(i: StringName) -> String: return String(i)), "slots": slots,
		"taken": _taken_dict(),
		"character": String(character), "enemies_kod": enemies_kod, "frames": frames, "at_boss": at_boss,
		"result": String(result),
	}


func _taken_dict() -> Dictionary:
	var out := {}
	for k: StringName in taken:
		out[String(k)] = taken[k]
	return out


static func from_dict(d: Dictionary) -> RunState:
	var r := RunState.new()
	r.seed = int(d.get("seed", 0))
	var c: Array = d.get("cell", [0, 0])
	r.cell = Vector2i(int(c[0]), int(c[1]))
	r.visited.clear()
	for v: Array in d.get("visited", [[0, 0]]):
		r.visited.append(Vector2i(int(v[0]), int(v[1])))
	for e: Array in d.get("cleared", []):
		r.cleared[Vector2i(int(e[0]), int(e[1]))] = int(e[2])
	r.waves_cleared = int(d.get("waves_cleared", 0))
	r.sets_cleared = int(d.get("sets_cleared", 0))
	r.stocks = int(d.get("stocks", 3))
	r.percent = float(d.get("percent", 0.0))
	for i: String in d.get("items", []):
		r.items.append(StringName(i))
	r.slots = int(d.get("slots", 4))
	var t: Dictionary = d.get("taken", {})
	for k: String in t:
		r.taken[StringName(k)] = int(t[k])
	r.character = StringName(d.get("character", "jax"))
	r.enemies_kod = int(d.get("enemies_kod", 0))
	r.frames = int(d.get("frames", 0))
	r.at_boss = bool(d.get("at_boss", false))
	r.result = StringName(d.get("result", ""))
	return r
