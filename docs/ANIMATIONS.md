# Jet-Jax Animations

The animation checklist for the first fighter, generated from the move data in
`combat/moves/brawler/` and the timings in `fighter/brawler_stats.tres` on
2026-12-04. If frame data changes, regenerate this list before animating the
changed moves.

## Rules for every animation

- **Blender at 60 fps.** Animation frame 1 = move frame 1 (the frame the button
  was pressed). One Blender frame = one game frame.
- **Action names = the names in this list**, exactly. Attack names match the
  moveset slots and most others match fighter states. A few split one state
  into several animations (`jump` and `fall` are both the airborne state;
  `hurt_light` and `hurt_heavy` are both hitstun). The Blender pipeline work
  in Phase 3 maps those.
- **Hit poses land on the hit frames.** The limb doing the hitting should be
  extended on the first hit frame and stay out through the last one. Startup
  is the wind-up; everything after the hit is recovery.
- **The game moves the character, not the animation.** Keep the root at the
  origin: no root motion. Dashes, lunges and rolls travel in code; animate
  them in place.
- **Facing +X**, feet at the origin, 1.6 m tall.
- **Loops** must start and end on the same pose.
- **Hands are swapped meshes** (see `docs/STYLE.md`): key the hand pose as part
  of the action.
- **Jetpack flavor:** jet flames are effects added in code. Pose the body so a
  flame makes sense (leaning into the dash, tanks angled during the up special),
  and mark the frames where you want flames in the notes column of your own copy.
- **Blockout first:** 3–5 key poses per action, stepped interpolation. Polish
  only after the move feels right in the game.

## Counts

| Group | Actions | Unique to animate |
|---|---|---|
| Movement | 15 | 14 |
| Shield and dodges | 9 | 8 |
| Ledge | 5 | 5 |
| Getting hit and recovering | 16 | 12 |
| Attacks, grabs, throws, specials | 38 | 33 |
| **Total** | **83** | **72** |

"Unique" counts pose variants (angled tilts and smashes) and shared actions
once. That's more than the 40–60 estimated earlier, because the moveset
turned out bigger (three-hit jab, angled tilts and smashes, two versions of
most specials); the **Blockout first**
list at the end is the 30 to do first so crowd fights can be playtested.

## Movement

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `idle` | Standing, ready to fight | loop | |
| `walk` | Walk | loop | suggested: 1 step per 30 frames at full speed |
| `dash` | Initial dash burst | 13 | can turn around on any frame (dash dance), so keep it readable from frame 1 |
| `run` | Run | loop | suggested: 1 stride per 20 frames |
| `run_brake` | Stop from a run | 18 | |
| `run_turn` | Skid, turn around | 20 | flips direction around 10 |
| `jumpsquat` | Crouch before leaving the ground | 4 | |
| `jump` | Rising from the ground (full and short hop) | 20, hold last pose | |
| `double_jump` | Jet burst in the air | 20, hold last pose | jet flame burst on 1 |
| `fall` | Falling | loop | |
| `fastfall` | Falling faster | loop or hold | can be a variant of `fall` |
| `landing` | Normal landing | 4 | |
| `landing_heavy` | Landing from helpless fall or wavedash | 10 | |
| `airdodge` | Thruster dash in any direction | 40 | intangible 4–29; moves until 30 |
| `helpless` | Out of control after up special or side special | loop | |

## Shield and dodges

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `shield` | Holding shield | loop | shield bubble is an effect; animate a guard pose |
| `shield_release` | Dropping shield | 15 | |
| `shield_stun` | Shield gets hit | 1–20 pose | short recoil pose, length set by the hit |
| `shield_break` | Shield shatters, popped upward | until landing | flows into `dizzy` |
| `dizzy` | Stunned after shield break | loop | |
| `spot_dodge` | Dodge in place | 27 | intangible 2–15 |
| `roll_forward` | Roll forward | 32 | intangible 4–19; moves 1–24 |
| `roll_back` | Roll backward | 32 | intangible 4–19; moves 1–24 |
| `getup_roll` | Roll up from lying down | 35 | shares a lot with `roll_forward` |

## Ledge

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `ledge_catch` | Grabbing the ledge | 7 | |
| `ledge_hang` | Hanging | loop | |
| `ledge_getup` | Climbing up | 30 | at ledge height by 15, on stage by 30 |
| `ledge_roll` | Rolling onto the stage | 40 | at ledge height by 20 |
| `ledge_jump` | Jumping from the ledge | 20, hold last pose | jet burst on 1 |

