# Blender to Godot: exporting characters and animations

Animations are visual only. The game decides timing from frame data; the model
just shows the right pose for the fighter's frame. Anything here can change
without touching balance.

## 0. Starter file

`assets/blender/jax.blend` is a ready-made starting point built by
`tools/blender/make_jax.py` from the concept art and `docs/STYLE.md`: a
low-poly Jet-Jax (about 2,000 triangles, flat colors, each part rigid on one
bone), a 21-bone rig with `.L`/`.R` names for pose mirroring, and the 30
"Blockout first" actions already at the right length, keyed in the rest pose,
with pose markers on hit / IASA / intangible frames (Action Editor > View >
Show Pose Markers). Don't re-run `make_jax.py` once you've started: it
overwrites the file.

`tools/blender/pose_jax.py` keys blockout poses into all 83 actions in
`docs/ANIMATIONS.md`, creating the 53 that `make_jax.py` doesn't (hit
poses on the hit frames), written as readable controls (crouch, lean, twist,
arm raise/elbow, leg kick/knee, with leg IK keeping planted feet on the
floor). Re-running it replaces the keys in its own actions only:

```
blender --background assets/blender/jax.blend --python tools/blender/pose_jax.py -- --save
blender --background assets/blender/jax.blend --python tools/blender/export_glb.py -- --out assets/models/jax.glb
```

The player in `scenes/test_room.tscn` already plays `assets/models/jax.glb`
through a `ModelVisual` node (section 5). Once you hand-edit poses in the
.blend, stop running `pose_jax.py` on those actions, or remove them from its
`ACTIONS` table.

The enforcers work the same way. `tools/blender/make_enforcers.py` builds
`assets/blender/grunt.blend` (1.4 m, stun baton) and `elite.blend` (2.0 m,
power baton, riot shield), with Jax's bone names (no jetpack) and props as
separate meshes on the hand bones. `pose_jax.py` picks the action table by
file name (`SETS`): the enforcers reuse Jax's movement and reaction poses,
scaled to their size, plus their attacks named by move id (the "Enemies"
section of `docs/ANIMATIONS.md`). Each archetype in `enemies/archetypes/`
points at its model with `model_scene`.

```
blender --background --factory-startup --python tools/blender/make_enforcers.py
blender --background assets/blender/grunt.blend --python tools/blender/pose_jax.py -- --save
blender --background assets/blender/grunt.blend --python tools/blender/export_glb.py -- --out assets/models/grunt.glb
```

(and the same for `elite`). `export_glb.py` checks the grunt against 1.4 m and
the elite against 2.0 m.

Props without a rig are built the same way. `tools/blender/make_bomb_truck.py`
builds `assets/blender/bomb_truck.blend` from `assets/concepts/bomb/` and,
with `--export`, writes `assets/models/bomb_truck.glb` itself (no armature,
so not through `export_glb.py`). Its parts are separate objects that
`run/bomb_prop.gd` animates: `Body`, `DoorRear` / `DoorFront` (origins on
the hinges), `Cargo` (crates and the timer screen), `Beacon` and `Wreck`.
Effects (flash, fireball, smoke, debris) are built in Godot, per the art bible.

```
blender --background --factory-startup --python tools/blender/make_bomb_truck.py -- --export [--preview DIR]
```

Arena props come in kits. `tools/blender/make_props.py` builds
`assets/blender/props_<kit>.blend` and, with `--export`, writes
`assets/models/props_<kit>.glb`. The kits are `barrier`, `rooftop`, `docks`
and `boss`, from `assets/concepts/misc/barriers.jpg` and
`assets/concepts/arenas/`. Each piece is a top-level object with its origin
at its base center and its front at -Y. The game copies pieces by name with
`PropKit.piece(kit, name)` (`stage/prop_kit.gd`). If you rename a piece,
update `ArenaDressing` / `SideBarrier`: `tests/run_tests.gd` checks that
every placed piece exists. Use `--only <kit>` to build one kit and
`--preview DIR` to render a row of its pieces.

