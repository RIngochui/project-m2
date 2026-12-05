class_name BossData
extends Resource
## The run's final fight: a full fighter (an EnemyArchetype gives its body,
## moveset, look and AI), how many stocks it has, the open arena it's fought
## in (blast lines on every side, no barriers), and the character beating it
## unlocks. Who the boss is stays open (docs/DESIGN.md); Phase 4 ships a
## placeholder.

@export var id: StringName = &""
## Shown on the HUD and the intro banner.
@export var display_name := ""
## Body, moveset, look and AI.
@export var archetype: EnemyArchetype
## Stocks the boss has. KO'd by blast lines like a Smash 1v1.
@export var stocks := 2
## The boss arena (should have `barriers` off).
@export var arena: ArenaLayout
## Look of the boss arena.
@export var arena_set: ArenaSet
## Beating the boss unlocks this character.
@export var unlocks: CharacterData
