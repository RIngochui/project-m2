# Art bible

How Project M² looks, and how concept art becomes in-game models. The concept
images live in `assets/concepts/` (ignored by Godot through `.gdignore`).
Concept art stays detailed; models simplify it. When a concept and this file
disagree, this file wins; when two concepts disagree, the turnaround wins.

## Setting and mood

- A rebellious near-future city where a corporate authority suppresses music
  and street culture.
- Punk, hip-hop and graffiti, DIY gear, warm sunsets over grime.
- Inspirations are Jet Set Radio, Sunset Overdrive, UNBEATABLE and Gorillaz.
  Take only the attitude from them: **no names, places, logos or characters**
  from them, and nothing from Nintendo (`CLAUDE.md` rule 8).
- Graffiti and tags are our own made-up marks (the concepts use a generic
  "TAG" scrawl as a placeholder).
- The corporation's emblem is a speaker icon with sound waves (on the riot
  shield). It is our own symbol.

## In-game target

Late-90s / early-2000s console-era low poly.

| | Budget |
|---|---|
| Character | 1,500–4,000 triangles |
| Prop, weapon, trap | a few hundred triangles each |
| Textures | 128–256 px, mostly flat color areas |
| Rig | 20–30 bones, no face rig |
| Effects | built in Godot from simple faceted shapes, never modeled in Blender |

- **Flat colors, not painted texture.** The concepts have grunge, noise,
  quilting and rust; drop it. Use a few flat color blocks per material.
  Mark a big feature with geometry or one color block, never with a painted
  detail.
- **Faceted shapes.** Visible flat facets are the look (see the hands sheet
  and the effects sheet). Don't smooth-shade characters.

## Shading and rendering

- Toon shading: 2–3 light bands, hard edges.
- **Shadows shift cool:** shadow tones move toward blue/purple instead of
  just getting darker, which matches the warm-sunset lighting.
- Rim light on characters so they pop off the background.
- Black or near-black outlines on characters, props and traps (the concepts
  all have them). Outline width stays constant on screen.

## Readability

- **Saturated characters on muted backgrounds.** Rooms use desaturated,
  grimy colors; only characters, hazards and effects get full saturation.
- **Silhouettes must differ** between the player, a grunt and an elite:

| | Silhouette hook |
|---|---|
| Jet-Jax | round helmet, two jetpack capsules sticking up behind the shoulders, puffy torso |
| Light grunt | boxy faceted helmet with an antenna, slim limbs, big head, small and light |
| Heavy elite | broad armored shoulders, bulky legs, the rectangular riot shield |

- **Color coding:** the player is cool (navy, olive, cyan). Enemies are
  corporate (white plus orange, and dark red for elites). Hazards use
  yellow/orange hazard stripes.

## Palette

These are approximate, sampled from the concepts and judged by eye; set the
final values in Blender. Shadow tones come from the shader, not the texture.

| Use | Color |
|---|---|
| Jax jacket (navy) | `#283D5C` |
| Jax gloves (dark navy) | `#1F2D46` |
| Jax visor (near-black blue) | `#0E1327` |
| Jax helmet camo | navy `#2F4A7A` and dark teal-green `#3A5A50` |
| Jax pants (olive) | `#4A5A40` |
| Jax boots (brown) | `#5A4B38` |
| Jetpack shell (blue-grey steel) | `#6F8590` |
| Jetpack lights and thruster glow (cyan) | `#3FE6F0`, core `#C3FBFA` |
| Enforcer armor (white) | `#DBDAD6` |
| Grunt suit and visor (orange) | `#E08A2E` |
| Respirator, shield (steel grey) | `#A7A49A`, `#94999B` |
| Enforcer gloves and boots (dark grey) | `#4A4844` |
| Elite armor (dark red) | `#772927` |
| Elite belts (warm grey) | `#5D554B` |
| Stun baton glow (yellow) | `#FEF97B` |
| Power baton head (red glow) | `#FA5E58` |
| Hit spark | `#FBF6D6` and yellow |
| Smoke (grey-blue) | `#4B5A66` |
| Dust (tan) | `#C2B292` |

## Model conventions

- Scale in meters. Feet at the origin, facing **+X**.
- Props (weapons, shields) are separate meshes attached to the hand bone, so
  they can be swapped.
- Trap moving parts (fan blades, the compactor lid) are separate pieces so
  Godot can animate them.
- Animations are visual only and get their timing from the move data
  (`CLAUDE.md` rule 5). Animation names and export settings belong to the
  `blender-pipeline` agent's convention.

## Jet-Jax (player)

Concepts: `jax/Jax 1.jpg` (3/4 views) and `jax/Jax 2.jpg` (front, side and
back turnaround; this is the one to model from).

- **Height 1.6 m.** Stocky, slightly heroic proportions with a big helmet.
- **Helmet:** full-face and rounded, with a camo pattern in navy and dark
  teal-green blocks (3–4 flat patches, not a texture), a grey rim and a round
  disc on each side.
  - The **opaque visor** is near-black with one white highlight. The face is
    never shown.
  - A possible future idea: simple icons on the visor for reactions. Leave
    the visor as one material slot so it can be swapped.
