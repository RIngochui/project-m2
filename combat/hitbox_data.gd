class_name HitboxData
extends Resource
## One hitbox of a move: a circle in the gameplay plane, active over a frame
## window of the move.
##
## Units are Melee units (Fighter.UNIT = 0.1 m) measured from the fighter's
## origin, which is at the feet. Frames count from 1 = the frame the move
## starts (the attack press), as in Melee frame data.
##
## Damage and knockback fields are stored now and used once damage percent
## and knockback land (next combat milestone).

## First move frame this hitbox is active on (inclusive).
@export var start := 1
## Last move frame this hitbox is active on (inclusive).
@export var end := 1
## Center relative to the fighter's feet, in units. +x is forward: it is
## mirrored when the fighter faces left. +y is up.
@export var offset := Vector2(8.0, 10.0)
## Radius in units.
@export var radius := 3.0
## Percent dealt on hit.
@export var damage := 1.0
## Launch angle in degrees, Melee convention: 0 = forward, 90 = up,
## 270 = down (spike). 361 = Sakurai angle (stored now, resolved with knockback).
@export_range(0, 361) var angle := 45
## Launch toward the attacker's back instead of its front: for hitboxes
## behind the attacker (back air, the back hit of down smash), so they send
## the way they hit. The angle is mirrored (45 forward = 45 backward).
@export var reverse := false
## Melee "base knockback": knockback added regardless of the target's percent.
@export var base_knockback := 0.0
## Melee "knockback growth" (knockback scaling), in percent: 100 = normal growth.
@export var knockback_growth := 100.0
## Melee "set knockback" (weight-dependent fixed knockback). When above 0 the
## target's percent is ignored and this replaces the damage term. Used by jabs.
@export var fixed_knockback := 0.0
## Extra shield damage on top of `damage` when this hits a shield (Melee "SD").
@export var shield_damage := 0.0
## Hitlag multiplier for the target only (Melee electric = 1.5). 1 = normal.
@export var hitlag_mult := 1.0
## A grab box: catches instead of hitting (grounded targets, or airborne ones
## in hitstun once per airtime: CombatRules.air_grab_in_hitstun; tangible only;
## goes through shields). Damage and knockback fields are ignored.
@export var is_grab := false
## Hit group. Within one use of a move, each group hits a given target at most
## once, however many of its hitboxes touch. Give a later hit of a multi-hit
## move a new group.
@export var group := 0
## Priority, Melee hitbox ID order: when several hitboxes of the move touch a
## target on the same frame, the lowest number is the one that hits.
@export var priority := 0
