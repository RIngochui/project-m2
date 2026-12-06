class_name CombatRules
extends Resource
## Game-wide combat constants. Defaults are Melee's published values
## (SmashWiki: Knockback, Hitstun, Hitlag, Sakurai angle, Directional
## influence, Shield). Change these, not the formulas in Knockback.

@export_group("Shield")
## Shield health a hit removes = (hitbox damage + hitbox shield_damage) * this.
## Melee: 0.7 for a fully pressed shield.
@export var shield_damage_mult := 0.7
## Shieldstun frames = floor((damage * shield_stun_mult + shield_stun_add) * shield_stun_scale).
## Melee: 0.45, 2 and 200/201.
@export var shield_stun_mult := 0.45
@export var shield_stun_add := 2.0
@export var shield_stun_scale := 200.0 / 201.0
## Defender pushback speed (units/frame, then ground friction) =
## min((floor(damage) * shield_push_mult + shield_push_add) * shield_push_factor, shield_push_max).
## Melee: 0.09, 0.4, 0.6 (normal shield; 1 for powershield), max 2.
@export var shield_push_mult := 0.09
@export var shield_push_add := 0.4
@export var shield_push_factor := 0.6
@export var shield_push_max := 2.0
## A grounded attacker hitting a shield is pushed back at damage * attacker_push_mult
## + attacker_push_add units/frame. Melee: 0.07 and 0.02.
@export var attacker_push_mult := 0.07
@export var attacker_push_add := 0.02
## Shield break stun (dizzy) frames = max(shield_break_stun_base - percent, 0)
## + shield_break_stun_add. Melee: (400 - p) + 90.
@export var shield_break_stun_base := 400.0
@export var shield_break_stun_add := 90.0

@export_group("Tech")
## A shield press opens a tech window this long: touch the ground (or a wall
## or ceiling) in tumble before it closes to tech. Melee: 20.
@export var tech_window := 20
## A shield press within this many frames of the previous one closes the
## window instead (mashing fails). Counted outside hitlag. Melee: 40.
@export var tech_lockout := 40
## A hit on a knocked-down fighter that deals at most this much damage (and
## doesn't tumble) forces a getup instead of hitstun (jab reset). Melee: 7.
@export var jab_reset_max_damage := 7.0

@export_group("Smash attacks")
## A flick of the stick within this many frames of the attack press (the press
## frame included) makes a smash attack instead of a tilt. Melee: 3 (SmashWiki
## Forward smash: "3-frame window" after tapping the stick).
@export var smash_input_window := 3
## Most frames a smash attack can be held at its charge frame. Melee: 60.
@export var smash_charge_frames := 60
## Damage multiplier at full charge, scaling linearly with the frames charged.
## Melee: 1.3671.
@export var smash_charge_mult := 1.3671

@export_group("Grab")
## Hold length in frames = floor(grab_base_frames + grab_frames_per_percent * percent).
## Melee: 76 + 1.6p (no handicap).
@export var grab_base_frames := 76.0
@export var grab_frames_per_percent := 1.6
## Frames each mash input (button press or stick flick) takes off. Melee: 6.
@export var grab_mash_frames := 6.0
## Weight throws use in the knockback formula, whatever the victim weighs.
## Melee: 100 (throw speed can still depend on weight, see MoveData).
@export var throw_weight := 100.0

@export_group("Knockback formula")
## KB = ((p/percent_div + p*d/damage_div) * weight_num/(w + weight_offset)
##       * kb_mult + kb_add) * kbg/100 + bkb, with p = percent after the hit.
## Melee: 10.
@export var percent_div := 10.0
## Melee: 20.
@export var damage_div := 20.0
## Melee: 200 (with weight_offset 100, a weight-100 fighter gets 1x).
@export var weight_num := 200.0
## Melee: 100.
@export var weight_offset := 100.0
## Melee: 1.4.
@export var kb_mult := 1.4
## Flat knockback added before growth. Melee: 18.
@export var kb_add := 18.0
## Set knockback: p is fixed to this and d becomes the set value. Melee: 10.
@export var set_kb_percent := 10.0
## Knockback cap. Melee: 2500 (launch speed 75 units/frame).
@export var knockback_cap := 2500.0
## Highest damage percent. Melee: 999.
@export var max_percent := 999.0

@export_group("Launch")
## Launch speed in units/frame = knockback * this. Melee: 0.03.
@export var launch_speed := 0.03
## Launch speed lost per frame, along the launch direction. Melee: 0.051.
@export var launch_decay := 0.051
## Knockback at or above this tumbles (can tech, lands in knockdown). Melee: 80.
@export var tumble_threshold := 80.0
## Landing during non-tumble hitstun: above this launch speed the hitstun ends
## in normal landing lag; at or below it the hitstun carries on on the ground.
## Melee: 0.5 units/frame.
@export var hitstun_land_speed := 0.5

