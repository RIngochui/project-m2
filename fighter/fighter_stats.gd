class_name FighterStats
extends Resource
## Every tunable movement number for one fighter, plus weight, tech and getup
## timings, grab hold numbers and hurtboxes.
##
## Speeds and accelerations use Melee's units per frame, and timings are in
## frames at 60 fps, so community frame data can be compared directly.
## Fighter.UNIT converts units to meters (1 unit = 0.1 m; the capsule is
## 1.6 m, about 16 units tall).
##
## Defaults are a medium-weight brawler: between Mario and Falcon.
## These are starting points for tuning, not Melee's exact values.

@export_group("Walk")
@export var walk_accel := 0.1
@export var walk_max := 1.1
## Ground friction. Doubled while moving faster than walk_max, as in Melee.
## This is what sets wavedash length.
@export var traction := 0.06

@export_group("Dash and run")
@export var dash_initial := 1.6
@export var dash_accel := 0.12
@export var run_max := 1.7
@export var run_accel := 0.12
## Length of the initial dash. A flick back during it turns instantly (dash dance).
@export var dash_frames := 13
@export var run_brake_frames := 18
@export var run_turn_frames := 20

@export_group("Jump")
@export var jump_squat := 4
@export var full_hop := 2.5
@export var short_hop := 1.6
@export var double_jump := 2.3
@export var air_jumps := 1
## Horizontal speed on leaving the ground = ground speed * this + stick x * jump_h_stick.
@export var jump_h_ground_mult := 0.75
@export var jump_h_stick := 0.8
@export var jump_h_max := 1.2
## A double jump sets horizontal speed to stick x * this (it can reverse momentum).
@export var double_jump_h := 0.9

@export_group("Air")
@export var gravity := 0.1
@export var max_fall := 1.8
@export var fast_fall := 2.5
@export var air_accel := 0.06
@export var air_max := 1.0
@export var air_friction := 0.02

@export_group("Airdodge and wavedash")
@export var airdodge_speed := 3.1
## Airdodge speed is multiplied by this every frame of the dodge.
@export var airdodge_decay := 0.9
@export var airdodge_move_frames := 30
@export var airdodge_total := 40
@export var airdodge_intangible_start := 4
@export var airdodge_intangible_end := 29
## Melee puts you in helpless fall after an airdodge. Off by default:
## harsh in a metroidvania with pits everywhere.
@export var airdodge_helpless := false
## Horizontal speed kept when an airdodge hits the ground.
@export var wavedash_speed_mult := 0.8
@export var wavedash_lag := 10

@export_group("Landing")
@export var landing_lag := 4
@export var helpless_landing_lag := 10

@export_group("Ledge")
## Frames after grabbing before you can act.
@export var ledge_catch := 7
@export var ledge_hang_max := 300
## Intangible on grab, only if you touched the ground since the last grab.
@export var ledge_intangible := 30
@export var ledge_regrab_cooldown := 30
@export var ledge_getup_frames := 30
@export var ledge_roll_frames := 40
@export var ledge_jump := 2.6
## Meters.
@export var ledge_getup_distance := 0.7
@export var ledge_roll_distance := 2.0

@export_group("Shield")
## Shield health when full (Melee 60). The bubble shrinks as it drops.
@export var shield_max := 60.0
## Shield health lost per frame while the shield is held (Melee 0.28).
@export var shield_drain := 0.28
## Shield health regained per frame while not shielding (Melee 0.07).
@export var shield_regen := 0.07
## Lag after letting go of the shield before you can act (Melee 15).
@export var shield_release_frames := 15
## Upward speed (units/frame) when the shield breaks: the fighter pops up,
## falls, then is dizzy for CombatRules' percent-based stun. Placeholder: Melee
## sets this per character and SmashWiki doesn't list it.
@export var shield_break_pop := 2.5
## Shield health right after recovering from a break (Melee 30).
@export var shield_break_reset := 30.0
## Smallest bubble size (fraction of full) so a nearly broken shield stays
## visible. The bubble's size is also its hit area: hitboxes outside it reach
## the hurtboxes (shield pokes).
@export var shield_min_scale := 0.25
## Full shield bubble radius in units and its center from the feet. Matches the
## drawn bubble (0.95 m at 0.8 m in fighter.tscn). Bubble scale =
## max(shield_min_scale, health / shield_max). (Melee's own size formula is
## (HP * 0.5 / 60) * 0.85 + 0.15; not used, to keep the drawn bubble.)
@export var shield_radius := 9.5
@export var shield_center := Vector2(0.0, 8.0)
## Allow shielding during the initial dash. Melee doesn't (only run, walk,
## idle and so on); on here because dashing in and shielding is friendlier
## against crowds. Turn off for strict Melee.
@export var shield_from_dash := true
## Stick down past this while shielding = spot dodge. A down flick passes it
## too, and so does holding down when you press shield.
@export var spot_dodge_stick := 0.7

