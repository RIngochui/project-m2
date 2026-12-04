class_name ComboCounter
extends RefCounted
## Training-room combo count for one target: hits landed while it was still
## stunned (hitstun, or held for pummels and throws) add up; any other hit
## starts a new combo. Display bookkeeping only, fed from CombatWorld hit
## records (their "combo" flag); it never changes gameplay.

## Hits and damage of the current (or last) combo.
var hits := 0
var damage := 0.0
## Longest combo since the last reset.
var best_hits := 0
var best_damage := 0.0


## One hit landed. `continues` = the target was stunned when it hit.
func record(continues: bool, dmg: float) -> void:
	if continues and hits > 0:
		hits += 1
		damage += dmg
	else:
		hits = 1
		damage = dmg
	if hits > best_hits or (hits == best_hits and damage > best_damage):
		best_hits = hits
		best_damage = damage


func reset() -> void:
	hits = 0
	damage = 0.0
	best_hits = 0
	best_damage = 0.0