```
blender --background --factory-startup --python tools/blender/make_props.py -- --export [--only rooftop] [--preview DIR]
```

## 1. Set up the .blend

Source files go in `assets/blender/` (for example `assets/blender/jax.blend`).

- **Units: meters**, unit scale 1.0 (Scene properties > Units).
- **Facing +X.** The character looks down the +X axis in Blender. Z is up.
  glTF export converts Z-up to Y-up by itself, so +X in Blender is +X in Godot.
  Don't add any rotation. The game mirrors the model for left-facing.
- **Feet at the origin**, about **1.6 m tall**. Apply scale and rotation
  (Ctrl+A) on the armature and meshes so they are 1,1,1 and 0,0,0.
- **Scene at 60 fps** (Output properties > Frame Rate > Custom: 60, base 1).
  One Blender frame equals one game frame. The export script forces this.
- **Rig limits** (from `docs/STYLE.md`): 20 to 30 bones, no face rig, 1,500 to
  4,000 triangles, flat colors, textures 128 to 256 px. Hands are small
  separate meshes swapped on the hand bone (fist, open, claw, grip); key the
  hand pose as part of each action.
- **No root motion.** Keep the root at the origin in every action. Dashes,
  rolls and lunges travel in code; animate them in place.
- Props (weapons, shields) are separate meshes parented to the hand bone.
- Jet flames, shield bubble, sparks and dust are made in Godot, not modeled.

## 2. Name and time the actions

- One Blender **action per animation**. The action name is the animation name,
  **exactly** as written in `docs/ANIMATIONS.md` (`idle`, `jab_1`, `fair`,
  `special_up`, `hurt_heavy`, ...). A typo means that animation never plays.
- Frame 1 of the action = frame 1 of the move (the frame the button was
  pressed). Length comes from the table: for example `jab_1` is 21 frames, hit
  poses on frames 3 to 5. Set the action's frame range to start at 1.
- **Loops** (`idle`, `walk`, `run`, `fall`, `shield`, `tumble`, ...) must end
  on the same pose they start on. Key the last frame as a copy of the first:
  a loop keyed on frames 1 to 61 repeats every 60 frames (the game treats the
  period as the exported length in seconds times 60).
- Everything else plays once and holds its last pose.
- Give every action a **fake user** (the shield icon in the Action Editor),
  or push it onto an NLA track. The export script also sets this.
- Start with the 30 "Blockout first" actions at the end of `docs/ANIMATIONS.md`.
  Missing animations are fine: the game falls back (see section 5).

## 3. Export

With the .blend open in Blender, in the Scripting tab open
`tools/blender/export_glb.py` and press Run. Or headless:

```
blender --background assets/blender/jax.blend --python tools/blender/export_glb.py -- --out assets/models/jax.glb
```

Add `--check` to only run the checks. The script:

- sets the scene to 60 fps;
- prints warnings for actions not in `docs/ANIMATIONS.md`, a wrong height or
  unit scale, too many bones and root motion (it still exports);
- writes a `.glb`: Y-up, meters, each action as a separate animation, baked at
  one key per frame, no root motion, no cameras or lights.

Output goes in `assets/models/`. The script was written without a Blender
install to test on, so if your Blender version rejects an exporter option it
tells you which one; edit the `settings` block in the script.

If you export by hand instead (File > Export > glTF 2.0): format glTF Binary
(.glb), +Y Up on, Animation on, Animation mode "Actions", Sampling on with step
1, Optimize Animation Size off, cameras and lights off.

## 4. Godot import

Godot imports the `.glb` by itself when it appears in `assets/models/`. Open
its import settings (double-click the file) and check:

- Animation > Import: on. **FPS: 60** (Godot's default is 30, which drops
  every other frame; measured on the test rig, poses drift several mm).
  Trimming: off (it would cut hold poses).