@export_group("Hitstun")
## Hitstun frames = floor(knockback * this). Melee: 0.4.
@export var hitstun_mult := 0.4

@export_group("Sakurai angle (361)")
## Grounded target with knockback below this: launched at sakurai_ground_low_angle. Melee: 32.
@export var sakurai_low_kb := 32.0
## Grounded target with knockback at or above this: sakurai_ground_high_angle;
## linear in between. Melee: 32.1.
@export var sakurai_high_kb := 32.1
## Melee: 0 (along the ground).
@export var sakurai_ground_low_angle := 0.0
## Melee: 44.
@export var sakurai_ground_high_angle := 44.0
## Airborne target. Melee: 45.
@export var sakurai_air_angle := 45.0

@export_group("Hitlag")
## Hitlag frames = floor(floor(damage / hitlag_damage_div + hitlag_add) * electric).
## Melee: 3.
@export var hitlag_damage_div := 3.0
## Melee: 3.
@export var hitlag_add := 3.0
## Most hitlag frames a hit can cause. Melee: 20.
@export var hitlag_max := 20

@export_group("DI")
## Largest launch-angle change from DI, with the stick fully perpendicular to
## the launch. Change = perp^2 * this. Melee: about 18 degrees.
@export var di_max_angle := 18.0

@export_group("KO and respawn")
## Frames between crossing a blast line and coming back at the spawn point.
## Placeholder: Melee's KO-to-respawn-platform time isn't on SmashWiki; about
## a second reads well in a single room.
@export var respawn_delay := 60
## Invincible frames after a respawn. Melee: 120 after leaving the respawn
## platform (SmashWiki: Revival platform). There is no platform here: the
## fighter drops in and the frames start right away.
@export var respawn_invincible_frames := 120

@export_group("Bounce")
## A tumbling fighter whose launch velocity drives it into the floor, a wall or
## a ceiling at least this fast (units/frame, the part pointing into the
## surface) bounces off instead of stopping (and, on the floor, instead of a
## missed-tech knockdown). A tech in the window still wins. Placeholder: no
## Melee number is published; same as hitstun_land_speed.
@export var bounce_min_speed := 0.5
## Floor bounce: the vertical launch is reflected and multiplied by this; the
## horizontal part is kept. Melee: cuts only the vertical part, by 20% (SmashWiki: Knockback).
@export var ground_bounce_mult := 0.8
## Wall and ceiling bounce: the launch part into the surface is reflected and
## the whole launch multiplied by this. Melee: 20% off the total (SmashWiki:
## Knockback). Phase 3 wall splats take over above their own threshold.
@export var surface_bounce_mult := 0.8

@export_group("Body hits (launched fighters)")
## A hit with at least this much knockback turns its target into a projectile
## for the rest of that launch: its body hits the fighters it flies into (same
## team included), crediting the fighter that launched it. Default = Melee's
## tumble threshold (80), so tumbling launches hit and weaker ones don't.
## Invented (no Melee equivalent).
@export var body_hit_min_kb := 80.0
## The launched body only hits while its launch speed is at least this
## (units/frame); once the launch decays below it, it's harmless. Invented.
@export var body_hit_min_speed := 1.5
## Body hit damage = launch speed * this, clamped to body_hit_damage_min..max.
## Invented: a launch at 5 units/frame (a grunt fsmashed near its KO percent)
## deals 10%.
@export var body_hit_damage_per_speed := 2.0
@export var body_hit_damage_min := 3.0
@export var body_hit_damage_max := 15.0
## Body hit knockback: the Melee formula with the damage above, this growth,
## and base knockback = launch speed * body_hit_base_per_speed. Invented: a
## body at 3.5 units/frame or more tumbles a fresh grunt (so launches chain);
## at 2.4 (the slowest tumbling launch) it doesn't.
@export var body_hit_growth := 70.0
@export var body_hit_base_per_speed := 20.0
## Launch angle of a body hit (Melee degrees), sent along the body's
## horizontal travel. Invented.
@export_range(0, 360) var body_hit_angle := 40
## The launched body keeps this fraction of its launch velocity after a body
## hit (it slows down as it plows through). Bouncing off a shield also
## reflects its horizontal part. Invented.
@export var body_hit_keep := 0.7
## Chain limit: a fighter can take this many body hits, then it's immune to
## body hits (launched fighters pass through it) for body_hit_cooldown frames.
## The count resets after body_hit_cooldown frames without a body hit.
## Playtest 5: crowds bounced off each other for too long.
@export var body_hit_chain_max := 3
@export var body_hit_cooldown := 120

