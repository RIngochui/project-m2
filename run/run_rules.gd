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
## (playtest 5: a 5-enemy bomb at 20 s + 8 s/enemy = 60 s blew up twice with
## 1-2 enemies left; 9-13 enemy bombs were defused with 16-64 s to spare.
## 45 s + 7 s/enemy: 5 enemies 80 s, 9 enemies 108 s, 13 enemies 136 s.)
@export var bomb_base_frames := 2700
## ...plus this many per enemy in the arena's waves.
@export var bomb_frames_per_enemy := 420
## Each wave cleared (before the last) adds this many frames (playtest: the
## timer felt too short; 600 = 10 s).
@export var bomb_frames_per_wave := 600
## When the timer runs out the bomb goes off like Hero's Kamikazee / Magic
## Burst (SSBU): a glowing fuse with slow motion at the end, then a blast
## sphere that grows over the whole arena. It wipes every enemy (KO, and the
## arena's remaining waves are gone), hits the player (unblockable; a dodge
## timed to the front avoids it) and ends the fight with no item reward.
## Frames of fuse (Kamikazee: blast on frame ~44).
@export var bomb_fuse_frames := 45
## The last this-many fuse ticks run in slow motion (one tick every
## bomb_slow_factor frames; Kamikazee slows time just before the blast).
@export var bomb_slow_ticks := 12
@export var bomb_slow_factor := 3
## Frames the blast front takes to grow from the bomb to bomb_blast_reach
## (Magic Burst's expanding sphere). Each fighter is hit when it arrives.
@export var bomb_blast_frames := 24
## Blast radius in meters at full size (covers any arena).
@export var bomb_blast_reach := 28.0
## Damage to the player at the bomb and at the edge of the reach (lerped by
## distance). Kamikazee: 50 center, 35 outer; ours is milder.
@export var bomb_damage_near := 35.0
@export var bomb_damage_far := 20.0
## The player's launch: Melee angle (away from the bomb), base knockback and
## growth. Survivable at low %, a stock at high % (about 90%+ before the
## blast near it; see run_flow_tests).
@export var bomb_angle := 75
@export var bomb_base_knockback := 40.0
@export var bomb_knockback_growth := 50.0
## Extra items offered for defusing (pick 1 of offer_count + this).
@export var bomb_bonus_offers := 1

@export_group("Power cores (rooftop arenas)")
## Chance a rooftop arena (ArenaSet.power_cores; not the first arena) has a
## power core: a breakable orb that floats in during the fight and escapes if
## it isn't broken in time. Breaking it gives the player Overdrive. Seeded
## per cell. Rooftops never get bombs (no truck up there).
@export var core_chance := 0.5
## Frames into the fight before the core floats in.
@export var core_delay := 300
## Frames it stays before escaping (the timer). It also escapes when the
## arena is cleared.
@export var core_life := 1200
## Damage (the player's attacks, after damage_dealt_mult) it takes to break.
@export var core_hp := 30.0
## Hit radius in meters.
@export var core_radius := 0.7
## Its looping path: half-width and half-height (meters) of the area it
## drifts over (clamped to the camera bounds), and the frames one sweep left
## to right and one bob up and down take.
@export var core_range := Vector2(7.0, 2.2)
@export var core_height := 4.0
@export var core_sweep_frames := 420
@export var core_bob_frames := 170
## A hit knocks it this far-ish (meters/frame of push, decays fast).
@export var core_knock := 0.25
## Overdrive: frames it lasts and the stat changes (an ItemData whose
## stat_mult / stat_add are applied on top of the held items).
@export var core_boost_frames := 720
@export var core_boost: ItemData = preload("res://run/overdrive.tres")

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
