class_name ItemData
extends Resource
## An item you can pick after a stage. Items are data: stat changes applied to
## the fighter for the rest of the run, plus one-off effects when picked
## (healing, extra stocks). Files live in run/items/.

## Unique id, stored in RunState.items.
@export var id: StringName = &""
## Name shown on the reward card.
@export var display_name := ""
## One line shown on the reward card.
@export_multiline var description := ""
## Relative chance to be offered.
@export var weight := 1.0
## How many you can hold; 0 = no limit. Maxed items aren't offered.
@export var max_stacks := 0

@export_group("When picked")
## Damage % removed from what you carry (healing).
@export var heal := 0.0
## Stocks added.
@export var extra_stocks := 0
## Item slots added.
@export var extra_slots := 0

@export_group("For the rest of the run")
## FighterStats field -> multiplier, applied per stack (1.15 = +15%).
@export var stat_mult: Dictionary = {}
## FighterStats field -> amount added per stack (ints like air_jumps stay ints).
@export var stat_add: Dictionary = {}


## Applies this item's stat changes once (one stack) to `s`.
func apply_stats(s: FighterStats) -> void:
	for key: StringName in stat_mult:
		_set_stat(s, key, float(s.get(key)) * float(stat_mult[key]))
	for key: StringName in stat_add:
		_set_stat(s, key, float(s.get(key)) + float(stat_add[key]))


## True if the item does nothing to stats (pure pickup effects: healing, a
## stock, a slot). Instant items are used up when picked and take no slot.
func is_instant() -> bool:
	return stat_mult.is_empty() and stat_add.is_empty()


static func _set_stat(s: FighterStats, key: StringName, value: float) -> void:
	if typeof(s.get(key)) == TYPE_INT:
		s.set(key, roundi(value))
	else:
		s.set(key, value)
