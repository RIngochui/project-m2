# Project M² Design

Decisions made so far. Change this file when a decision changes, and say why
in the commit message.

## Pillars

1. **Every fight feels like a 1v4 in Smash.** Crowds of readable enemies,
   big launches, the environment as a weapon.
2. **Melee movement, simplified.** Fast, expressive, technical, but friendlier
   than Melee where it costs nothing.
3. **A roguelike gauntlet.** Ten arena stages that get harder, a pick of one
   item from three after each, a boss at the end. Die and start again.

## Platform and art

- Godot 4.7, GDScript.
- 3D characters made in Blender; gameplay locked to a 2D plane (like Melee).
- Animations are visual only; frame data and hitboxes are separate data.
- No Nintendo assets. Placeholder: gray capsule, then blockout animations.

## Movement (Phase 1, built)

- Walk, dash (flick), dash dance, run, run brake, skid turn.
- Short hop (tap), full hop (hold), one double jump, fast fall.
- 8-way airdodge, intangible frames 4–29, once per airtime, **no helpless fall**.
- Wavedash / waveland; ledge dash; ledge cancel (slide off an edge during landing lag).
- Pass-through platforms (flick down to drop).
- Ledges: grab (backward too, not when running off forward), getup, roll, jump, drop.
- 3-frame input buffer on jump and airdodge.
- **Kept tech:** short hop, fast fall, wavedash/airdodge, DI, teching.
- **Cut:** L-cancel (landing lag is simply short).
- Stats use Melee units/frame and frames. First fighter: medium-weight
  all-round brawler, medium/snappy air feel (between Mario and Falcon).

## Shield (Phase 1, decided)

- **Melee shield.** Hold dodge on the ground to raise a bubble. Shield health
  drains while held and when hit; the bubble shrinks with it and regrows
  after release. At zero the shield breaks and the fighter is stunned.
- **No shield tilt.** The bubble always covers the fighter evenly.
- Combat (Phase 2, built): Melee shieldstun and pushback, shield pokes
  against the drawn bubble size, shield break pops the fighter up and leaves
  it dizzy for (400 - percent) + 90 frames, then health resets to 30.

## Combat (Phase 2)

- **Pure Melee percent.** No HP for anyone. Higher percent = more knockback.
- KOs: blast zones, wall splats at high percent, out of bounds, and one-use
  environmental kills (grab an enemy at its finish percent next to an
  electrified fence, vent fan or trash compactor, or at a ledge, and down
  throw; Sleeping Dogs-style).
- Grabs, pummel and four throws are core (they feed traps).
- Launched enemies damage and knock back other enemies.
- **Body hits (built):** a fighter launched at tumble knockback (80+) is a
  projectile: its body hits anyone it touches (same team included, never its
  launcher), each victim once per launch, credit to the launcher. Chain
  limit (playtest 5): a fighter that took `CombatRules.body_hit_chain_max`
  (3) body hits is immune to them for `body_hit_cooldown` (120 frames, 2 s);
  bodies pass through it. The count resets after 2 s without one.
- **Wall splats (built):** a tumbling launch into a wall at 3.5+ units/frame
  splats (30 frames stuck, bonus damage) instead of bouncing; KO if percent
  after the bonus reaches `FighterStats.wall_splat_ko_percent` (grunts 35,
  elite 110, brawler 150) or speed reaches `wall_splat_ko_speed`. Wall tech
  still beats it. `KillVolume` nodes KO on entry (pits). Training room only
  (`CombatRules.wall_splats`): in runs every solid wall is a plain Melee wall
  (bounce or wall tech, no stick, no bonus damage, no KO); playtest call.
- **Finishers (built):** grab an enemy and down throw. If it's at or past
  its finish percent (`FighterStats.trap_finish_percent` /
  `ledge_finish_percent`; grunts and rushers 40 / 60, elites 70 / 90,
  negative = never, so the player and bosses are never finished), the down
  throw becomes a finisher. Next to an armed trap (either fighter's feet in
  its range) it's a throw into the trap: one-use KO, the trap is spent. At a
  ledge over a clear drop (grabber within `CombatRules.ledge_finish_reach` of
  the corner, no solid ground below) the enemy is spiked down off it: a
  guaranteed KO, reusable. Trap beats ledge. Under the percent it's a plain
  down throw. A pulsing down arrow over the held enemy shows a down throw
  would finish (yellow trap, red ledge). Armed traps also KO tumbling
  enemies that fly in, at any percent. Traps kill enemies only.
