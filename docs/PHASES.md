# Project M² Phases

The roadmap. `/phase <number>` works through one phase, one milestone at a
time, and ticks boxes here as they're done. This file is the source of truth
for progress; `AGENTS.md` only summarizes it.

**Time estimates** assume part-time work (about 10–15 hours a week), with
Claude Code writing most of the code and you doing the playtesting, Blender
animation and story writing. Your art and playtest time sets the pace more
than the code does. Ranges are rough; revise them as real speed shows up.

Each milestone ends with tests passing. Milestones marked **(playtest)** stop
and wait for your verdict on feel before the next one starts.

---

## Phase 0: Setup

**Time:** 1 day. **Status:** done.

- [x] Godot 4.7.2 installed, `GODOT` path set
- [x] Project opens and plays
- [x] `tools/run_tests.sh` passes on the dev PC
- [x] Repo on GitHub
- [x] Docs updated from Godot 4.5 to 4.7

---

## Phase 1: Fighter movement

**Time:** 1–2 weeks. **Status:** done. **Agents:** fighter-controller, test-runner.
**Goal:** the gray capsule is fun to move with keyboard and controller.

Done in the prototype:
- [x] Walk, dash, dash dance, run, run brake, skid turn
- [x] Short hop, full hop, double jump, fast fall, air drift
- [x] 8-way airdodge (no helpless fall), wavedash, waveland
- [x] Pass-through platforms, drop through
- [x] Ledge grab, getup, roll, jump, drop, regrab rules
- [x] Ledge dash, ledge cancel
- [x] Debug overlay, frame advance, 12 movement tests

To do:
- [x] **Decide:** shield style (Melee shield with shrinking shield health, or a simpler block)
- [x] Shield: hold dodge on the ground; drops when released
- [x] Spot dodge (shield + down) and forward/back rolls (shield + left/right), with intangible frames
- [x] Out of shield: jump, wavedash
- [x] Input recorder: record inputs to a file and replay them, for tuning and bug reports
- [x] Tests for every new action
- [x] **(playtest)** Tuning pass from your notes: jump heights, dash speed, wavedash length, air drift

**Done when:** you're happy with how movement feels on both keyboard and controller.

---

## Phase 2: Combat

**Time:** 5–8 weeks. **Status:** done. **Agents:** combat, fighter-controller, test-runner.
**Goal:** hitting a training dummy around feels like Melee.

- [x] **Decide:** the brawler's moveset (jab, tilts, smashes, aerials, specials, throws)
- [x] Move data format: one resource per move with frame-by-frame hitboxes, active frames, landing lag, and the frame you can act again
- [x] Attack state that plays any move from data; hitbox debug drawing
- [x] Hurtboxes, hit detection, no double hits, hit priority
- [x] Damage %, weight, Melee knockback formula, hitstun, knockback decay
- [x] Hitstop on hit, scaled by damage
- [x] DI (stick changes launch angle)
- [x] Tech on landing: in place, roll left, roll right; missed tech, getup options
- [x] Shield interactions: shield stun, shield damage, shield break
- [x] Grab, pummel, forward/back/up/down throws
- [x] Moveset, ground: jab combo, 3 tilts, dash attack, 3 chargeable smashes
- [x] Moveset, air: 5 aerials with landing lag
- [x] Moveset, specials: up and neutral (built)
- [x] Moveset, specials: side and down
- [x] Blast-zone KO with KO effect and respawn
- [x] Training room: dummies, % display, reset, hitbox view, frame data readout
- [x] **(playtest)** Combos, knockback growth, KO percents

**Done when:** combos flow, hits feel heavy, and KOs land at sensible percents.

---

## Phase 3: Crowds and first art (done)

**Time:** 8–12 weeks. Animation is the bottleneck; start the Blender work during Phase 2.
**Agents:** enemy-ai, combat, blender-pipeline, test-runner.
**Goal:** a 1v4 in a gray-box room feels like Smash.

- [x] Enemies as fighters driven by an AI input source
- [x] Attack tokens: only 2–3 enemies attack at once; the rest space and wait
- [x] 2–3 light grunt types (KO around 30–60%) and 1 heavier elite
- [x] Launched enemies hit and launch other enemies
- [x] Wall splats at high knockback; out-of-bounds KOs
- [x] Trap framework: grab an enemy near a trap, press grab again for a one-use KO (now: down throw at the finish percent, plus ledge finishers; see DESIGN.md, Finishers)
- [x] 3 traps: electrified fence, vent fan, trash compactor
- [x] Juice: screen shake, KO flash, slow motion on the last enemy
- [x] Camera follows you and zooms to fit nearby enemies; camera bounds become blast lines
- [x] Blender pipeline: animation naming, export settings, playback synced to the fighter's frame count
- [x] **Art (you):** brawler model and 40–60 animations, blocked out first, polished later (blockout accepted: starter model + all 83 actions by script, `tools/blender/make_jax.py`, `pose_jax.py`; polish moved to Phase 5)
- [x] **Art (you):** grunt and elite models with basic animations (blockout accepted: `tools/blender/make_enforcers.py`, `pose_jax.py`; polish moved to Phase 5)
- [x] Capsule replaced by the model; tests still pass (player uses `assets/models/jax.glb`, enemies `grunt.glb` / `elite.glb` via `EnemyArchetype.model_scene`; the training dummy stays a capsule)
- [x] **(playtest)** Crowd fights: fair, readable, satisfying

