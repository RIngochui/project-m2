class_name Knockback
extends RefCounted
## Melee's hit formulas as pure functions of CombatRules, so tests can check
## them against hand-computed values and CombatWorld / Fighter share them.
##
## Sources (SmashWiki, Melee sections):
## - Knockback: https://www.ssbwiki.com/Knockback
##   KB = ((((p/10 + p*d/20) * 200/(w+100) * 1.4) + 18) * s) + b, p = percent
##   after the hit's damage; set knockback: d = set value, p = 10. Launch
##   speed = KB * 0.03, decaying 0.051 per frame. Cap 2500.
## - Hitstun: https://www.ssbwiki.com/Hitstun  (0.4 frames per unit of KB)
## - Sakurai angle: https://www.ssbwiki.com/Sakurai_angle
## - Hitlag: https://www.ssbwiki.com/Hitlag  floor(floor(d/3 + 3) * e), max 20
## - Shield (stun, pushback): https://www.ssbwiki.com/Shield
## - Shield break stun (400 - p) + 90: https://www.ssbwiki.com/Stun
## - Grab hold 76 + 1.6p, 6 per mash: https://www.ssbwiki.com/Grab
## - Throws use weight 100: https://www.ssbwiki.com/Throw
## - Tech window 20, lockout 40: https://www.ssbwiki.com/Tech
## - DI: https://www.ssbwiki.com/Directional_influence (max ~18 degrees,
##   stick read on the last hitlag frame); perp^2 * 18 from community
##   analysis: https://smashboards.com/threads/the-specifics-of-trajectory-di.437171/


## Knockback units. `percent_after` is the target's percent including this
## hit's damage. `growth` is Melee knockback growth (100 = 1x).
static func knockback(r: CombatRules, percent_after: float, damage: float, weight: float,
		growth: float, base: float, fixed: float) -> float:
	var p := percent_after
	var d := damage
	if fixed > 0.0:
		p = r.set_kb_percent
		d = fixed
	var kb := (p / r.percent_div + p * d / r.damage_div) * r.weight_num / (weight + r.weight_offset)
	kb = (kb * r.kb_mult + r.kb_add) * growth / 100.0 + base
	return minf(kb, r.knockback_cap)


## Shieldstun frames for a hit of `damage` (Melee, fully pressed shield).
static func shield_stun(r: CombatRules, damage: float) -> int:
	return floori((damage * r.shield_stun_mult + r.shield_stun_add) * r.shield_stun_scale)


## Dizzy frames after a shield break at `percent`.
static func shield_break_stun(r: CombatRules, percent: float) -> int:
	return int(maxf(r.shield_break_stun_base - percent, 0.0) + r.shield_break_stun_add)


static func hitstun(r: CombatRules, kb: float) -> int:
	return floori(kb * r.hitstun_mult)


## Hitlag frames for `damage`. `mult` is the electric multiplier (victim only in Melee).
static func hitlag(r: CombatRules, damage: float, mult := 1.0) -> int:
	if damage <= 0.0:
		return 0
	var frames := floori(damage / r.hitlag_damage_div + r.hitlag_add)
	return mini(floori(frames * mult), r.hitlag_max)


## Launch angle in Melee degrees (0 = forward, 90 = up), resolving 361.
static func launch_angle(r: CombatRules, angle: int, kb: float, grounded: bool) -> float:
	if angle != 361:
		return float(angle)
	if not grounded:
		return r.sakurai_air_angle
	if kb < r.sakurai_low_kb:
		return r.sakurai_ground_low_angle
	if kb >= r.sakurai_high_kb:
		return r.sakurai_ground_high_angle
	var t := (kb - r.sakurai_low_kb) / (r.sakurai_high_kb - r.sakurai_low_kb)
	return lerpf(r.sakurai_ground_low_angle, r.sakurai_ground_high_angle, t)


## Melee angle to a world angle in degrees (0 = +x, 90 = up) for an attacker
## facing `dir_x`: the launch goes away from the attacker's front.
static func world_angle(melee_deg: float, dir_x: int) -> float:
	return melee_deg if dir_x >= 0 else 180.0 - melee_deg


## DI: rotates a world launch angle toward the stick by perp^2 * di_max_angle,
## where perp is the stick's distance from the launch line (0..1).
static func apply_di(r: CombatRules, world_deg: float, stick: Vector2) -> float:
	var s := stick.limit_length(1.0)
	var perp := Vector2.from_angle(deg_to_rad(world_deg)).cross(s)
	return world_deg + signf(perp) * perp * perp * r.di_max_angle
