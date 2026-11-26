class_name CombatRules
extends Resource
## Game-wide combat constants. Defaults are Melee's published values
## (SmashWiki: Knockback, Hitstun, Hitlag, Sakurai angle, Directional
## influence, Shield). Change these, not the formulas in Knockback.

@export_group("Shield")
## Shield health a hit removes = (hitbox damage + hitbox shield_damage) * this.
## Melee: 0.7 for a fully pressed shield.
@export var shield_damage_mult := 0.7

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
