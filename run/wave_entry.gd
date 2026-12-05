class_name WaveEntry
extends Resource
## One kind of enemy the wave plan can pick: an archetype, what it costs from
## a wave's budget, how many waves must be cleared before it shows up, and how
## often it's picked.

## The enemy.
@export var archetype: EnemyArchetype
## Budget it uses up (RunRules.budget_base / budget_per_wave).
@export var cost := 1.0
## Waves the run must have cleared before it can appear.
@export var min_waves := 0
## Relative pick chance among the entries that fit.
@export var weight := 1.0