## Getting hit and recovering

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `hurt_light` | Small hit, stays standing or flinches in the air | 1–20 pose | length set by the hit |
| `hurt_heavy` | Big hit, launched | 1–20 pose | flows into `tumble` |
| `tumble` | Spinning after a strong launch | loop | |
| `hitstun_ground` | Hit while on the ground, pushed back | 1–20 pose | can share `hurt_light` |
| `knockdown` | Hitting the ground without teching (bounce) | 26 | |
| `lying` | Lying on the ground | loop | up to 120 |
| `getup` | Standing up | 30 | intangible 1–23 |
| `tech_in_place` | Tech on landing, no movement | 26 | intangible 1–20 |
| `tech_roll` | Tech on landing, rolling | 40 | intangible 1–20; can share `roll_forward` |
| `wall_tech` | Tech off a wall | 31 | intangible 1–14 |
| `ceiling_tech` | Tech off a ceiling | 26 | intangible 1–17 |
| `wall_splat` | Stuck against the wall after a hard launch | 30 + hitlag | can share `hurt_heavy` |
| `grabbed` | Being held | loop | |
| `thrown` | Being thrown | pose | the thrower's animation sets the timing |
| `grab_release` | Breaking free | 30 | can share `knockdown` |
| `grab_hold` | Holding someone | loop | |

## Attacks, grabs, throws, specials

### Jabs

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `jab_1` | Jab 1: quick punch | 21 | startup 1–2; hit 3–5; next jab from 9 |
| `jab_2` | Jab 2: second punch | 19 | startup 1–3; hit 4–6; next jab from 8 |
| `jab_3` | Jab 3: knee strike finisher | 31 | startup 1–4; hit 5–11; next jab from 12 |
| `jab_rapid` | Rapid kicks (loops while attack is mashed) | 8 | startup 1–3; hit 4–5; loops |

### Tilts and dash attack

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `ftilt` | Forward kick, straight | 29 | startup 1–8; hit 9–11 |
| `ftilt_up` | Forward kick, angled up (pose variant of ftilt) | 29 | startup 1–8; hit 9–11 |
| `ftilt_down` | Forward kick, angled down (pose variant of ftilt) | 29 | startup 1–8; hit 9–11 |
| `utilt` | Rising axe kick | 39 | startup 1–16; hit 17–21; can act from 38 |
| `dtilt` | Low sweep kick | 35 | startup 1–9; hit 10–15; can act from 35 |
| `dash_attack` | Running lunge | 39 | startup 1–6; hit 7–16; can act from 38 |

### Smashes

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `fsmash` | Forward elbow smash, straight | 64 | startup 1–17; charge holds on 10; hit 18–21; can act from 60 |
| `fsmash_up` | Forward elbow smash, angled up (pose variant of fsmash) | 64 | startup 1–17; charge holds on 10; hit 18–21; can act from 60 |
| `fsmash_down` | Forward elbow smash, angled down (pose variant of fsmash) | 64 | startup 1–17; charge holds on 10; hit 18–21; can act from 60 |
| `usmash` | Two-hit up kick (front, then back) | 54 | charge holds on 8; hit 21–22, 27–28; can act from 40 |
| `dsmash` | Down kicks (front, then back) | 49 | charge holds on 14; hit 19–22, 29–32; can act from 45 |

### Aerials

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `nair` | Two-hit neutral kick | 44 | hit 7–12, 20–29; landing lag 7 |
| `fair` | Forward knee (strong early hit, weak late) | 39 | startup 1–13; strong hit 14–16, weak hit 17–30; can act from 36; landing lag 9 |
| `bair` | Backhand | 35 | startup 1–9; hit 10–17; can act from 29; landing lag 9 |
| `uair` | Flipping up kick | 33 | startup 1–5; hit 6–13; can act from 30; landing lag 7 |
| `dair` | Down stomp (spikes) | 44 | startup 1–15; hit 16–20; can act from 38; landing lag 12 |

### Grabs and throws

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `grab` | Standing grab | 30 | grab reaches 7–8 |
| `dash_grab` | Running grab | 40 | grab reaches 11–12 |
| `pummel` | Pummel while holding | 24 | startup 1–4; hit 5 |
| `fthrow` | Forward throw | 39 | victim released on 18; intangible 1–8 |
| `bthrow` | Back throw | 49 | victim released on 20; intangible 1–8 |
| `uthrow` | Up throw | 43 | victim released on 15; intangible 1–8 |
| `dthrow` | Down throw (slows down on heavy victims) | 39 | victim released on 20; intangible 1–8 |

