class_name ItemPool
extends Resource
## Every item that can be offered, and the seeded pick of what's offered after
## a stage. One file: run/item_pool.tres.

@export var items: Array[ItemData] = []


func find(id: StringName) -> ItemData:
	for i in items:
		if i.id == id:
			return i
	return null


## `count` different items, picked by weight with `rng`, skipping items the
## run already holds at their max_stacks (instant items count how often they
## were taken via `taken`). Fewer if the pool runs out.
func offer(rng: RandomNumberGenerator, count: int, run: RunState, taken := {}) -> Array[ItemData]:
	var options: Array[ItemData] = []
	for i in items:
		var have: int = run.count_of(i.id) + int(taken.get(i.id, 0))
		if i.max_stacks <= 0 or have < i.max_stacks:
			options.append(i)
	var out: Array[ItemData] = []
	while out.size() < count and not options.is_empty():
		var total := 0.0
		for i in options:
			total += i.weight
		var roll := rng.randf() * total
		var pick: ItemData = options.back()
		for i in options:
			roll -= i.weight
			if roll <= 0.0:
				pick = i
				break
		out.append(pick)
		options.erase(pick)
	return out


## Base stats with every held item applied, in pick order. A new resource;
## `base` is untouched.
func stats_for(base: FighterStats, run: RunState) -> FighterStats:
	var s: FighterStats = base.duplicate()
	for id in run.items:
		var item := find(id)
		if item != null:
			item.apply_stats(s)
	return s


## Picking `item`. Its one-off effects apply (heal, stocks, slots). A stat
## item goes into a free slot, or replaces the item at `replace` when every
## slot is full. Returns false (and changes nothing) if a stat item has no
## free slot and no valid `replace`.
func take(item: ItemData, run: RunState, replace := -1) -> bool:
	if not item.is_instant():
		if not run.slots_full():
			run.items.append(item.id)
		elif replace >= 0 and replace < run.items.size():
			run.items[replace] = item.id
		else:
			return false
	run.percent = maxf(0.0, run.percent - item.heal)
	run.stocks += item.extra_stocks
	run.slots += item.extra_slots
	return true
