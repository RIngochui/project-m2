---
name: phase
description: Work through a phase of the Project M² roadmap in docs/PHASES.md, one milestone at a time, or report progress.
argument-hint: "[phase-number | status]"
disable-model-invocation: true
---

You are the lead (see `AGENTS.md`). The user ran `/phase $ARGUMENTS`.

## If the argument is empty or `status`

Read `docs/PHASES.md` and report, in a few lines: which phase is current, how many boxes are ticked in it, the next unticked milestone, and any **Decide** items waiting on the user. Change nothing.

## If the argument is a phase number

1. **Read** `docs/PHASES.md` (the section for phase $ARGUMENTS), `CLAUDE.md`, `AGENTS.md` and `docs/DESIGN.md`.
   - One-time housekeeping: if `CLAUDE.md` or `AGENTS.md` doesn't mention `docs/PHASES.md`, add a line to each saying it's the roadmap and progress tracker, and that `/phase <number>` works through it. Keep the short phase summary in `AGENTS.md`, but make sure it matches `docs/PHASES.md`.
2. **Check order.** If an earlier phase has unticked milestones, list them and ask the user whether to finish those first or continue anyway. Wait for the answer.
3. **Pick the next unticked milestone** in this phase, top to bottom.
   - If it's a **Decide** item: ask the user the questions needed to settle it (use multiple-choice questions where possible), record the answer in `docs/DESIGN.md`, tick it, and continue to the next milestone.
   - If it's an **Art (you)** item: don't do it. Tell the user what's needed (models, animation names from the blender-pipeline convention) and skip to the next milestone that doesn't depend on it.
4. **Plan briefly.** Tell the user in 2–4 lines what you'll build for this milestone and which agents you'll use (per `AGENTS.md`). Then start; don't wait for approval unless the milestone is ambiguous.
5. **Build.** Delegate to the owning subagents. For mechanics, have `test-runner` (or the owner) write the scripted test first, then implement until it passes. Follow every hard rule in `CLAUDE.md`.
6. **Verify.** Run `tools/run_tests.sh`. Don't tick anything unless it reports `total failed: 0`.
7. **Record.**
   - Tick the milestone in `docs/PHASES.md`.
   - Update "Current phase" in `CLAUDE.md` if it changed.
   - If a design decision changed, update `docs/DESIGN.md`.
   - Commit with a message like `Phase 2: hitstop scaled by damage`. Don't push unless the user asks.
8. **Continue or stop.**
   - Continue to the next milestone if it's small and clearly specified.
   - **Stop** at any **(playtest)** milestone, at any **Decide** item you can't settle without the user, when about three milestones are done in this run, or when something fails twice. When you stop, tell the user what was done, what to try in the game (exact controls), and which stats in which files to adjust if it feels off.

When every milestone in the phase is ticked, check its **Done when** line with the user. Mark the phase done only once they agree, then tell them to run `/phase <next number>`.

Never mark a playtest milestone done yourself. Only the user can say movement or combat feels right.