### Specials

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `special_neutral` | Neutral special: big wind-up punch | 99 | startup 1–51; hit 52–56 |
| `special_neutral_air` | Neutral special in the air (same as special_neutral, legs tucked) | 99 | startup 1–51; hit 52–56; landing lag 20 |
| `special_side` | Side special: lunging uppercut | 79 | startup 1–14; hit 15–33 |
| `special_side_air` | Side special in the air: downward meteor lunge | 79 | startup 1–17; hit 18–33; landing lag 20; ends in helpless fall |
| `special_side_hit` | Side special connects (uppercut follow-through) | 24 |  |
| `special_side_hit_air` | Side special connects in the air | 44 | ends in helpless fall |
| `special_down` | Down special: flaming dash kick | 69 | startup 1–13; hit 14–32 |
| `special_down_air` | Down special in the air: diagonal-down kick | 58 | startup 1–14; hit 15–29; landing plays `special_down_land` |
| `special_down_land` | Down special air version hits the ground | 45 | startup 1–0; hit 1–2 |
| `special_up` | Up special: charge in place, then dash in any direction, then helpless | 92 | burning charge hits 20–32; dash 43–72 (fly in the stick's direction); ends in helpless fall |

### Other attacks

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `getup_attack` | Getup attack from lying (hits both sides) | 49 | hit 19–20, 28–29; intangible 1–29 |

## Blockout first

The 30 actions to block out first, so crowd fights in Phase 3 can be
playtested with the model instead of the capsule. Everything else can stay on
a placeholder pose until later.

1. `idle`, `walk`, `dash`, `run`, `run_turn`
2. `jumpsquat`, `jump`, `double_jump`, `fall`, `landing`
3. `airdodge`, `helpless`
4. `shield`, `spot_dodge`, `roll_forward`
5. `hurt_light`, `hurt_heavy`, `tumble`, `knockdown`, `getup`
6. `jab_1`, `jab_2`, `ftilt`, `dash_attack`, `fsmash`
7. `nair`, `fair`
8. `grab`, `grab_hold`, `fthrow`

## Enemies

The enforcers (`assets/blender/grunt.blend`, `elite.blend`) share Jax's bone
names and reuse every non-attack action above (movement, defence, getting
hit, grab_hold). Their attacks are named by move id, from
`combat/moves/grunt/` and `combat/moves/elite/`. One grunt model plays the
baton grunt, the grabber and the rusher.

### Grunt (Unit 01)

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `baton_jab` | Baton thrust (jab) | 27 | hit 7–9 |
| `baton_swing` | Overhead baton swing (ftilt) | 40 | hit 13–16 |
| `baton_air` | Air baton swing (fair) | 38 | hit 9–14 |
| `rush_lunge` | Rusher's running lunge (dash attack) | 42 | hit 4–15 |
| `rush_spin` | Rusher's spinning air attack (nair) | 30 | hit 4–10 |
| `grunt_grab` | Grab | 32 | grab reaches 8–9 |
| `grunt_dash_grab` | Running grab | 40 | grab reaches 10–11 |
| `grunt_pummel` | Pummel | 20 | hit 5 |
| `grunt_fthrow` | Forward throw | 32 | victim released on 14 |
| `grunt_bthrow` | Back throw | 36 | victim released on 16 |
| `grunt_uthrow` | Up throw | 34 | victim released on 14 |
| `grunt_dthrow` | Down throw | 30 | victim released on 15 |

### Elite (Unit 09)

| Action name | What it is | Frames | Key frames |
|---|---|---|---|
| `shield_bash` | Riot shield shove (jab) | 36 | hit 6–12 |
| `power_overhead` | Power baton overhead slam (fsmash) | 66 | hit 26–29 |
| `power_sweep` | Low power baton sweep (dtilt) | 44 | hit 15–19 |
| `elite_grab` | Grab | 38 | grab reaches 10–11 |
| `elite_pummel` | Pummel | 24 | hit 6 |
| `elite_fthrow` | Forward throw | 40 | victim released on 18 |
| `elite_bthrow` | Back throw | 46 | victim released on 20 |
| `elite_uthrow` | Up throw | 42 | victim released on 18 |
| `elite_dthrow` | Down throw | 40 | victim released on 18 |