- Remove Immutable Tracks: either way is fine.
- **Don't set loop modes here.** Which animations loop is decided by
  `LOOPS` in `fighter/fighter_anim_map.gd`.
- Meshes: leave Ensure Tangents off. Textures are flat color anyway.

Then **Reimport**. The file's animations appear in an `AnimationPlayer` named
by Godot; the visual finds it by itself.

## 5. Hook the model into the fighter

The playback is already written: `fighter/fighter_visual.gd` (`FighterVisual`)
poses the model by the fighter's `state` and `state_frame`, and
`fighter/fighter_anim_map.gd` maps states and moves to action names. The
capsule is still in `fighter/fighter.tscn` until a model exists. To swap it:

1. Open `fighter/fighter.tscn`. Add a child node to the root `Fighter`, type
   `Node3D`, named `ModelVisual`, and attach `res://fighter/fighter_visual.gd`.
2. In the Inspector set **Model Scene** to `assets/models/jax.glb`.
3. Set **Placeholder Paths** to the capsule nodes (`Visual/Body`,
   `Visual/Nose`). They hide once the model is loaded. Leave the `Collision`
   node alone: the collision capsule is what the game uses, the model is only
   a picture.
4. Run the game. If the model is offset or the wrong size, fix it in Blender
   (feet at the origin, 1.6 m), not in the scene.

With no Model Scene the node does nothing, so the capsule stays.

Missing animations never crash. The game falls back along a chain (for
example `fastfall` to `fall`, `ftilt_up` to `ftilt`, any attack to `idle`) and
prints one warning per missing action. The full table is `FALLBACKS` in
`fighter/fighter_anim_map.gd`.

### Which action plays when

Mostly the action name equals the fighter state. The split ones:

| Fighter | Plays |
|---|---|
| in the air, rising | `jump`; right after a double jump `double_jump`; after a ledge jump `ledge_jump` |
| in the air, falling | `fall`; `fastfall` while fast falling |
| landing | `landing`; `landing_heavy` if the lag is longer than a plain landing (helpless, wavedash, most aerials) |
| roll | `roll_forward` or `roll_back` (relative to facing) |
| hitstun | `hurt_light`; on the ground `hitstun_ground` |
| tumble | `hurt_heavy` for the first 10 frames, then the `tumble` loop |
| ledge | `ledge_catch` for 7 frames, then the `ledge_hang` loop |
| any attack, grab, throw, pummel | the move's id: `jab_1`, `ftilt_up`, `special_side_air`, ... |

`thrown` has no state of its own right now (the thrown fighter is in
hitstun), so it plays `hurt_light` / `hurt_heavy`.

## 6. Adding or renaming an animation

1. Change the frame data, then regenerate the list in `docs/ANIMATIONS.md`.
2. Animate it in Blender under the exact name and frame count.
3. If it is a new move slot, its `MoveData.id` is its action name, so nothing
   else is needed. If it is a new fighter state or a variant of an existing
   one, add it to `STATE_ACTIONS` or `resolve()` in `fighter_anim_map.gd` and
   add a case to `tests/visual_tests.gd`.
4. Export, reimport, run.

Tests: `tools/run_tests.sh` includes `tests/visual_tests.gd`, which checks the
frame seeking, loops, hitlag, mirroring and fallbacks with fake animations, and
`tests/import_tests.gd`, which checks the whole pipeline on a real exported
model: `tests/fixtures/test_rig.glb`, a 6-bone box figure with `idle` and
`jab_1`, built by `tools/blender/make_test_rig.py`. Blender also writes where
the hand bone is on every frame (`test_rig.expected.json`), and the test checks
the imported model matches it on every frame, mirrors by facing, and maps
states to actions. After changing `export_glb.py`, rebuild the fixture with
`tools/blender/build_test_rig.sh` (needs `$BLENDER`), then run the tests.
