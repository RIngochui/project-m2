class_name Moveset
extends Resource
## A fighter's moves by slot. The fighter picks a slot from the stick and its
## state (see Fighter._attack_slot) and plays the MoveData in it. An empty
## slot means that input does nothing yet.
##
## Slots: jab_1, jab_2, jab_3, jab_rapid, ftilt, utilt, dtilt, grab, dash_grab,
## pummel, fthrow, bthrow, uthrow, dthrow, getup_attack,
## dash_attack, fsmash, usmash, dsmash, nair, fair, bair, uair, dair.
## Follow-up moves (jab_2, jab_3, the rapid loop) are reached through MoveData
## chain_slot / toggle_chain_slot / end_slot, not straight from input.

## Slot name -> move.
@export var moves: Dictionary[StringName, MoveData] = {}


## The move in `slot`, or null if the slot is empty.
func get_move(slot: StringName) -> MoveData:
	return moves.get(slot)
