class_name Moveset
extends Resource
## A fighter's moves by slot. The fighter picks a slot from the stick and its
## state (see Fighter._attack_slot) and plays the MoveData in it. An empty
## slot means that input does nothing yet.
##
## Slots: jab_1, jab_2, jab_3, jab_rapid, ftilt (+ ftilt_up / ftilt_down),
## utilt, dtilt, dash_attack, fsmash (+ _up / _down), usmash, dsmash, nair, fair,
## bair, uair, dair, grab, dash_grab, pummel, fthrow, bthrow, uthrow, dthrow,
## getup_attack, special_neutral, special_side, special_up, special_down.
## A slot with an "_air" twin (special_neutral_air) uses the twin in the air.
## Follow-up moves (jab_2, jab_3, the rapid loop) are reached through MoveData
## chain_slot / toggle_chain_slot / end_slot, not straight from input; so are
## special_side_hit (+ _air, MoveData.hit_slot) and special_down_land
## (MoveData.landing_slot).

## Slot name -> move.
@export var moves: Dictionary[StringName, MoveData] = {}


## The move in `slot`, or null if the slot is empty.
func get_move(slot: StringName) -> MoveData:
	return moves.get(slot)
