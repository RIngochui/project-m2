class_name EnemyArchetype
extends Resource
## One enemy type as data: its body (stats, moveset, placeholder look) and how
## its AI behaves. EnemyInput reads every behaviour number here, so a new
## enemy type is a new .tres, not code.
##
## Distances are Melee units (0.1 m) measured horizontally between the enemy's
## feet and its target's feet. Timings are frames (60 per second). Chances are
## 0..1 and are rolled on the room's seeded RandomNumberGenerator.

@export_group("Identity")
## Name in the HUD and in node names.
@export var display_name := "Grunt"
## Attack tokens this enemy takes while attacking (AttackDirector.max_tokens
## is shared by the room). Elites count double.
@export var token_cost := 1
## Fighter.team: enemies on the same team never hit or grab each other.
@export var team := 1

@export_group("Body")
## Movement, weight, shield and hurtboxes (scaled to `height`).
@export var stats: FighterStats
## The moves EnemyMoveChoice slots refer to.
@export var moveset: Moveset
## Placeholder capsule height in meters (the hurtboxes in `stats` match it).
@export var height := 1.4
## Placeholder body colour (state colours still tint it, like the player's).
@export var body_color := Color(0.86, 0.85, 0.84)
## The Blender model (an imported .glb) played by a FighterVisual instead of
## the capsule. Empty = keep the coloured capsule. Visual only.
@export var model_scene: PackedScene
## Visor and telegraph colour.
@export var accent_color := Color(0.88, 0.54, 0.18)
## Colour of the wind-up glow shown during an attack's startup (visual only).
@export var windup_color := Color(1.0, 0.98, 0.48)

@export_group("Perception")
## Frames between the target doing something and the AI reacting: the AI sees
## the target as it was this many frames ago (shield reactions, spacing,
## whether it is in range). Higher = slower, more exploitable.
@export var reaction_frames := 18
## Frames between "thinks" (new spacing distance, side switch, taunt and
## aggression rolls), picked at random in this range.
@export var think_min := 20
@export var think_max := 45

@export_group("Spacing")
## Distance kept from the target while waiting for an attack token, picked at
## random in this range on every think.
@export var wait_distance_min := 30.0
@export var wait_distance_max := 50.0
## Close enough to the spot it wants to stop moving.
@export var spacing_tolerance := 4.0
## Further than this from where it wants to be: dash and run instead of walk.
@export var run_distance := 35.0
## Stick x used to walk (walk speed = this * walk_max).
@export var walk_stick := 0.6
## Waiting enemies keep at least this far from each other's spots (units).
@export var crowd_gap := 10.0
## Off: never walks away from the target (it would turn its back); it holds
## its ground instead. The riot-shield elite keeps facing the player.
@export var retreats := true
## Chance per think to cross over to the target's other side (with a hop).
@export var side_switch_chance := 0.1
## Chance per think to taunt: stand still facing the target.
@export var taunt_chance := 0.12
@export var taunt_frames := 45

@export_group("Aggression")
## Chance per think, while waiting and off cooldown, to ask for an attack token.
@export var aggression := 0.5
## Frames after an attack (or after being hit) before asking again, random in range.
@export var token_cooldown_min := 40
@export var token_cooldown_max := 90
## Frames to get in range after getting a token before giving it back.
@export var approach_timeout := 120

@export_group("Defence")
## A target attack seen within this distance is a threat worth reacting to.
@export var threat_range := 30.0
## Chance to shield a seen threat (rolled once per target attack).
@export var shield_chance := 0.3
## Chance to spot dodge it instead.
@export var spot_dodge_chance := 0.0
## Frames the shield is held for a threat, random in range.
@export var shield_frames_min := 14
@export var shield_frames_max := 30
## Chance, after blocking a hit, to shield grab if the target is close and a
## token is free.
@export var shield_grab_chance := 0.0
## Chance to hold survival DI (perpendicular to the launch, toward the stage)
## on a hit, rolled per hit.
@export var di_chance := 0.4
## Chance to tech a tumble landing, rolled per fall.
@export var tech_chance := 0.3
## Chance per frame to press a button while grabbed (mashing out).
@export var mash_chance := 0.25
## Frames lying down or hanging on a ledge before getting up, random in range.
@export var getup_delay_min := 8
@export var getup_delay_max := 40

@export_group("Navigation")
## The target counts as above or below us (chase onto a platform, drop
## down) past this height difference, in units at scale 1.
@export var nav_height := 12.0
## How far a jump (full hop + double jump) can carry the enemy, in units
## (not scaled: jump physics don't grow with the body). Grunts: about 2.6 m
## up on the hop, 2.2 m more on the double jump, ~7 m across.
@export var nav_reach := 55.0
@export var nav_rise := 42.0
## Lowest landing it will jump down to (units below its feet).
@export var nav_drop := 60.0

@export_group("Grabs and throws")
## Most pummels before throwing (random 0..this).
@export var pummels_max := 1
## Throw slot (fthrow, bthrow, uthrow, dthrow) -> relative chance.
@export var throw_weights: Dictionary[StringName, float] = {&"fthrow": 1.0}
## Forward and back throws go toward the nearer stage edge (whichever of the
## two points there). Hook for later: allies and hazards.
@export var throw_toward_edge := false
## Moveset slot tried right after a down throw (a weak follow-up); empty = none.
@export var dthrow_follow_up: StringName = &""

@export_group("Moves")
## The attacks the AI can choose from.
@export var moves: Array[EnemyMoveChoice] = []