- **Jacket:** a puffy navy jacket with a high collar, a center zipper, and
  ribbed cuffs and hem.
  - Show the puffiness with a lumpy silhouette on the edges and the collar,
    not with painted quilting.
  - Dark olive backpack straps over the shoulders.
- **Gloves:** dark navy with a thick cuff (see Hands).
- **Pants:** olive cargo pants with thigh pockets. Knee patches are optional,
  as one color block.
- **Boots:** chunky brown work boots.
- **Jetpack:**
  - Two upright blue-grey capsules with cone tops and nozzle bottoms, joined
    by a central plate with vents.
  - Cyan light bands (two per capsule) and a cyan diagonal line on each side
    panel. Make the cyan parts an emissive material.
  - Flames are an effect in Godot (see Effects), not part of the model.
  - Drop the rust and scratches.

## Enforcers (enemies)

Corporate enforcers in white and orange. No jetpacks.

### Grunt types

Concept: `grunts/grunts 3.jpg` (lineup), with a turnaround each. All three
are 1.4 m on the same rig and share the grunt's poses
(`tools/blender/make_enforcers.py`).

- **Baton grunt** (`grunts/baton grunt.jpg`, model `grunt.glb`): rounded white
  helmet with an orange visor band, dark chin seal and ear discs, white chest
  and ab plates, shoulder pads and a white backpack, stun baton. The new
  turnaround replaces the respirator and antenna below.
- **Rusher** (`grunts/rusher grunt.jpg`, `rusher.glb`): leaner; red center
  stripe and red visor, dark collar with red lights, white forearm guards, a
  holster on the right thigh, red knee pads, dark shin bands. No weapon.
- **Grabber** (`grunts/grabber grunt.jpg`, `grabber.glb`): grey armor (chest,
  back, stacked pauldrons), grey helmet with a big gold visor, huge segmented
  grey gauntlets. No weapon.
- **Shield sentry** (in the lineup) is the elite below: same role, the
  existing elite model stays.

### Light grunt (Unit 01, first model)

Concepts: `grunts/grunt 1.jpg` (turnaround; model from this one) and
`grunts/grunts.jpg` (pose, scale and baton).

- **Height about 1.4 m.** Small and light: a big boxy faceted white helmet on a slimmer body. It
  should read as easy to KO.
- **Helmet:**
  - One horizontal orange **slit visor**, deliberately unlike Jax's round,
    full visor.
  - A grey respirator jaw with a small dot pattern.
  - An ear module with an **antenna** on the grunt's left side.
- **Body:** a white chest plate and shoulder pads over an orange jumpsuit. A
  dark belt with a white buckle. Dark grey gloves and boots.
- **Weapon:** the light stun baton (see Weapons).

### Heavy elite (Unit 09)

Concepts: `grunts/grunt 2.jpg` (turnaround; model from this one) and
`grunts/grunts.jpg` (pose, scale, riot shield and baton).

- **Height about 2.0 m.** Much bigger and bulkier than the grunt.
- **Body:** dark red armor plates (chest, back, shoulders, forearms, thighs
  and shins) over a white suit with orange bands and grey straps.
- **Helmet:** white with a dark red center stripe, a dark slit visor and the
  same grey respirator.
  - `grunts.jpg` gives it the grunt's helmet (orange visor and antenna).
    Follow the turnaround, so the elite has a different head from the grunt.
- **Weapons:** the riot shield in its front hand and the power baton in the
  other.

## Weapons and props

Concept: `grunts/grunt weapons.jpg`. Each one is a separate mesh attached to
the hand bone.

- **Light stun baton (grunt):**
  - A white tonfa-style baton with a side handle and orange stripes.
  - The striking end is a yellow emissive glow.
  - The pixel flames in the concept become a Godot effect.
  - `grunts.jpg` shows a plain stick. Follow the weapons sheet.
- **Heavy power baton (elite):** a dark ribbed grip, a steel collar and a
  faceted red emissive head.
- **Heavy riot shield (elite):**
  - A tall grey rectangle with rounded corners, a dark rim and a viewing
    slot.
  - The corporate speaker emblem is on the front.
  - The back has a grip handle and two arm straps.
  - It's a flat slab of a few hundred triangles.

## Hands

Concept: `misc/hands.jpg` (navy, so these are Jax's gloves; enforcer hands use
the same shapes in dark grey).

- Six poses:
  1. fist, front view;
  2. fist, side view;
  3. open hand, fingers spread;
  4. flat hand, chop;
  5. grab or claw;
  6. grip around a bar, for props.
- Faceted, blocky fingers with a thick cuff.
- To stay inside 20–30 bones, the suggestion is to model each pose as its own
  small hand mesh and swap them on the hand bone, rather than rigging every
  finger. Use a fist for attacks, the open hand for idle, the claw for grabs
  and the grip when holding a prop. If a cheap 2–3-bone mitten rig covers
  enough poses, that's fine too.

## Traps

Concept: `misc/traps.jpg`, idle on the left and active on the right. Each trap
gets yellow/orange hazard stripes and graffiti tags, so it reads as a hazard
and as part of the street.

