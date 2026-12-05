class_name JuiceSettings
extends Resource
## Tuning for the room's hit feedback (Juice): screen shake, the KO flash,
## hit sparks and the slow motion when a wave's last enemy is KO'd. All
## visual except slow motion, which only changes how many real frames a
## gameplay tick takes (see SlowMotion); the fight itself is the same.
## Times are frames at 60/s.

@export_group("Screen shake")
## Hits below this knockback don't shake the screen (Melee tumble starts at 80).
@export var shake_min_knockback := 80.0
## Shake strength per point of knockback, meters (a 150 knockback hit = 0.27 m).
@export var shake_per_knockback := 0.0018
## Strongest shake from a single hit, meters.
@export var shake_hit_max := 0.45
## A hit's shake lasts its hitlag plus this many frames.
@export var shake_hit_extra_frames := 8
## Shake on a KO (blast line, kill volume, splat KO or trap), meters and frames.
@export var shake_ko := 0.55
@export var shake_ko_frames := 26
## Shake on a wall splat that doesn't KO, meters and frames (a KO splat adds the KO shake later).
@export var shake_splat := 0.4
@export var shake_splat_frames := 18
## Shake when a trap fires, meters and frames.
@export var shake_trap := 0.45
@export var shake_trap_frames := 22
## Shake pattern speed, radians per frame (higher = faster rattle).
@export var shake_frequency := 0.9

@export_group("Sound")
## Play sound effects (assets/sfx, made by tools/make_sfx.py).
@export var sound := true
## Hits below this damage use the light hit sound, below heavy_from the medium one.
@export var sound_medium_from := 6.0
@export var sound_heavy_from := 13.0
## Volume change (dB) for movement sounds (jumps, landings, whooshes) of
## fighters the player doesn't control, so a crowd doesn't drown the player.
@export var sound_others_db := -8.0
## Volume (dB) of attack whooshes, which play on every move.
@export var sound_whoosh_db := -6.0

@export_group("KO flash")
## Full-screen flash on every KO: color, peak opacity and frames to fade out.
@export var ko_flash_color := Color(1.0, 0.96, 0.82)
@export var ko_flash_alpha := 0.38
@export var ko_flash_frames := 12

@export_group("Hit sparks")
## Spark size (meters across) = base + damage * per_damage, capped at max.
@export var spark_size_base := 0.45
@export var spark_size_per_damage := 0.05
@export var spark_size_max := 1.6
## Frames a spark lasts (at full speed; slow motion stretches it).
@export var spark_frames := 14
## A wall splat's spark is sized like a hit of this much damage.
@export var splat_spark_damage := 20.0
## Sparks on a shield are this much smaller and tinted (shield_spark_color).
@export var shield_spark_scale := 0.6
@export var shield_spark_color := Color(0.7, 0.9, 1.0)

@export_group("Slow motion")
## Slow motion when the last enemy of a wave is KO'd: on or off.
@export var slow_motion_on_wave_clear := true
## Real (physics) frames the slow motion lasts. 90 = 1.5 s.
@export var slow_motion_frames := 90
## One gameplay tick every this many physics frames while slowed (3 = third speed).
@export var slow_motion_factor := 3