@export_group("Front guard (riot shield)")
## Riot shield instead of a bubble: the shield is an upright slab in front of
## the fighter (guard_x, guard_bottom..guard_top, guard_radius, units from the
## feet), it is up in guard_states as well as the shield state, and it only
## blocks hits from an attacker in front whose hitbox center is not above
## guard_top. Hits from behind or above, grabs and throws get through. Uses the
## normal shield health, stun, pushback and break rules; after shieldstun the
## fighter goes straight back to idle (no release lag). Off = Melee bubble.
@export var front_guard := false
## States the front guard is up in, besides shield and shield_stun.
@export var guard_states: Array[StringName] = [&"idle", &"walk"]
## Slab position in front of the feet, units (mirrored by facing).
@export var guard_x := 7.0
## Bottom and top of the slab's center line, units above the feet. A hitbox
## whose center is above guard_top counts as "from above" and gets through.
@export var guard_bottom := 2.0
@export var guard_top := 15.0
## Slab half-thickness, units.
@export var guard_radius := 3.0

@export_group("Spot dodge and roll")
## Total frames of a spot dodge (Melee about 27).
@export var spot_dodge_frames := 27
## First and last spot dodge frames you're intangible on (Melee about 2-15).
@export var spot_dodge_intangible_start := 2
@export var spot_dodge_intangible_end := 15
## Total frames of a roll, forward or back (Melee about 30-35).
@export var roll_frames := 32
## First and last roll frames you're intangible on (Melee about 4-19).
@export var roll_intangible_start := 4
@export var roll_intangible_end := 19
## Distance a roll covers, in units (17 = 1.7 m). Rolls stop at stage edges
## and walls instead of going off.
@export var roll_distance := 17.0
## The roll covers roll_distance evenly over frames 1..this, then stands
## still for the rest of roll_frames.
@export var roll_move_frames := 24

@export_group("Platforms")
## Frames platforms are ignored after dropping through one.
@export var platform_drop_frames := 10

@export_group("Input")
## Frames a jump or airdodge press is remembered. Melee has none; a small
## buffer makes the game friendlier without changing the tech.
@export var input_buffer := 3
## Stick x needed to walk, and to turn a run around.
@export var walk_threshold := 0.25
@export var run_hold_threshold := 0.6

@export_group("Attacks")
## Stick y (up or down) past this angles a forward tilt or forward smash.
## Placeholder: SmashWiki doesn't give Melee's angle threshold.
@export var angled_stick := 0.3
## Air drift while helpless, as a fraction of normal air drift.
@export var helpless_drift_mult := 0.6

@export_group("Weight")
## Weight in Melee's knockback formula: heavier = less knockback. Melee
## Captain Falcon is 104 (the design reference). Melee weights run from about 55 to 117.
@export var weight := 104.0

@export_group("Wall splat")
## A wall splat (CombatRules.wall_splat_min_speed) is a KO when this
## fighter's percent, after the splat's bonus damage, is at least this.
## Otherwise it drops off the wall into a knockdown. Light grunts die to walls
## early; the brawler and elites only at very high percent. Invented.
@export var wall_splat_ko_percent := 150.0
## A splat at least this fast (units/frame into the wall) is a KO at any
## percent. 0 = never by speed alone. Invented.
@export var wall_splat_ko_speed := 0.0