- **Electrified fence:**
  - Chain-link on a concrete road barrier with yellow, orange and grey
    hazard stripes.
  - When active, cyan and yellow zigzag electricity runs over the mesh. The
    electricity is a Godot effect; the fence is static.
- **Vent fan:**
  - A square wall housing in orange and white, with a six-blade fan.
  - When active, the blades spin and blurred, faceted grey gust shapes and
    debris blow out.
  - **Blades are a separate piece.** The gusts are an effect.
- **Trash compactor:**
  - A green dumpster with a hazard-stripe band and metal teeth inside the
    lid and the rim.
  - When active, the lid slams shut with a dust and debris burst.
  - **The lid is a separate piece.** The burst is an effect.

## Effects

Concept: `misc/effects.jpg`. Every effect is built in Godot from simple
faceted, low-poly shapes with flat or emissive colors. No textures, no
particles that look like smooth smoke.

| Effect | Stages | Used for |
|---|---|---|
| Cyan jetpack thruster flame | idle flicker, mild thrust, heavy thrust, full boost (teardrop gets longer) | standing, jumps, the up special charge and dash. Built: `fighter/jet_flames.gd` lights it during every special (thrust, then full boost with grey-blue puffs while the special moves fast) |
| White-and-yellow hit spark | impact star, expansion, bloom, dissipating shards | every hit; scale with damage |
| KO explosion | faceted yellow dome flash, bloom, cyan-white streak, debris | blast-zone KO; replaces the current placeholder in `combat/ko_effect.gd` |
| Grey-blue smoke puff | formation, expansion, dissipation | landings, shield break, trap hits |
| Tan dust cloud | kick, cloud, peak, trail fade | ground slide (down special), dash, wavedash |
| Pale-yellow jump burst | upward arrows, expansion, dissipation | jumps from the ground, double jump |

Effects are visual only: they may animate in `_process`, but whether one
spawns is decided by gameplay in physics, and they never feed back into
gameplay.

## Arenas and barriers

Concepts: `arenas/rooftops.jpg`, `arenas/dock.jpg`, `arenas/boss arena.jpg`,
the building-piece sheets in `arenas/`, and `misc/barriers.jpg`. The pieces
are low-poly kits from `tools/blender/make_props.py`, placed by
`run/arena_dressing.gd`. Placement is seeded by layout id and is visual
only.

- **Side barrier** (`stage/side_barrier.gd`):
  - Two pylons on floor plates, one in front of the fight plane and one
    behind it. Each is a white post with an orange band, a hazard-striped
    grey base and a cyan emitter strip facing the arena.
  - A translucent cyan field with jagged bolts runs between them.
  - When the barrier opens, the pylons sink into their plates and a green
    arrow points out.
- **Docks:**
  - A quay deck sits 1.2 m below and behind the floor, so pits still read
    as drops into the water.
  - Back: warehouses with roll-up doors and gantry cranes with orange booms.
  - Middle: stacks of corrugated containers (blue, rust and green, some
    open).
  - Near edge: lamp posts, bollards with rope, wood and steel crates, rocks.
  - Platforms are rusty catwalks with a back railing.
- **Rooftops:**
  - Each roof-level floor block continues back as a roof deck 0.3 m lower,
    and lower neighboring roofs sit past both ends.
  - Clutter: AC units, vents, rubble, skylights, rust water towers with the
    Δ logo, antenna masts with dishes, sheds, neon signs (bolt, eye) and
    corporate billboards.
- **Boss** (`set_boss.tres`, style Boss): night.
  - A floating octagonal stage: white top, orange corner inlays, Δ logo,
    grey chamfered sides, a dark pod underneath. It replaces the floor box;
    the collision is unchanged.
  - The corporate tower stands behind it, with an orange stripe and an
    orange crown.
  - Speaker stacks and searchlights on the back corners, with pale additive
    beams sweeping the sky.
  - Billboards on neighboring towers, and a lit city far below.

## Concept index

| File | Canonical for |
|---|---|
| `jax/Jax 2.jpg` | Jax model (turnaround) |
| `jax/Jax 1.jpg` | Jax 3/4 views, jetpack detail |
| `grunts/grunt 1.jpg` | grunt model (turnaround) |
| `grunts/grunt 2.jpg` | elite model (turnaround) |
| `grunts/grunts.jpg` | grunt-to-elite scale and stance; poses with weapons |
| `grunts/grunt weapons.jpg` | stun baton, power baton, riot shield |
| `misc/hands.jpg` | hand poses |
| `misc/traps.jpg` | fence, vent fan, compactor, idle and active |
| `misc/effects.jpg` | all effect shapes, colors and stages |
| `grunts/grunts 3.jpg` + per-type turnarounds | baton grunt, rusher, grabber (shield sentry = elite) |
| `misc/barriers.jpg` | side barrier pylons, field, open state |
| `arenas/*.jpg` | rooftop, dock and boss arenas and their building pieces |

The text on the concept sheets has generator typos ("ENFOIER", "HETE"). Ignore
it.

## Open questions

- **Visor icons.** A future idea; keep the visor as its own material slot.