@export_group("Side barriers (runs)")
## A fighter in hitstun or tumble reaching a closed side barrier at least this
## fast (units/frame, launch speed into the barrier) is KO'd through it.
## Invented: 4.0 is about a 133-knockback launch (a strong smash at mid %).
@export var barrier_ko_speed := 4.0
## ...or at this damage % or more (after the zap's damage), at any speed.
@export var barrier_ko_percent := 130.0
## Otherwise the barrier zaps: this much damage...
@export var barrier_damage := 4.0
## ...this many frames of hitlag (the zap freeze)...
@export var barrier_hitlag := 8
## ...and the launch bounces back off it, times this (keeps the hitstun).
@export var barrier_bounce_mult := 0.7
## Slower than this into the barrier (units/frame), a fighter in hitstun is
## only blocked, not zapped: jabs and drift against the wall don't zap
## (a jab knock arrives at ~0.5-0.7, a real launch at ~1+).
@export var barrier_zap_min_speed := 0.8
## After a zap, the barrier only blocks this fighter for this many frames,
## so a pinned fighter can't be zap-locked.
@export var barrier_rezap_frames := 45

@export_group("Meteor cancel")
## Melee meteor smash range (Melee angles, 270 = straight down). A fighter hit
## in the air by a hitbox in this range can meteor cancel. Diagonal spikes
## outside it can't (SmashWiki "Meteor smash").
@export var meteor_angle_min := 260
@export var meteor_angle_max := 280
## The cancel works from this many frames after hitlag ends (Melee 8):
## jump (needs a double jump left) or up special stops the downward launch.
@export var meteor_cancel_delay := 8
## Every jump press during a meteor launch locks jump cancels for this many
## frames; up special presses lock up special cancels separately (Melee 40).
## Pressing early fails the cancel.
@export var meteor_cancel_lockout := 40

@export_group("Grabs")
## A fighter in hitstun or tumble can be grabbed out of the air (regrab a
## thrown or bounced enemy before it lands), once per airtime. A normal
## jumping fighter still can't be grabbed.
@export var air_grab_in_hitstun := true

@export_group("Wall splat")
## Off = plain Melee walls: a tumbling launch only bounces (or wall techs),
## never sticks, deals bonus damage or KOs. Runs turn this off
## (combat/run_combat_rules.tres, playtest); the training room keeps it.
@export var wall_splats := true
## A tumbling fighter hitting a wall at least this fast (units/frame, the part
## of the launch pointing into the wall) splats instead of bouncing. Below it
## the Melee bounce (surface_bounce_mult) applies. Invented: well above a
## 100-knockback launch (3.0 units/frame) so ordinary bounces stay Melee.
@export var wall_splat_min_speed := 3.5
## Frames a splatted fighter sticks to the wall before the KO or the drop.
## Invented.
@export var wall_splat_frames := 30
## Bonus damage on a splat = wall speed * this, up to wall_splat_damage_max.
## Invented: a 4 units/frame splat deals 6%.
@export var wall_splat_damage_per_speed := 1.5
@export var wall_splat_damage_max := 15.0
## A splat that doesn't KO drops off the wall in tumble with this much
## hitstun (then lands in a knockdown unless it techs). Invented.
@export var wall_splat_drop_stun := 20
## Horizontal push off the wall when the splat ends (units/frame). Invented.
@export var wall_splat_drop_push := 0.4

@export_group("Ledge finisher")
## A down throw at a ledge (enemy at or past its FighterStats.ledge_finish_percent)
## spikes it off. The grabber's feet must be within this many meters of the
## ledge corner (same height), and the drop below the ledge must be clear of
## solid ground down to the bottom blast line.
@export var ledge_finish_reach := 2.4
## The grabber's finisher throw (its throw_release_frame is the spike). Null =
## traps/trap_throw.tres, the same throw as the trap finisher.
@export var ledge_finisher: MoveData
## On release the victim is put this far past the ledge corner (meters),
## level with the floor, then spiked straight down.
@export var ledge_finish_out := 0.7
## Percent the spiked victim takes.
@export var ledge_finish_damage := 12.0
## Spike knockback (Melee units; straight down). Invented: fast enough to
## leave the screen in about a quarter second.
@export var ledge_finish_knockback := 160.0
## Freeze on the spike before it drops (hitlag frames).
@export var ledge_finish_hitlag := 6
## The KO comes when the victim is this many meters under the ledge, or
## ledge_finish_ko_frames after the spike, whichever is first (guaranteed).
@export var ledge_finish_drop := 4.0
@export var ledge_finish_ko_frames := 40