@export_group("Body size")
## Scales the whole body: hurtboxes, this fighter's own attack hitboxes, the
## shield and riot guard, grab hold distance, ledge grab reach and hang
## position, the collision capsule and the model. Speeds, jump heights and
## move travel distances are not scaled. 1 = the size the data is authored at.
@export var body_scale := 1.0

@export_group("Run modifiers (items)")
## Multiplies the damage this fighter's hits and throws deal. 1 = normal; run
## items raise it (run/items/). Applied after smash charge.
@export var damage_dealt_mult := 1.0
## Multiplies the knockback this fighter's hits and throws deal. 1 = normal.
@export var knockback_dealt_mult := 1.0

@export_group("Tech and getups")
## Stick x past this when a tech lands = tech roll that way; also picks a getup roll.
@export var tech_roll_stick := 0.5
## Tech in place: length and last intangible frame (Melee 26, 1-20).
@export var tech_frames := 26
@export var tech_intangible_end := 20
## Tech roll: length and last intangible frame (Melee 40, 1-20).
@export var tech_roll_frames := 40
@export var tech_roll_intangible_end := 20
## Tech roll distance in units, covered over frames 1..tech_roll_move_frames.
## Placeholder (SmashWiki gives no distance): same as the ground roll.
@export var tech_roll_distance := 17.0
@export var tech_roll_move_frames := 24
## Wall tech: length and last intangible frame (Melee 31, 1-14).
@export var wall_tech_frames := 31
@export var wall_tech_intangible_end := 14
## Ceiling tech: length and last intangible frame (Melee 26, 1-17).
@export var ceiling_tech_frames := 26
@export var ceiling_tech_intangible_end := 17
## Missed tech: bounce on the ground, hittable, before lying (Melee 26).
@export var knockdown_frames := 26
## Frames lying before a forced getup. Placeholder: SmashWiki only says "a
## few seconds".
@export var lying_max_frames := 120
## Stick y past this while lying = stand up.
@export var getup_stick := 0.5
## Getup (stand): length and last intangible frame (Melee 30, 1-23).
@export var getup_frames := 30
@export var getup_intangible_end := 23
## Getup roll: length (Melee 35) and last intangible frame forward / back
## (Melee 1-19 / 1-29).
@export var getup_roll_frames := 35
@export var getup_roll_forward_intangible_end := 19
@export var getup_roll_back_intangible_end := 29
## Getup roll distance in units over frames 1..getup_roll_move_frames.
## Placeholder (not on SmashWiki): same as the ground roll.
@export var getup_roll_distance := 17.0
@export var getup_roll_move_frames := 24

@export_group("Grab")
## A held fighter is kept this far in front of the grabber, in units.
## Placeholder (Melee holds by a bone; not on SmashWiki).
@export var grab_hold_offset := 8.0
## Grab release (hold timer ran out): both fighters slide apart at this speed
## (units/frame) and can't act for grab_release_frames. Placeholders: SmashWiki
## doesn't give Melee's release animations.
@export var grab_release_speed := 1.0
@export var grab_release_frames := 30

@export_group("Finishers")
## Held at or past this percent, a down throw next to an armed trap throws
## this fighter into it: a one-use KO (traps/trap.gd). Negative = never
## (players, bosses). Only fighters on an enemy team (team >= 0) are finished.
@export var trap_finish_percent := -1.0
## Held at or past this percent, a down throw at a ledge over a drop spikes
## this fighter down off it: a KO (CombatWorld, CombatRules ledge_finish_*).
## Negative = never.
@export var ledge_finish_percent := -1.0

@export_group("Hurtboxes")
## Where this fighter can be hit: capsules in units from the feet, +x forward
## (mirrored by facing). Empty = can't be hit. The brawler uses a body capsule
## and a head circle that cover the 1.6 m placeholder capsule.
@export var hurtboxes: Array[HurtboxData] = []