**Done when:** fighting four enemies at once is the best part of the game.

---

## Phase 4: Runs

**Time:** 8–12 weeks.
**Agents:** run-systems, ui-hud, enemy-ai, combat, blender-pipeline, test-runner.
**Goal:** the full loop works: start a run, fight across the arena grid,
items, the boss, die or win, run again. (The loop is in `docs/DESIGN.md`,
"Runs".)

- [x] **Decide:** the run loop (arena grid with right/top branches and backtracking, side barriers that KO in hitstun, difficulty by waves cleared, 4 item slots, 3 stocks with % carried, boss framework)
- [x] Run state: seed, grid position, visited and cleared arenas, waves cleared, stocks, carried %, items and slots (serializable)
- [x] Side barriers (`stage/side_barrier.gd`): solid to normal movement; a launched fighter is zapped and bounces back, KO only on a strong launch or at high % (`CombatRules` barrier_*); exits open when the arena is cleared
- [x] Arena layouts and sets: data-built arenas (floor, gaps, platforms, traps, spawns); 3+ layouts in 2+ sets (`run/arena.gd`, 6 layouts in `run/arenas/`, generated by `tools/make_arenas.py`)
- [x] Arena grid (`run/run_map.gd`, `run/run_room.gd`, `scenes/run.tscn`): seeded layout per cell, right/top exits after a clear, backtracking (re-entry spawns a new wave set)
- [x] Wave director: seeded wave sets (2–3 waves) scaled by total waves cleared
- [x] Stocks: 3 per run, respawn on KO, run over at 0
- [x] Item framework: items as data that modify the fighter for the run
- [x] Items: healing, floatier, heavier, faster, stronger hits, extra jump, extra stock, extra slot, and more (13 in `run/items/`)
- [x] Item slots: 4, extra slot item adds one, replace when full
- [x] Reward screen (`ui/reward_screen.gd`): pick 1 of 3 after each cleared wave set (seeded offers; choose a slot to replace when full)
- [x] Run flow: start, arena → reward → exits → next arena, death → run summary → new run
- [x] HUD (`ui/run_hud.gd`): %, stocks, waves cleared, items held, a small grid map
- [x] Boss framework (`run/boss_data.gd`, placeholder `run/bosses/placeholder_boss.tres`): boss arena after 10 cleared wave sets, 1v1 with a placeholder fighter (identity, moveset and look open)
- [x] Unlocks (`run/unlocks.gd`, `user://save.json`): beating the boss unlocks it as a playable character (versioned save file)
- [x] Character select (Jax plus unlocked characters; `scenes/character_select.tscn` is the main scene, with a Training Room entry)
- [ ] **(playtest)** 5 full runs: pacing, item variety, difficulty curve

**Done when:** you want to start another run right after dying.

---

## Phase 5: Content and polish

**Time:** 6–12 months.
**Agents:** all, as needed.
**Goal:** a finished offline game with a 5–10 hour story.

- [ ] More stage themes, each with arenas, new enemies and a boss (each boss unlockable)
- [ ] **Decide:** setting, premise, main cast (story was deferred in Phase 4)
- [ ] Story: hub between runs, story flags, dialogue with portraits, 5–10 hours of writing (you write, agents implement)
- [ ] More loot, balance passes
- [ ] GameCube controller support: adapter detection, stick deadzones and notches, analog triggers
- [x] Button remapping and options menu (`ui/options_menu.gd`, `GameSettings` in `user://settings.json`: SFX/music volume, fullscreen, key and pad remaps)
- [ ] Sound effects and music (placeholder SFX done: `tools/make_sfx.py` → `assets/sfx/`, played by `Sfx` from `Juice`; SFX and Music buses; music to do)
- [ ] Visual effects and final animations (hand polish of the scripted blockouts for Jax, the grunt and the elite)
- [ ] Menus, title screen, accessibility options (title screen and pause menu done; accessibility to do)
- [ ] Performance pass; Windows build (export preset and `tools/build_windows.sh` ready; needs export templates installed)
- [ ] Outside playtesters
- [ ] Optional: more fighters

**Done when:** version 1.0 ships.

---

## Future: Online co-op

**Time:** 3–6 months. Not scheduled.

- [ ] Determinism refactor (fixed-point math or deterministic collision)
- [ ] Full game state save/restore every frame
- [ ] Rollback netcode; netcode agent on opus or fable
- [ ] Lobby and matchmaking

---

## Totals

- First playable loop (end of Phase 4): about 6–8 months
- Finished offline game (end of Phase 5): about 1–1.5 years
