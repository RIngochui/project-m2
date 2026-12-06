class_name MoveData
extends Resource
## One attack, as data. The fighter's single attack state plays any MoveData
## frame by frame, so adding a move means adding a .tres, not code.
##
## Frames count from 1 = the frame the attack button was pressed, matching
## Melee frame data. The move plays frames 1..total_frames; on frame
## total_frames + 1 the fighter is free (or goes on to end_slot).
##
## Follow-ups (jab 1 -> jab 2 -> jab 3 or rapid loop) are data too: an attack
## press (or hold, if chain_on_hold) inside the chain window starts chain_slot
## from the fighter's moveset on chain_frame, or right away if pressed later.
## A chain window that ends after total_frames gives "idle continuable time"
## (Melee): the fighter is idle, but a press still continues the string.

## Name used in debug readouts and hit records. Name moves by what they do,
## never after a Nintendo move.
@export var id: StringName = &""
## Length of the move in frames.
@export var total_frames := 20
## First frame other actions can interrupt the move (Melee IASA).
## 0 = none: the fighter acts again on total_frames + 1.
@export var iasa := 0
## Landing lag if the fighter lands during this move (aerials).
@export var landing_lag := 4
## Can be started while standing.
@export var usable_on_ground := true
## Can be started in the air.
@export var usable_in_air := false
## Hitboxes, each with its own active window.
@export var hitboxes: Array[HitboxData] = []
## Optional movement windows (lunges). Empty = normal friction or gravity.
@export var motion: Array[MoveMotion] = []
## The fighter is intangible on move frames intangible_start..intangible_end
## (getup attacks, throws). intangible_end 0 = never.
@export var intangible_start := 1
@export var intangible_end := 0

@export_group("Charge, landing, reverse")
## Smash attacks: while attack is held (or attack / grab with a C-stick smash)
## the move waits on this frame, up to CombatRules.smash_charge_frames, and its
## damage grows by up to CombatRules.smash_charge_mult. 0 = can't charge.
@export var charge_frame := 0
## Aerials: landing on frames 1..autocancel_before, or from autocancel_from on,
## autocancels (normal landing lag instead of landing_lag). 0 = no window.
@export var autocancel_before := 0
@export var autocancel_from := 0
## A backward stick on frames 1..reverse_window_end turns the move around
## (once). 0 = can't reverse.
@export var reverse_window_end := 0

@export_group("Travel (up special)")
## On move frame travel_start the stick picks a direction (any angle; neutral
## = straight up) and the fighter flies that way at travel_speed units/frame
## until travel_end. 0 = no travel.
@export var travel_start := 0
@export var travel_end := 0
@export var travel_speed := 0.0
## The fighter can grab a ledge from this move frame on, even while rising. 0 = never.
@export var ledge_grab_from := 0
## After the move ends in the air: helpless (special fall) until landing.
@export var ends_helpless := false
## Landing lag when landing from that helpless fall (also used by helpless_off_edge).
@export var helpless_landing_lag := 10

@export_group("Connect, landing, airtime (side and down specials)")
## Melee search-then-hit moves (the lunging uppercut): when one of this move's
## hitboxes connects (hit or shield), the fighter stops dead and, after
## hitlag, plays this moveset slot from frame 1 instead (its "_air" twin in
## the air). Empty = the move just carries on.
@export var hit_slot: StringName = &""
## Landing during this move plays this moveset slot on the ground (from frame
## 1, as a ground move) instead of plain landing lag: the dive kick's landing,
## with its own hitbox. Empty = normal aerial landing lag (landing_lag).
@export var landing_slot: StringName = &""
## Usable once per airtime: a second use in the same airtime does nothing.
## Landing, grabbing a ledge or getting hit allows it again.
@export var once_per_airtime := false
## A ground move that carries the fighter off an edge leaves it helpless
## (with helpless_landing_lag) instead of free to act (Melee's grounded
## lunging uppercut).
@export var helpless_off_edge := false
## Landing during this aerial move carries on as the ground move in this
## slot from the same frame (no landing lag, hitboxes keep their hit
## tracking), like Melee's specials. Empty = land normally.
@export var land_continue_slot: StringName = &""

@export_group("Throw")
## Throws only: the move frame the held fighter is launched with throw_hit.
@export var throw_release_frame := 0
## Throws only: damage, angle and knockback of the throw itself. Its
## knockback uses CombatRules.throw_weight instead of the victim's weight.
@export var throw_hit: HitboxData
## Melee weight-dependent throws: the release frame and length are multiplied
## by the victim's weight / 100 (rounded up), so heavy victims are thrown slower.
@export var weight_scaled_speed := false

@export_group("Follow-up")
## Moveset slot an attack press inside the chain window chains into.
## Empty = no follow-up.
@export var chain_slot: StringName = &""
## First move frame an attack press counts for the follow-up.
@export var chain_window_start := 2
## Last move frame an attack press counts for the follow-up. Past
## total_frames, the frames after the move are idle continuable time: the
## fighter is idle and free to act, and an attack press continues the string.
@export var chain_window_end := 20
## Earliest frame the follow-up starts. A press before it waits for it.
@export var chain_frame := 2
## Holding attack inside the window counts as well as a new press (rapid loops).
@export var chain_on_hold := false
## Follow-up used instead of chain_slot when the attack toggles counted in
## this jab string (each press and release after the first press; none during
## hitlag or idle continuable time) have reached toggle_chain_count. Melee:
## jab 2 goes to the rapid jab instead of the third hit. Empty = always chain_slot.
@export var toggle_chain_slot: StringName = &""
## Toggles needed for toggle_chain_slot. Melee NTSC Falcon: 4 (the third
## press); PAL: 7.
@export var toggle_chain_count := 4
## Moveset slot played when the move ends without chaining, instead of going
## back to idle (a rapid loop's finisher). Empty = back to idle.
@export var end_slot: StringName = &""