- **Camera and blast lines (built):** each room has one `camera_bounds`
  rectangle; the camera never shows past it and the blast lines are the
  bounds plus `blast_margin` (4 m). Slow motion skips gameplay ticks (1 in 3
  for 90 frames), never `Engine.time_scale`, so it stays deterministic.
- Juice: hitstop scaled by knockback, KO flash at the blast line, short slow-mo
  on the last enemy of a fight.

### Brawler moveset (decided)

Reference: Melee Captain Falcon's public frame data, hitbox timing and
knockback, studied for tuning only. Move names, the character and the art are
original (hard rule 8): nothing in code, files or the game is named after a
Nintendo move or character. Frame data lives in move resources, not here.

- **Feel:** fast, aggressive combo character like Falcon, but **keeps the
  current gravity and fall speed** (not a fast faller). Expect combo timing
  to differ from Falcon's because of that; tune knockback, not gravity.
- **Jab:** Falcon's, with Melee NTSC numbers and input rule. Jab 1, jab 2,
  then either jab 3 (knee, 8% clean / 6% late, growth-based knockback, angle
  361; the "gentleman") or rapid kicks. Counted A toggles (press or release
  after the first press) decide: the 4th toggle gives rapid. Toggles during
  hitlag or idle continuable time (jab windows run to frame 24, past the
  animation) are dropped, so letting a jab finish or toggling in hitlag gives
  jab 3. Pressing during jab 3 continues into rapid. Holding never starts
  rapid. No finisher: rapid just stops. `toggle_chain_count` in jab_2.tres is
  4 (NTSC); 7 would be PAL, where jab 3 is easy.
  Kept Melee-exact on purpose after playtest: a short tap on a hit releases
  inside jab 1's 3-frame freeze and gives jab 3. For rapid, tap faster or
  hold each press past the freeze.
  Rapid jab hits use set knockback (fixed 1, growth 40: ~8 knockback at any
  percent), so the victim gets 3 free frames between hits, like Melee where
  rapid jab isn't a true combo (playtest: it locked a grunt 51% to 80%).
- **Specials that land:** `MoveData.land_continue_slot` carries an aerial
  special into its ground version on the same frame instead of landing lag
  (neutral special, playtest request).
- **Tilts:** angled forward kick (stick up/down angles it), rising axe kick
  (up), low sweep kick (down). Dash attack: Falcon's lunge.
- **Smashes (chargeable):** angled forward elbow, two-hit up kick (front then
  back), down kicks front then back.
- **Aerials:** two-hit neutral kick; forward knee with a small strong
  sweetspot at the start and a weak sourspot; backhand back air; flipping up
  kick; down stomp that spikes.
- **Specials:**
  - Neutral: big slow wind-up punch, reversible, huge KO power.
  - Side: lunging uppercut on the ground, downward meteor version in the air.
  - Down: flaming dash kick on the ground, diagonal-down kick in the air.
  - Up: Fox-style charge-and-dash. Charges in place with a burning hitbox,
    then dashes in the chosen stick direction (any angle) with a hitbox, then
    helpless fall.
- **Throws:** Falcon's four. Down throw is the low-percent combo starter.
- **Side and down details (built):** side special is once per airtime and
  ends helpless in the air (hit or miss), but the air version grabs ledges
  mid-move (playtest 5: play around the pits); air down special ends in a normal
  fall if it never lands. Simplified vs Melee: side special damages on the
  lunge (no separate search box), no wall cancel; dive-kick landing hitbox
  hits anyone; no double-jump refund.
- **Blast zones and respawn:** per-room `BlastZones` resource; the top line
  only KOs fighters in hitstun or tumble. Respawn after `respawn_delay`
  frames at the spawn point, 0%, `respawn_invincible_frames` (120) of
  invincibility, no respawn platform.
