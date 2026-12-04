class_name FrameData
extends RefCounted
## Frame data of a MoveData as pure functions, for the training room readout
## (and tests). Frames count from 1 = the press, as in Melee frame data.
##
## Frame advantage (Melee convention): if a move connects on frame H and the
## defender is stunned S frames after hitlag, the attacker acts again on its
## first actionable frame F and the defender on H + S + 1, so
##   advantage = S - (F - 1 - H) = stun - attacker frames left.
## Hitlag freezes both equally and cancels, except a longer victim hitlag
## (electric), passed as `hitlag_diff`. Aerials depend on when they land; the
## readout uses the move's own length for them.


## Active frames as merged inclusive ranges (x = first, y = last), in order.
static func active_ranges(m: MoveData) -> Array[Vector2i]:
	var frames := {}
	for h in m.hitboxes:
		for f in range(h.start, h.end + 1):
			frames[f] = true
	var keys: Array = frames.keys()
	keys.sort()
	var out: Array[Vector2i] = []
	for f: int in keys:
		if not out.is_empty() and out[-1].y == f - 1:
			out[-1].y = f
		else:
			out.append(Vector2i(f, f))
	return out


## First active frame (0 = the move has no hitboxes).
static func startup(m: MoveData) -> int:
	var r := active_ranges(m)
	return r[0].x if not r.is_empty() else 0


## First frame the attacker can act again: IASA, or the frame after the move.
static func first_actionable(m: MoveData) -> int:
	return m.iasa if m.iasa > 0 else m.total_frames + 1


## Frames the attacker still can't act after connecting on `hit_frame`.
## `follow` = the move a connect switches to (MoveData.hit_slot), which starts
## on the first frame after hitlag.
static func frames_left(m: MoveData, hit_frame: int, follow: MoveData = null) -> int:
	if follow != null:
		return first_actionable(follow) - 1
	return maxi(first_actionable(m) - 1 - hit_frame, 0)


## Frame advantage of a hit on move frame `hit_frame` that stuns the defender
## `defender_stun` frames (hitstun, or shieldstun on a shield).
static func advantage(m: MoveData, hit_frame: int, defender_stun: int, follow: MoveData = null,
		hitlag_diff := 0) -> int:
	return defender_stun + hitlag_diff - frames_left(m, hit_frame, follow)


## "5-9, 14-15"; "-" for none.
static func ranges_text(ranges: Array[Vector2i]) -> String:
	if ranges.is_empty():
		return "-"
	var parts := PackedStringArray()
	for r in ranges:
		parts.append(str(r.x) if r.x == r.y else "%d-%d" % [r.x, r.y])
	return ", ".join(parts)


## One-line summary for the readout.
static func describe(m: MoveData) -> String:
	var t := "%s   startup %d   active %s   total %d (FAF %d)" % [m.id, startup(m), ranges_text(active_ranges(m)),
		m.total_frames, first_actionable(m)]
	if m.usable_in_air and not m.usable_on_ground:
		t += "   landing lag %d" % m.landing_lag
		if m.autocancel_before > 0 or m.autocancel_from > 0:
			t += " (autocancel <=%d, >=%d)" % [m.autocancel_before, m.autocancel_from]
	if m.ends_helpless:
		t += "   helpless, landing %d" % m.helpless_landing_lag
	return t
