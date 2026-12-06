# Project M²

A Godot 4.7 platform-fighter roguelike metroidvania. Movement like Super Smash
Bros. Melee (simplified), Dead Cells-style runs, Hades-style story told across
runs. Every fight should feel like a 1v4 in Smash, with the environment as a
weapon. Full design: `docs/DESIGN.md`. Agent roster and workflow: `AGENTS.md`.
Roadmap and progress tracker: `docs/PHASES.md` (`/phase <number>` works through it).

@AGENTS.md

## Commands

- Run the game: open `project.godot` in Godot 4.7 and press Play (main scene `scenes/title.tscn` → `scenes/character_select.tscn`; the training room is `scenes/test_room.tscn`).
- Run tests: `tools/run_tests.sh` (uses `$GODOT` if set, else `godot` on PATH).
  Exit code = failed cases; script errors and hung suites count as failures. **Run before and after every change.**
- Recorded playtest (only when the user asks to playtest via Claude Code):
  `"$GODOT" --path . -- --record` writes `playtests/<date-time>/` (events.jsonl +
  inputs.json, git-ignored); summarize with `python tools/playtest_report.py`.
- Windows build: `tools/build_windows.sh` → `builds/windows/ProjectM2.exe` (needs the
  4.7 export templates: Editor > Manage Export Templates).
- Godot needs `--headless --fixed-fps 60` for tests so they run faster than real time.

## Hard rules

1. **Everything is frame-based at 60 ticks/s.** Gameplay runs in `_physics_process`
   only. Count time in frames (ints), never seconds or `delta`. Never read
   `Input` directly in gameplay code.
2. **Fighters only read input from an `InputSource`.** Player, tests and enemy
   AI all drive the same `Fighter` class. Enemies are fighters with an AI input.
3. **Melee units.** Speeds are units/frame and timings are frames, stored in
   `FighterStats` resources. `Fighter.UNIT` (0.1 m) converts to meters. Don't
   hard-code tuning numbers in logic; add a stat.
4. **State machine pattern.** A state is `_enter_<name>()` (optional) plus
   `_tick_<name>()` on the fighter, switched with `change_state()`. Add new
   states to `AIR_STATES` / `GROUND_STATES` / `LEDGE_STATES`. Attacks will be
   **data** (move resources with per-frame hitboxes) played by one attack
   state, not one state per move.
5. **Animations are visual only.** Blender animations never drive gameplay.
   Hitboxes, frame data and movement come from data files keyed to frame
   numbers, so art changes can't break balance.
6. **Platforms and ledges are custom, not physics.** `Platform` (one-way) and
   `Ledge` nodes are checked by the fighter itself. Solid ground is
   `StaticBody3D` on collision layer 1; fighters are layer 2, mask 1.
7. **Keep future online possible.** No online now, but: seeded RNG only
   (one run seed), no gameplay logic in `_process`, no randomness in
   rendering-driven code, state stays serializable.
8. **No Nintendo assets.** No ripped models, animations, sounds or names.
   Studying public Melee frame data for tuning is fine.
9. **Tests protect feel.** Any change to movement or combat needs a scripted
   test in `tests/` (see `movement_tests.gd` for the pattern using
   `ScriptedInput`). Never loosen a test threshold to make it pass without
   saying so to the user.

## GDScript style

- Godot 4.7 GDScript, static typing everywhere (`var x := 1`, typed params and returns).
- `class_name` for reusable scripts. `StringName` literals (`&"idle"`) for states.
- Doc comments (`##`) on classes and on every exported stat explaining its effect.
- Small, readable functions. No autoload singletons for gameplay state; the
  only autoload is `InputSetup`.
- Write `.tscn` files by hand only for simple scenes; check them by running
  `godot --headless --import` and the tests.

## Layout

```
input/      Bindings (InputBindings table, InputSetup autoload), InputSource base, PlayerInput, ScriptedInput,
            InputRecorder / ReplayInput
fighter/    Fighter state machine + movement, FighterStats, fighter.tscn
stage/      Platform, Ledge, room scripts
scenes/     Playable scenes (test_room.tscn)
tests/      Headless scripted tests
tools/      Scripts (test runner; Blender export scripts later)
assets/     blender/ (source .blend), models/ (exported .glb), sfx/ (generated
            .wav from tools/make_sfx.py; played by combat/sfx.gd via Juice)
combat/     Move data, hit detection (CombatWorld), hitbox view, KillVolume, moves/
enemies/    EnemyInput (AI), archetypes, AttackDirector (tokens), enemy stats
traps/      Trap base, electrified fence, vent fan, trash compactor, trap finisher
run/        RunRoom, RunState, RunMap, arenas, waves, items, boss, unlocks
ui/         Title screen, options (GameSettings, user://settings.json), pause menu,
            run HUD, reward screen, run summary, character select
docs/       DESIGN.md, PHASES.md, STYLE.md (art bible),
            ANIMATIONS.md (animation checklist from the move data)
```