- **Bounces (Melee):** a tumbling fighter that hits the floor without teching
  bounces (vertical launch reflected x0.8, hitstun kept); walls and ceilings
  reflect the whole launch x0.8. Tech takes priority. Non-tumble hits never
  bounce. `bounce_min_speed` (0.5) is invented.

### Combat rules (decided)

- Melee defaults everywhere: knockback formula, hitstun, knockback decay,
  tech window, shield stun and shield damage, shield break stun scaled by
  percent, grab release mash, hitstop.

### Teching and grabs (built)

- Melee teching: 20-frame window, 40-frame lockout; tech in place / roll,
  wall tech; missed tech bounces, lies, then stand, getup attack or getup
  rolls; jab reset. Frame data from Melee's near-universal values.
- Grab (Z / RB, or attack in shield), dash grab, pummel, Falcon's four
  throws (weight 100 for throw knockback; down throw speed scales with the
  victim's weight). Hold time floor(76 + 1.6 * percent) minus 6 per mash.
  `hold_action` (grab pressed while holding) is the Phase 3 trap hook.
- Regrab (playtest request): a fighter in hitstun or tumble can be grabbed
  out of the air, once per airtime (`CombatRules.air_grab_in_hitstun`). A
  normal jump still can't be grabbed.
- Meteor cancel (Melee): hit in the air at 260-280 degrees, a jump (with a
  double jump left) or up special from 8 frames after hitlag stops the
  launch; every press locks that button's cancel for 40 frames. Diagonal
  spikes (Jax's dair upper hitbox, 290) can't be cancelled. Enemy AI doesn't
  meteor cancel yet. Jax's dair is Falcon's (16%, 270/290, BKB 40, KBG 100,
  frames 16-20); on a grounded target with tumble knockback it bounces them
  up (vertical x0.8) unless they tech.

### Training room (decided)

- Dummies stand still by default. F5 cycles dummy modes (stand, hold shield,
  tech in place, mash out of grabs), F6 adds 30%. Recorder-driven dummies
  are deferred until a test or playtest needs them.
- Hitbox view on while testing (toggle), plus % display, reset and frame data.

## Enemies (Phase 3)

- Enemies are fighters driven by AI input sources.
- Attack tokens: only 2–3 enemies attack at once; the rest space and wait.
- Light grunts KO around 30–60%; elites and bosses are heavier.
- Max 8 characters on screen.

### Enemy roster (decided by the lead, Phase 3; tune after playtest)

All enemies are corporate enforcers (see `docs/STYLE.md`). They use the same
Fighter, movement, shield, grab and knockback code as the player. They have no
jetpack, so they have one double jump and no recovery special: off-stage they
die easily. Moves are MoveData like the player's, with Melee-style numbers.

- **Grunts** (1.4 m, light, KO around 30–60% from a smash). One model with the
  stun baton, three behaviour types (archetype data, small moveset differences):
  - **Baton grunt:** the basic one. Quick baton jab (fast, weak), a forward
    swing (slower, more reach), a short-hop baton aerial. Spaces at mid range
    and pokes.
  - **Rusher:** runs in with a lunging dash attack (punishable on shield or
    whiff) and a fast nair. Aggressive, low reaction delay, poor defence.
  - **Grabber:** walks up, shields often, and grabs: forward throw toward the
    player's allies or hazards, down throw into a weak follow-up. Teaches the
    player to not sit in shield.
- **Elite** (2.0 m, heavy, shield and power baton):
  - Holds the riot shield up in front while walking: frontal hits are blocked
    (shield rules with high shield health); hits from behind, above, grabs and
    throws get through.
  - **Shield bash:** short lunge that pushes the player away and does heavy
    shield damage.
  - **Power baton overhead:** slow, readable wind-up, big damage and KO power.
  - **Power baton sweep:** low, mid-speed, sends at a low angle.
  - Grab and throws like the grunts, but heavier.
- **Built:** `enemies/` (EnemyInput, archetypes, AttackDirector with 3 tokens,
  elite costs 2), `Fighter.team` (same team never hits each other),
  `FighterStats.front_guard` (front-only riot shield on the shield rules).
  Grunt weight is 25 for now so the forward smash KOs them around 52% in the
  test room; revisit once the camera blast lines land.
- **Navigation (playtest 4):** grunts follow the player across levels. Target
  above (archetype `nav_height`): full hop + double jump onto the surface
  nearest its height (`nav_reach` / `nav_rise`). Target below: drop through
  the platform or head toward it. At a gap: jump to the first floor in reach
  (`nav_drop`), hopping via platforms (docks_pit's 10 m pit). Short jumps
  fall back to the normal recovery.

## Runs (Phase 4, decided by the user)

The loop (replaces the earlier metroidvania room-stitching plan and the
first "ten walled stages" version):

1. **Map: arenas on a grid.** You start in the bottom-left arena. Clearing an
   arena opens its **right** and **top** exits, each leading to a different
   arena from a different arena set, so every clear is a branch.
2. **Backtracking.** You can go back to an arena you cleared. Re-entering a
   cleared arena spawns a new wave set there.
3. **Difficulty scales with total waves cleared**, not with where the arena
   sits on the map: enemy count, types (grunts, rushers, grabbers, elites) and
   AI aggression all go up with every wave cleared, so backtracking can't farm
   easy fights.
4. **Side barriers.** During a fight the arena's left and right edges are
   barriers. They're solid to normal movement. A fighter launched into one
   (hitstun or tumble) gets zapped: a little damage, a hitlag freeze, and the
   launch bounces back into the arena (only a real impact zaps, at most once
   per barrier_rezap_frames, so nobody gets zap-locked against it). Only a strong launch (barrier_ko_speed)
   or a fighter at high damage (barrier_ko_percent) goes through and is KO'd.
   Only that zap rule KOs: a fighter carried or held past the line isn't
   KO'd, and a held fighter is kept inside (fixes the throw-from-behind
   exploit).
   Same rule for the player and enemies. (Revised after the first playtest:
   the original instant KO on any crossing felt too harsh.) When the arena is
   cleared, its exits open so you can walk to the next arena; in the new
   arena they're barriers again. No solid side walls and no side wall splats
   in runs.
5. **Waves.** Each arena fight is a wave set of 2–3 waves.
6. **Reward.** After each cleared wave set, pick one item from three.
7. **Item slots.** 4 slots, one copy of each stat item (duplicates stacked
   into broken builds in the first playtest). An "extra slot" item adds one. Picking an item
   with every slot full means replacing one of them.
8. **Losing.** 3 stocks for the whole run. Your damage % carries from arena to
   arena, so healing items lower it. Lose all 3 stocks and the run ends.
9. **Bomb defusal arenas** (the user's idea, after the first playtest). Docks
   only (`ArenaSet.bombs`; no truck on a rooftop). Some arenas carry a bomb: clear every wave before its timer runs out. Defaults chosen by the lead: ~30% of arenas (never the first,
   seeded per cell so a bomb arena stays one), timer = 45 s + 7 s per enemy + 10 s per wave cleared (was 20 s + 8 s; playtest 5: the 60 s five-enemy bomb blew twice)
   in the wave set, defusing offers one extra item (pick 1 of 4), the map
   marks bomb arenas and the exit hint warns about bombs ahead. Tunable in
   `RunRules` (bomb_*). Timer out (revised after playtest 3, modeled on
   Hero's Kamikazee and Magic Burst in SSBU): a 45-tick glowing fuse whose
   last 12 ticks run in slow motion, then a blast sphere that grows over the
   arena in 24 ticks. It wipes every enemy and the remaining waves, and hits
   the player once when the front arrives: unblockable, 35% at the bomb down
   to 20% at the edge, launched away at 75 degrees (BKB 40, KBG 50). You
   survive at ~70% and lose a stock from ~90%; a dodge timed to the front
   avoids it. The fight then ends with no item reward.
   The bomb is a box truck (`assets/concepts/bomb/`, model
   `assets/models/bomb_truck.glb` from `tools/blender/make_bomb_truck.py`,
   driven by `run/bomb_prop.gd`): doors swing open on wired crates and a
   green timer; the last 10 s turn it red, glow the cargo and shake it; the
   fuse grows a cracked glowing core, then white flash, spiky fireball with
   a shock sphere to the blast reach, smoke and debris, and the burnt wreck
   stays. Visual only (the blast centre and timing are unchanged).
10. **Power cores** (the user's idea, playtest 6; rooftops only,
   `ArenaSet.power_cores`, `RunRules` core_*). In about half the rooftop
   arenas (seeded per cell, never the first) a breakable orb floats in 5 s
   into the fight and drifts over the arena on a looping path. Only the
   player's attacks hit it (one hit per hitbox group per move); 30 damage
   breaks it and gives Overdrive for 12 s (`run/overdrive.tres`: x1.5 damage,
   x1.3 knockback, +20% walk/dash/run/air speed, +15% jumps; golden aura, the
   jetpack burns). It escapes after 20 s or when the arena is cleared. A KO
   ends Overdrive. The HUD shows the core's timer, then the Overdrive bar.
11. **Boss.** A 1v1 boss ends the run; beating it unlocks the boss as a
   playable character. The boss itself is undecided (see Open questions);
   Phase 4 builds the framework with a placeholder fighter.

Rules that follow from it:

- **Pure roguelike for power:** items last one run. Only unlocked characters
  persist (a small versioned save file).
- **One seed per run** picks the arena layouts per grid cell, the waves and
  the item offers, so a run can be replayed from its seed.
- Defaults chosen by the lead (change freely):
  - Arena sets go by grid row: going right stays in the row's set (a
    different layout), going up moves to the next set. Layouts per cell come
    from the seed.
  - Exits: a cleared arena opens right and top, plus the way back (left or
    bottom) to any arena next to it you've visited. The top exit is a gap
    you jump up through; the way down is a drop through the floor gap.
  - Healing, extra stocks and the extra slot are used up when picked and take
    no slot.
  - The boss arena opens after 10 cleared wave sets: the next exit you take
    leads to it. It's an open arena (blast lines on every side), the boss
    gets 2 stocks, KO'd by blast zones like a Smash 1v1.
  - Respawn on a KO: back to the arena's entry point at 0% with respawn
    invincibility; the enemies keep fighting.

## Story (later)

- No story for now (user, Phase 4). Earlier idea, kept for later: told across
  runs (Hades-style), hub between runs, dialogue boxes with portraits.

## Roster

- One fighter for the first playable build (Jax). Each boss you beat becomes
  an unlockable character.

## Input

- **Tap jump on** for the player: flicking the stick up jumps (holding up =
  full hop). Melee's rule: stick Y must go from under 0.2875 to 0.6625+
  within 4 frames, vertical axis only, so rolling from a held run to up
  jumps. Playtested: a slow roll (6+ frames) from run to up-forward misses,
  as in Melee; kept Melee-exact by choice, with no looser rule while moving.
  A slow tilt up never jumps, so up-tilts stay possible. On the
  ledge, stick up is still a getup. Tests and AI have it off unless they opt in.
- **Controller layout by position, like Melee:** right (B) and top (Y) jump,
  left (X) special, bottom (A) attack, L/R triggers and LB shield and
  airdodge, RB grab (Melee's Z). Keyboard: Shift/O shield, L grab.
- **C-stick:** right stick (keyboard T F G H or numpad 8 4 2 6). Smash on
  the ground (charges while A or Z is held), aerial in the air.
- **Smash input:** a flick within 3 frames before or on the attack press.
- Each physical button counts on its own: holding R and pressing L is a new
  dodge press, so Melee-style wavedash out of shield works.
- **Input recorder** (test room): F2 starts and stops recording, F3 replays
  the last one. Recordings are JSON in `user://recordings/` (`last.json` is
  the newest), versioned, logged per tick. Recording starts with a respawn in
  place so a replay begins from the same state. Other fighters (the dummy)
  have their position, facing and percent saved and restored too (version 2).
- Keyboard and standard gamepads now. GameCube controller (via adapter) in a
  later phase: analog triggers, deadzones tuned to GC sticks. All input goes
  through `InputSource`, so this only touches `input/`.

## Online

- Deferred. Keep the habits that make it possible later: fixed tick, frame
  counts, seeded RNG, serializable state. Rollback would need a refactor
  (fixed-point or deterministic collision); accepted trade-off.

## Open questions

- The boss: who it is, its moveset and look (user decides later; Phase 4 uses
  a placeholder fighter).
- Setting, tone and story premise (story is deferred).
