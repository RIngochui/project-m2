class_name RunRules
extends Resource
## Tuning for a run: stocks, item slots, when the boss opens, and how wave
## sets grow with the number of waves cleared. One file: run/run_rules.tres.

@export_group("Run")
## Stocks at the start of a run.
@export var start_stocks := 3
## Item slots at the start of a run.
@export var start_slots := 4
## Items offered after each cleared wave set (pick one).
@export var offer_count := 3
## Wave sets to clear before the boss arena opens (the next exit leads there).
@export var boss_after_sets := 10

@export_group("Bomb defusal arenas")
## Chance an arena (not the first) is a bomb arena: clear every wave before
## the timer runs out. Seeded per cell, so it stays one on a revisit.
@export var bomb_chance := 0.3
## Timer = this many frames...
@export var bomb_base_frames := 1200
## ...plus this many per enemy in the arena's waves (8 s: playtest waves
## took 20-40 s for 2-3 grunts).
@export var bomb_frames_per_enemy := 480
## Each wave cleared (before the last) adds this many frames (playtest: the
## timer felt too short; 600 = 10 s).
@export var bomb_frames_per_wave := 600
## The bomb going off ends the run (else it only costs a stock).
@export var bomb_loses_run := true
## Extra items offered for defusing (pick 1 of offer_count + this).
@export var bomb_bonus_offers := 1

@export_group("Waves")
## Waves per wave set, before and after `late_from_waves` waves cleared.
@export var waves_early := 2
@export var waves_late := 3
@export var late_from_waves := 8
## Enemy budget of a wave with nothing cleared, and how much it grows per
## wave cleared. Each WaveEntry costs some of it (a grunt 1, an elite 3).
@export var budget_base := 2.0
@export var budget_per_wave := 0.2
## The last wave of a set gets this much extra budget.
@export var last_wave_bonus := 1.0
## Never more enemies than this in one wave (the attack director still lets
## only a few attack at once).
@export var max_wave_size := 5
## What waves are made of.
@export var spawn_table: Array[WaveEntry] = []

@export_group("Enemy difficulty")
## Added to each enemy's aggression per wave cleared (capped at 1).
@export var aggression_per_wave := 0.015
## Reaction frames taken off per this many waves cleared.
@export var waves_per_reaction_frame := 3
## Reaction time never goes below this, frames.
@export var reaction_min := 8
## Added to DI and tech chances per wave cleared (capped at 1).
@export var defence_per_wave := 0.012
## Enemy knockback in runs: their hits launch this much harder from the
## start (playtest: high % barely moved the player)...
@export var knockback_base_mult := 1.2
## ...plus this much per wave cleared...
@export var knockback_per_wave := 0.01
## ...up to this. Multiplies the archetype's own knockback_dealt_mult.
@export var knockback_max_mult := 1.5