Planned folders: `story/` (Phase 5).

## Current phase

**Phase 4: runs** (code done, waiting on the 5-run playtest; loop in
`docs/DESIGN.md`, "Runs"). The game starts at `scenes/character_select.tscn`
(Jax, unlocked characters, Training Room = `scenes/test_room.tscn`), which
starts `scenes/run.tscn` (`RunRoom`). Built (`run/`, `ui/`): `RunState`
(serializable), `RunRules` (`run/run_rules.tres`), `RunMap` (grid: set per
row, seeded layout per cell, right/top exits, backtracking), `Arena` built
from `ArenaLayout` data (`run/arenas/`, written by `tools/make_arenas.py`),
`SideBarrier` (`stage/`: solid, zaps and bounces launched fighters, KOs only
strong launches or high %, opens as an exit),
floor hatch for the way down, `WavePlan` (scaled by total waves cleared),
items as data (`ItemData`/`ItemPool`, 13 in `run/items/`, 4 slots),
`FighterStats.damage_dealt_mult` / `knockback_dealt_mult`, 3 stocks with %
carried, `BossData` with a placeholder boss (Sparring Bot), `Unlocks`
(`user://save.json`), `CharacterData`, and the UI (`RunHud`, `RewardScreen`,
`RunSummary`, `CharacterSelect`). Tests: `tests/run_tests.gd`,
`tests/run_flow_tests.gd`. `FighterStats.body_scale` (1.25 for Jax and all
enemies) scales the whole body (hurtboxes, own hitboxes, shield, guard, grab
hold, ledge reach/hang, capsule, model) but not speeds or move travel; data
files stay authored at scale 1. Arenas are dressed by `ArenaDressing`
(visual only, seeded by layout id: sky, sun, 3 parallax skyline layers,
under-floor water/walls, trim, hazard ledge caps, platform supports, tags),
styled by the look fields on each `ArenaSet` (style Docks /
Rooftops / Boss; the boss has `set_boss.tres`), with Blender prop kits
(`tools/blender/make_props.py` → `props_<kit>.glb`, copied by name through
`PropKit` in `stage/`) behind the fight plane; the side barriers are kit
pylons that sink when open. Rooftop arenas have no bombs; they can have a
power core (`PowerCore`, breaks into Overdrive). Grunt types: baton grunt,
rusher, grabber (own models), elite. Bomb defusal arenas
(`RunRules` bomb_*, `BombProp`): seeded per cell, clear the waves before the
timer or it blows (Kamikazee-style blast: wipes enemies, hurts you, no reward). Playtest recording: `PlaytestLog` (`-- --record`).
Phase 3 (crowds and first art) is done, blockout art accepted: AI enemies
(`enemies/`: EnemyArchetype, EnemyInput, AttackDirector tokens), grunts and
the riot-shield elite, body hits, wall splats, kill volumes, traps
(`traps/`), juice, FightCamera, and the Blender pipeline (`FighterVisual`,
`tools/blender/`; player `jax.glb`, enemies `grunt.glb` / `elite.glb`).
Phase 2 (combat) is done and playtested. Phase 1 (movement) is done: ground and air movement,
wavedash, platforms, ledges, Melee shield, spot dodge, rolls, out-of-shield
options, tap jump, input recorder. Moveset and combat rules are decided (see
`docs/DESIGN.md`). Done: move data (`combat/`, `MoveData` / `HitboxData`
resources in `combat/moves/brawler/`), one attack state that plays any move,
the full jab, hitbox view (F4), deterministic hit detection in `CombatWorld`,
standing dummy, percent and weight, Melee knockback/hitstun/decay/tumble
(`combat/knockback.gd`, constants in `CombatRules`), hitlag, DI. CombatWorld
ticks fighters in `fighter_id` order. Jab 1/2/3 (Melee toggle rule) and
rapid, teching and getups, shieldstun/pushback/pokes/break, grab, pummel,
throws, tilts, dash attack, chargeable smashes, C-stick, 5 aerials
(L-cancelled landing lag, autocancel), up special (charge-and-dash
recovery), neutral, side (dashing strike) and down (diving kick) specials,
blast zones (`BlastZones`, top only KOs in hitstun) with KO effect and
respawn, training room HUD (percent, KOs, frame data readout, frame
advantage, combo counter), Melee floor/wall/ceiling bounces.
