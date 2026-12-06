"""Summarizes a recorded playtest (PlaytestLog, launched with `-- --record`).

Usage, from the project root:
    python tools/playtest_report.py            # newest session in playtests/
    python tools/playtest_report.py <folder>   # a specific session folder
    python tools/playtest_report.py --all      # every session, one after another

Prints, per run: result, how far it got, each stock lost (where, at what
%, who hit last), damage taken by enemy and move, damage dealt by move,
time and damage per wave as waves cleared grows, items offered and picked,
barrier zaps, and how the player spent their time (states from samples).
"""
import collections
import json
import os
import sys

ROOT = os.path.join(os.path.dirname(__file__), "..", "playtests")
FPS = 60.0


def load(folder):
    path = os.path.join(folder, "events.jsonl")
    events = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                events.append(json.loads(line))
    return events


def split_runs(events):
    runs, cur = [], None
    for e in events:
        if e["e"] == "run_start":
            cur = {"start": e, "events": []}
            runs.append(cur)
        elif cur is not None:
            cur["events"].append(e)
    return runs


def secs(frames):
    return "%d:%02d" % divmod(int(frames / FPS), 60)


def report_run(n, run):
    ev = run["events"]
    s = run["start"]
    over = next((e for e in ev if e["e"] == "run_over"), None)
    last_f = ev[-1]["f"] if ev else 0
    print("\n=== Run %d  seed %s  %s" % (n, s.get("seed"), s.get("character")))
    if over:
        print("Result: %s after %s | waves %d, sets %d, enemies KO'd %d | items %s" % (
            over["result"].upper(), secs(over["frames"]), over["waves_cleared"], over["sets_cleared"],
            over["enemies_kod"], ", ".join(over["items"]) or "-"))
    else:
        print("Unfinished (quit) after %s" % secs(last_f))

    deaths = [e for e in ev if e["e"] == "ko" and e["who"] == "player"]
    print("\nStocks lost: %d" % len(deaths))
    for d in deaths:
        print("  %s  %-7s at %5.1f%%  last hit by %-14s (stocks left %s)" % (
            secs(d["f"]), d["side"], d["percent"], d["last_hit_by"] or "-", d["stocks"]))

    taken = collections.Counter()
    taken_n = collections.Counter()
    dealt = collections.Counter()
    dealt_n = collections.Counter()
    shielded = 0
    for e in ev:
        if e["e"] != "hit":
            continue
        if e["to"] == "player":
            if e["shield"]:
                shielded += 1
                continue
            k = "%s / %s" % (e["by"], e["move"])
            taken[k] += e["damage"]
            taken_n[k] += 1
        elif e["by"] == "player":
            dealt[e["move"]] += e["damage"]
            dealt_n[e["move"]] += 1
    print("\nDamage taken (top 8), %d hits shielded:" % shielded)
    for k, v in taken.most_common(8):
        print("  %-36s %6.1f%% in %3d hits" % (k, v, taken_n[k]))
    print("\nDamage dealt by move (top 10):")
    for k, v in dealt.most_common(10):
        print("  %-20s %6.1f%% in %3d hits" % (k, v, dealt_n[k]))

    waves = [e for e in ev if e["e"] == "wave_end"]
    starts = {(e["f"]): e for e in ev if e["e"] == "wave"}
    if waves:
        print("\nWaves (time / damage taken):")
        wave_starts = [e for e in ev if e["e"] == "wave"]
        for i, w in enumerate(waves):
            ws = wave_starts[i] if i < len(wave_starts) else {}
            print("  after %3s cleared  %-38s %5s  %5.1f%%" % (
                ws.get("waves_cleared", "?"), ",".join(ws.get("enemies", []))[:38], secs(w["frames"]),
                w["damage_taken"]))

    picks = [e for e in ev if e["e"] == "choose"]
    offers = [e for e in ev if e["e"] == "offer"]
    if offers:
        print("\nItems:")
        for o, p in zip(offers, picks):
            print("  offered %-50s took %s%s" % (", ".join(o["items"]), p["item"] or "(skipped)",
                                               "" if p["replace"] < 0 else " (replaced slot %d)" % (p["replace"] + 1)))

    armed = [e for e in ev if e["e"] == "bomb_armed"]
    if armed:
        defused = [e for e in ev if e["e"] == "bomb_defused"]
        boom = [e for e in ev if e["e"] == "bomb_exploded"]
        spare = ", ".join("%s of %s left" % (secs(d["frames_left"]), secs(d["of"])) for d in defused)
        print("\nBombs: %d armed, %d defused (%s), %d exploded%s" % (
            len(armed), len(defused), spare or "-", len(boom),
            "" if not boom else " (wave %d, %d enemies left)" % (boom[-1]["wave"], boom[-1]["enemies_left"])))

    cores = [e for e in ev if e["e"] == "core_spawned"]
    if cores:
        broke = [e for e in ev if e["e"] == "core_broken"]
        gone = [e for e in ev if e["e"] == "core_escaped"]
        print("\nPower cores: %d appeared, %d broken (%s), %d escaped (%s)" % (
            len(cores), len(broke), ", ".join("after %s" % secs(b["after"]) for b in broke) or "-",
            len(gone), ", ".join("%.0f hp left" % g["hp_left"] for g in gone) or "-"))

    techs = [e for e in ev if e["e"] == "tech"]
    if techs:
        by = collections.Counter("%s %s after %s" % (t["who"], t["kind"], t["last_move"] or "?") for t in techs)
        print("\nTechs: " +", ".join("%s x%d" % (k, v) for k, v in by.most_common(8)))
    air_grabs = sum(1 for e in ev if e["e"] == "grabbed" and e["airborne"] and e["who"] != "player")
    if air_grabs:
        print("Air regrabs: %d" % air_grabs)

    zaps = [e for e in ev if e["e"] == "player_barrier"]
    traps = [e for e in ev if e["e"] == "trap"]
    enemy_kos = collections.Counter(e["side"] for e in ev if e["e"] == "ko" and e["who"] != "player")
    print("\nPlayer barrier zaps: %d (KO %d) | trap fires: %d | enemy KOs by side: %s" % (
        len(zaps), sum(1 for z in zaps if z["ko"]), len(traps), dict(enemy_kos)))

    states = collections.Counter(e["state"] for e in ev if e["e"] == "sample" and e["phase"] == "fight")
    total = sum(states.values())
    if total:
        print("\nTime in fights by state (samples):")
        print("  " + ", ".join("%s %d%%" % (k, 100 * v / total) for k, v in states.most_common(10)))


def report(folder):
    events = load(folder)
    print("##### %s" % os.path.basename(os.path.normpath(folder)))
    runs = split_runs(events)
    if not runs:
        print("(no runs recorded)")
    for i, r in enumerate(runs, 1):
        report_run(i, r)
    print()


def main():
    if not os.path.isdir(ROOT) and len(sys.argv) < 2:
        print("No playtests/ folder yet. Launch with: godot --path . -- --record")
        return
    if len(sys.argv) > 1 and sys.argv[1] != "--all":
        report(sys.argv[1])
        return
    sessions = sorted(d for d in os.listdir(ROOT) if os.path.isfile(os.path.join(ROOT, d, "events.jsonl")))
    if not sessions:
        print("No sessions in playtests/.")
        return
    for d in (sessions if "--all" in sys.argv else sessions[-1:]):
        report(os.path.join(ROOT, d))


if __name__ == "__main__":
    main()
