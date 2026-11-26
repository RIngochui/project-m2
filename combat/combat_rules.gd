class_name CombatRules
extends Resource
## Game-wide combat constants. Defaults are Melee's published values; the
## knockback formula constants join this resource in the next milestone.

## Shield health a hit removes = (hitbox damage + hitbox shield_damage) * this.
## Melee: 0.7 for a fully pressed shield.
@export var shield_damage_mult := 0.7
