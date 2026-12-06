class_name CombatWorld
extends Node
## Runs every fighter in the room for one tick, then resolves grabs and hits.
##
## Order each physics tick: this node has process_physics_priority =
## PHYSICS_PRIORITY (-100), so it runs before anything else in the room.
##   1. Tick every fighter, sorted by fighter_id (fighters it drives skip their
##      own _physics_process).
##   2. Resolve holds: finishers (a down throw on an enemy at its finish
##      percent becomes a trap's finisher throw next to an armed Trap, or a
##      ledge finisher at a ledge over a drop), throws on their release frame
##      (a trap finisher hands the held fighter to its trap, a ledge finisher
##      spikes it off the ledge), releases when a held fighter's timer ran
##      out. Then place held fighters in front of their grabber.
##   3. Read every fighter's active hitboxes, grab boxes, hurtboxes and shield
##      bubbles (plain 2D shapes, no physics callbacks), collect all hits and
##      catches from that one snapshot, and apply them sorted by
##      (attacker id, target id).
##   4. Body hits: a fighter launched hard enough (CombatRules.body_hit_min_kb)
##      is a projectile for that launch. Its hurtboxes against everyone
##      else's, from one snapshot, sorted by (body id, target id). Same team
##      is fair game; the fighter who launched it (and its team) is not.
##      The launcher gets the credit (hit_landed, last_hit.attacker).
##   5. Traps (Trap nodes in the room, sorted by trap_id): count their active
##      frames, hold or KO their victims, and fire on tumbling fighters that
##      fly into an armed one.
##   6. KOs: a ledge-finished fighter that fell far enough (or ran out of
##      frames), a fighter that asked for one (a wall splat KO), crossed a blast
##      line (BlastZones; the top one only in hitstun or tumble), crossed a closed
##      SideBarrier in hitstun or tumble, or entered a
##      KillVolume is KO'd. It counts its respawn delay in its own `ko` state
##      and comes back at its spawn_point, invincible.
## Nothing depends on node order or frame rate. The room's own
## _physics_process runs after this, at priority 0.
##
## Slow motion (SlowMotion, off unless the room enables it): each physics
## frame asks `slow_motion` whether to run a tick. Skipped frames run nothing,
## so a slowed fight is the same fight, tick for tick, just stretched over
## more real frames. Systems that must stay in lockstep with the fighters
## (the room's AttackDirector) step on tick_started instead of their own
## _physics_process.
##
## A hit (Melee rules, formulas in Knockback): the target gains the damage,
## knockback uses its percent after the hit, both fighters freeze in hitlag,
## then the target launches into hitstun (DI read on its last hitlag frame).
## A hit on the shield bubble: shield damage, hitlag, shieldstun and pushback
## (or a shield break). A hitbox that misses the bubble but touches a hurtbox
## (the shield has shrunk) is a normal hit: a shield poke. A front guard (riot
## shield, FighterStats.front_guard) only blocks hits from the front (see
## Fighter.blocks). Fighters on the same team (Fighter.team) never hit or grab
## each other.
##
## Fighters are found through the "fighters" group, limited to this node's
## parent subtree (the room). Fighters with fighter_id < 0 get the next free
## id the first time they're seen; place fixed ids in scenes when it matters.
##
## Put one CombatWorld in every room. Not an autoload.

## Emitted for every hit and throw, in resolution order. `shielded` = it hit a shield.
signal hit_landed(attacker: Fighter, target: Fighter, hitbox: HitboxData, shielded: bool)
## Emitted for every KO: a blast line, a kill volume, a wall splat or a trap.
## `exit_point` is where the KO effect goes (on the blast rectangle, in the
## kill volume, at the wall or the trap); `side` is &"left", &"right",
## &"bottom" or &"top", the way the effect reads.
signal fighter_ko(fighter: Fighter, exit_point: Vector3, side: StringName)
## Emitted at the start of every gameplay tick, before any fighter ticks. For
## systems that must skip the same frames as the fighters during slow motion
## (the AttackDirector) and for visual interpolation.
signal tick_started(tick: int)
## A ledge finisher spiked `victim` off a ledge, by `by`. Effects only.
signal ledge_finished(victim: Fighter, by: Fighter)

const PHYSICS_PRIORITY := -100

## Game-wide combat constants; defaults to Melee's.
@export var rules: CombatRules
## The room's blast lines. Null = nobody can be KO'd. Rooms usually set this
## from their own exported BlastZones.
@export var blast_zones: BlastZones

## Ticks run since this world started.
var tick := 0
## Decides, once per physics frame, whether a tick runs (slow motion). Off by
## default; the room enables it. step() itself never checks it.
var slow_motion := SlowMotion.new()

## fighter_id -> the Trap its current throw is a finisher for.
var _trap_throws := {}
## fighter_id -> the Ledge its current throw is a ledge finisher at.
var _ledge_throws := {}
## After each tick: grabber fighter_id -> what its down throw would be now
## (&"trap" or &"ledge"; absent = a plain throw or not holding). Read by
## the FinisherCue (visual only).
var finishers := {}
## Body-hit chain limit (CombatRules.body_hit_chain_max / cooldown): target
## fighter_id -> {"n": body hits counted, "last": tick of the last one,
## "until": immune to body hits before this tick}.
var _body_hit_chain := {}
## Spiked off a ledge: victim fighter_id -> {"y": ledge height, "left": frames
## until the guaranteed KO}.
var _ledge_victims := {}
## This tick's fighters by id.
var _by_id := {}


func _ready() -> void:
	process_physics_priority = PHYSICS_PRIORITY
	if rules == null:
		rules = CombatRules.new()


func _physics_process(_delta: float) -> void:
	if slow_motion.advance():
		step()


## One gameplay tick: fighters in id order, then holds, then hits. Public so tests can call it.
func step() -> void:
	tick += 1
	tick_started.emit(tick)
	var fighters := fighters_sorted()
	_by_id.clear()
	for f in fighters:
		_by_id[f.fighter_id] = f
	for f in fighters:
		f.world_driven = true
		f.rules = rules
		if f.input != null:
			f.tick()
	var traps := traps_sorted()
	_resolve_holds(fighters, traps)
	_place_held(fighters)
	_resolve_hits(fighters)
	_resolve_body_hits(fighters)
	_place_held(fighters)
	for t in traps:
		t.step(self, fighters)
	_tick_ledge_victims()
	_check_kos(fighters)
	_update_finishers(fighters)


## The fighter with `id` this tick, or null (gone, or no such id).
func fighter_by_id(id: int) -> Fighter:
	var f: Fighter = _by_id.get(id)
	return f if f != null and is_instance_valid(f) else null


## KOs `f` now (if it isn't already): it starts its respawn wait and
## fighter_ko fires with the effect at `at`, reading toward `side`.
## Blast lines, kill volumes, wall splats and traps all come through here.
func ko(f: Fighter, at: Vector3, side: StringName) -> void:
	if f.is_ko():
		return
	f.start_ko()
	fighter_ko.emit(f, at, side)


## Fighters in this room, sorted by fighter_id.
func fighters_sorted() -> Array[Fighter]:
	var scope := get_parent() if get_parent() != null else self
	var out: Array[Fighter] = []
	var next_id := 0
	for n in get_tree().get_nodes_in_group(&"fighters"):
		var f := n as Fighter
		if f != null and scope.is_ancestor_of(f):
			out.append(f)
			next_id = maxi(next_id, f.fighter_id + 1)
	for f in out:
		if f.fighter_id < 0:
			f.fighter_id = next_id
			next_id += 1
	out.sort_custom(func(x: Fighter, y: Fighter) -> bool: return x.fighter_id < y.fighter_id)
	return out


# --- Blast zones ----------------------------------------------------------------------

## Traps in this room (the "traps" group), sorted by trap_id, then x, then y.
func traps_sorted() -> Array[Trap]:
	var scope := get_parent() if get_parent() != null else self
	var out: Array[Trap] = []
	for n in get_tree().get_nodes_in_group(&"traps"):
		var t := n as Trap
		if t != null and scope.is_ancestor_of(t):
			out.append(t)
	out.sort_custom(func(a: Trap, b: Trap) -> bool:
		if a.trap_id != b.trap_id:
			return a.trap_id < b.trap_id
		if a.global_position.x != b.global_position.x:
			return a.global_position.x < b.global_position.x
		return a.global_position.y < b.global_position.y)
	return out


func _kill_volumes() -> Array[KillVolume]:
	var scope := get_parent() if get_parent() != null else self
	var out: Array[KillVolume] = []
	for n in get_tree().get_nodes_in_group(&"kill_volumes"):
		var v := n as KillVolume
		if v != null and scope.is_ancestor_of(v):
			out.append(v)
	out.sort_custom(func(a: KillVolume, b: KillVolume) -> bool:
		if a.global_position.x != b.global_position.x:
			return a.global_position.x < b.global_position.x
		return a.global_position.y < b.global_position.y)
	return out


func _side_barriers() -> Array[SideBarrier]:
	var out: Array[SideBarrier] = []
	for n in get_tree().get_nodes_in_group(&"side_barriers"):
		var b := n as SideBarrier
		if b != null and not b.open:
			out.append(b)
	return out


## Wall splat KOs (Fighter.ko_request), blast lines, side barriers (a fighter
## in hitstun or tumble past a closed one), then kill volumes.
func _check_kos(fighters: Array[Fighter]) -> void:
	var volumes := _kill_volumes()
	var barriers := _side_barriers()
	for f in fighters:
		if f.is_ko():
			continue
		var pos := f.global_position
		if f.ko_request != &"":
			ko(f, pos + Vector3(0.0, 0.7, 0.0), f.ko_request)
			continue
		if blast_zones != null:
			var side := blast_zones.crossed(pos, f.in_damage_state())
			if side != &"":
				ko(f, blast_zones.exit_point(pos), side)
				continue
		if _barrier_ko(f, pos, barriers):
			continue
		for v in volumes:
			if v.contains(pos, f.in_damage_state()):
				ko(f, v.exit_point(pos), v.side)
				break


## KOs `f` if it's in hitstun or tumble past a closed side barrier. The
## effect goes on the barrier line, reading toward its side.
func _barrier_ko(f: Fighter, pos: Vector3, barriers: Array[SideBarrier]) -> bool:
	if not f.in_damage_state() or f.barrier_ko_side == 0:
		return false  # only a launch the zap rule sent through (never a carry or a throw from past it)
	for b in barriers:
		if b.side == f.barrier_ko_side and b.covers(pos.y) and b.is_past(pos):
			ko(f, Vector3(b.line_x(), pos.y + 0.7, 0.0), &"left" if b.side < 0 else &"right")
			return true
	return false


# --- Holds --------------------------------------------------------------------------------

func _resolve_holds(fighters: Array[Fighter], traps: Array[Trap]) -> void:
	for id in _trap_throws.keys():
		var g := fighter_by_id(id)
		var t: Trap = _trap_throws[id]
		if g == null or g.state != &"throw" or g.current_move != t.finisher:
			_trap_throws.erase(id)
	for id in _ledge_throws.keys():
		var g := fighter_by_id(id)
		if g == null or g.state != &"throw" or g.current_move != ledge_finisher():
			_ledge_throws.erase(id)
	for f in fighters:
		var v := f.grabbed_target
		var wants_finisher := f.down_throw_started
		f.down_throw_started = false
		if v == null:
			continue
		if v.grabbed_by != f:
			f.grabbed_target = null
			continue
		if wants_finisher and f.state == &"throw":
			_start_finisher(f, v, traps)
		if f.throw_pending:
			_apply_throw(f, v)
		elif v.wants_release and f.state != &"throw":
			# Hold timer ran out: both slide apart (grabber back, victim forward).
			f.release_from_grab(-f.facing * f.stats.grab_release_speed)
			v.release_from_grab(f.facing * v.stats.grab_release_speed)


## Held fighters sit grab_hold_offset in front of their grabber, facing it.
func _place_held(fighters: Array[Fighter]) -> void:
	for f in fighters:
		var v := f.grabbed_target
		if v == null or v.grabbed_by != f:
			continue
		var at := f.global_position + Vector3(f.facing * f.stats.grab_hold_offset * f.body_scale() * Fighter.UNIT, 0.0, 0.0)
		# Never hold someone past a closed side barrier (they'd be thrown from
		# outside it): keep them on the inside line.
		for b in _side_barriers():
			if b.covers(at.y) and (at.x - b.limit_x()) * b.side > 0.0:
				at.x = b.limit_x()
		v.global_position = at
		v.facing = -f.facing


## A down throw just started: if a trap can take the held fighter (see
## _finisher_trap), the grabber turns toward it and plays its finisher throw
## instead; else if it stands at a kill ledge (see _finisher_ledge), it turns
## toward the drop and plays the ledge finisher. Otherwise the down throw
## goes on unchanged.
func _start_finisher(grabber: Fighter, victim: Fighter, traps: Array[Trap]) -> void:
	var trap := _finisher_trap(grabber, victim, traps)
	if trap != null:
		var dx := trap.global_position.x - grabber.global_position.x
		var dir := grabber.facing if absf(dx) < 0.01 else int(signf(dx))
		_trap_throws[grabber.fighter_id] = trap
		grabber.start_trap_throw(trap.finisher, dir)
		return
	var ledge := _finisher_ledge(grabber, victim)
	if ledge != null:
		_ledge_throws[grabber.fighter_id] = ledge
		grabber.start_trap_throw(ledge_finisher(), ledge.facing_out)


func _update_finishers(fighters: Array[Fighter]) -> void:
	finishers.clear()
	for f in fighters:
		if f.state == &"grab_hold":
			var k := finisher_kind(f)
			if k != &"":
				finishers[f.fighter_id] = k


## What a down throw by `grabber` would turn into right now: &"trap",
## &"ledge" or &"" (a plain down throw). Read-only.
func finisher_kind(grabber: Fighter) -> StringName:
	var v := grabber.grabbed_target
	if v == null or v.grabbed_by != grabber or grabber.state != &"grab_hold":
		return &""
	if _finisher_trap(grabber, v, traps_sorted()) != null:
		return &"trap"
	if _finisher_ledge(grabber, v) != null:
		return &"ledge"
	return &""


## The armed trap that can take `victim` held by `grabber` (see
## Trap.can_take); the range center nearest the victim wins. Null = none.
func _finisher_trap(grabber: Fighter, victim: Fighter, traps: Array[Trap]) -> Trap:
	var best: Trap = null
	var best_d := INF
	for t in traps:
		if t.finisher == null or not t.can_take(victim, grabber):
			continue
		var d := absf(t.range_rect().get_center().x - victim.global_position.x)
		if d < best_d:
			best = t
			best_d = d
	return best


## The grabber/victim pair at a kill ledge: the victim is an enemy at or past
## its ledge_finish_percent, the grabber stands on the ledge's floor within
## rules.ledge_finish_reach of the corner, and nothing solid is under the drop
## down to the bottom blast line. The nearest ledge wins. Null = none.
func _finisher_ledge(grabber: Fighter, victim: Fighter) -> Ledge:
	var at := victim.stats.ledge_finish_percent if victim.stats != null else -1.0
	if victim.team < 0 or victim.is_ko() or at < 0.0 or victim.percent < at or not grabber.is_inside_tree():
		return null
	var p := grabber.global_position
	var best: Ledge = null
	var best_d := INF
	for l: Ledge in get_tree().get_nodes_in_group(&"ledges"):
		var lp := l.global_position
		var inward := (lp.x - p.x) * l.facing_out  # >= 0: the grabber is on the floor side
		if inward < -0.05 or inward > rules.ledge_finish_reach or absf(p.y - lp.y) > 0.3:
			continue
		if inward < best_d and _drop_clear(grabber, l):
			best = l
			best_d = inward
	return best


## True if a fighter put past `l` would fall to the bottom blast line without
## landing on solid ground (layer 1). Platforms don't count.
func _drop_clear(f: Fighter, l: Ledge) -> bool:
	var x := l.global_position.x + l.facing_out * rules.ledge_finish_out
	var top := l.global_position.y - 0.05
	var bottom := blast_zones.bottom if blast_zones != null else top - 100.0
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, top, 0.0), Vector3(x, bottom, 0.0), 1)
	return f.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## The ledge finisher throw (rules.ledge_finisher, or the trap throw).
func ledge_finisher() -> MoveData:
	return rules.ledge_finisher if rules.ledge_finisher != null else Trap.DEFAULT_FINISHER


## Melee throws: knockback with weight rules.throw_weight (100) whatever the
## victim weighs, no hitlag on release, DI applies. A trap finisher's release
## hands the victim to its trap instead (if the trap is still armed; if not,
## the finisher's own throw_hit is a plain throw).
func _apply_throw(thrower: Fighter, victim: Fighter) -> void:
	var m := thrower.current_move
	var h := m.throw_hit
	thrower.throw_pending = false
	thrower.grabbed_target = null
	victim.grabbed_by = null
	var trap: Trap = _trap_throws.get(thrower.fighter_id)
	_trap_throws.erase(thrower.fighter_id)
	if trap != null and trap.finisher == m and trap.can_fire(victim):
		trap.fire(victim, thrower, self)
		return
	var ledge: Ledge = _ledge_throws.get(thrower.fighter_id)
	_ledge_throws.erase(thrower.fighter_id)
	if ledge != null and is_instance_valid(ledge) and m == ledge_finisher() and not victim.is_ko():
		_ledge_finish(thrower, victim, ledge)
		return
	if h == null:
		victim.release_from_grab(thrower.facing * victim.stats.grab_release_speed)
		return
	var dmg := h.damage * thrower.stats.damage_dealt_mult
	var p := floorf(victim.percent) + dmg
	victim.percent = minf(victim.percent + dmg, rules.max_percent)
	var kb := Knockback.knockback(rules, p, dmg, rules.throw_weight, h.knockback_growth, h.base_knockback,
			h.fixed_knockback) * thrower.stats.knockback_dealt_mult
	var angle := Knockback.launch_angle(rules, h.angle, kb, true)
	victim.last_hit = {
		"tick": tick, "attacker": thrower.fighter_id, "move": m.id, "move_frame": thrower.state_frame,
		"priority": 0, "group": 0, "damage": dmg, "shielded": false, "hitlag": 0,
		"kb": kb, "hitstun": Knockback.hitstun(rules, kb), "angle": angle,
		"launch_angle": Knockback.world_angle(angle, thrower.facing), "di": 0.0, "combo": true,
	}
	victim.take_hit(kb, angle, thrower.facing, 0, dmg)
	if kb >= rules.body_hit_min_kb:
		victim.start_body_launch(thrower.fighter_id)
	victim.hits_taken += 1
	hit_landed.emit(thrower, victim, h, false)


## The ledge finisher's release: the victim is put just past the ledge, level
## with the floor, takes the damage and a straight-down spike, and is KO'd once
## it falls rules.ledge_finish_drop under the ledge (or after
## rules.ledge_finish_ko_frames): the KO is guaranteed.
func _ledge_finish(thrower: Fighter, victim: Fighter, ledge: Ledge) -> void:
	var lp := ledge.global_position
	victim.global_position = Vector3(lp.x + ledge.facing_out * rules.ledge_finish_out, lp.y + 0.1, 0.0)
	var dmg := rules.ledge_finish_damage
	var kb := rules.ledge_finish_knockback
	var dir := ledge.facing_out
	victim.percent = minf(victim.percent + dmg, rules.max_percent)
	victim.last_hit = {
		"tick": tick, "attacker": thrower.fighter_id, "move": &"ledge_finisher", "move_frame": thrower.state_frame,
		"priority": 0, "group": 0, "damage": dmg, "shielded": false, "hitlag": rules.ledge_finish_hitlag,
		"kb": kb, "hitstun": Knockback.hitstun(rules, kb), "angle": 270.0,
		"launch_angle": Knockback.world_angle(270.0, dir), "di": 0.0, "combo": true, "env": true,
	}
	victim.take_hit(kb, 270.0, dir, rules.ledge_finish_hitlag, dmg)
	victim.hits_taken += 1
	_ledge_victims[victim.fighter_id] = {"y": lp.y, "left": rules.ledge_finish_ko_frames}
	var h := HitboxData.new()
	h.damage = dmg
	h.angle = 270
	h.base_knockback = kb
	hit_landed.emit(thrower, victim, h, false)
	ledge_finished.emit(victim, thrower)


## Spiked victims: KO once they're far enough under their ledge or out of
## frames. One that was KO'd some other way (a kill volume) is dropped.
func _tick_ledge_victims() -> void:
	for id in _ledge_victims.keys():
		var v := fighter_by_id(id)
		var rec: Dictionary = _ledge_victims[id]
		if v == null or v.is_ko():
			_ledge_victims.erase(id)
			continue
		rec.left -= 1
		if rec.left <= 0 or v.global_position.y < rec.y - rules.ledge_finish_drop:
			_ledge_victims.erase(id)
			ko(v, v.global_position + Vector3(0.0, 0.7, 0.0), &"bottom")


# --- Hits and catches ------------------------------------------------------------------------

func _resolve_hits(fighters: Array[Fighter]) -> void:
	var found: Array = []  # [attacker, target, hitbox, move id, move frame]
	var caught: Array = []  # [grabber, target]
	for attacker in fighters:
		var boxes := attacker.active_hitboxes()
		if boxes.is_empty():
			continue
		var hit_boxes: Array[HitboxData] = []
		var grab_boxes: Array[HitboxData] = []
		for h in boxes:
			if h.is_grab:
				grab_boxes.append(h)
			else:
				hit_boxes.append(h)
		var held := attacker.grabbed_target
		for target in fighters:
			if target == attacker or target.is_intangible() or attacker.same_team(target):
				continue
			if held != null and target != held:
				continue  # a pummel or throw only touches the held fighter
			var h := _first_hit(attacker, target, hit_boxes, true)
			if h != null:
				found.append([attacker, target, h, attacker.current_move.id, attacker.state_frame])
			elif not grab_boxes.is_empty() and target.can_be_grabbed() \
					and _first_hit(attacker, target, grab_boxes, false) != null:
				caught.append([attacker, target])
	# Snapshot first, then apply, so a trade (both hit each other) works.
	for hit in found:
		_apply(hit[0], hit[1], hit[2], hit[3], hit[4])
	for c in caught:
		var g: Fighter = c[0]
		var t: Fighter = c[1]
		if g.is_attacking() and g.hitlag_frames == 0 and t.can_be_grabbed():
			g.start_grab(t)


## The box that touches `target` this frame: the lowest-priority one touching
## a hurtbox (or, with `shield`, landing on the target's shield; see
## Fighter.blocks) whose group hasn't hit this target yet in this move.
## `boxes` is sorted by priority.
func _first_hit(attacker: Fighter, target: Fighter, boxes: Array[HitboxData], shield: bool) -> HitboxData:
	if boxes.is_empty():
		return null
	var hurt := target.hurtbox_shapes()
	var from_x := attacker.global_position.x / Fighter.UNIT
	for h in boxes:
		if attacker.has_hit(target.fighter_id, h.group):
			continue
		var shape := attacker.hitbox_shape(h)
		if shield and target.blocks(shape, from_x):
			return h
		for s in hurt:
			if shape.overlaps(s):
				return h
	return null


func _apply(attacker: Fighter, target: Fighter, h: HitboxData, move_id: StringName, move_frame: int) -> void:
	var shielded := target.blocks(attacker.hitbox_shape(h), attacker.global_position.x / Fighter.UNIT)
	# Training combo counter: the target was still stunned (or held) when this landed.
	var combo := not shielded and (target.is_stunned() or target.grabbed_by == attacker)
	attacker.mark_hit(target.fighter_id, h.group)
	attacker.note_connect()
	# Damage dealt, after smash charge. Knockback, hitlag and shield effects use it.
	var dmg := h.damage * attacker.damage_scale()
	var rec := {
		"tick": tick,
		"attacker": attacker.fighter_id,
		"move": move_id,
		"move_frame": move_frame,
		"priority": h.priority,
		"group": h.group,
		"damage": dmg,
		"shielded": shielded,
		"hitlag": Knockback.hitlag(rules, dmg, h.hitlag_mult),
		"combo": combo,
	}
	if target.grabbed_by == attacker:
		# Pummel: damage and hitlag only, the target stays held.
		target.percent = minf(target.percent + dmg, rules.max_percent)
		target.last_hit = rec
		target.start_hitlag(rec.hitlag)
	elif shielded:
		target.damage_shield((dmg + h.shield_damage) * rules.shield_damage_mult)
		target.last_hit = rec
		target.take_shield_hit(dmg, attacker.global_position.x, rec.hitlag)
		if attacker.is_grounded():
			var away := 1.0 if attacker.global_position.x >= target.global_position.x else -1.0
			attacker.vel.x = away * (dmg * rules.attacker_push_mult + rules.attacker_push_add)
	else:
		# Melee: percent in the formula = floored percent before the hit + damage.
		var p := floorf(target.percent) + dmg
		target.percent = minf(target.percent + dmg, rules.max_percent)
		var kb := Knockback.knockback(rules, p, dmg, target.stats.weight,
				h.knockback_growth, h.base_knockback, h.fixed_knockback) * attacker.stats.knockback_dealt_mult
		var angle := Knockback.launch_angle(rules, h.angle, kb, target.is_grounded())
		rec.kb = kb
		rec.hitstun = Knockback.hitstun(rules, kb)
		rec.angle = angle
		var dir := -attacker.facing if h.reverse else attacker.facing
		rec.launch_angle = Knockback.world_angle(angle, dir)  # replaced after DI
		rec.di = 0.0
		target.last_hit = rec
		target.take_hit(kb, angle, dir, rec.hitlag, dmg)
		if kb >= rules.body_hit_min_kb:
			target.start_body_launch(attacker.fighter_id)
	attacker.start_hitlag(Knockback.hitlag(rules, dmg))
	target.hits_taken += 1
	hit_landed.emit(attacker, target, h, shielded)


# --- Body hits (launched fighters) ------------------------------------------------------------

## Launched fighters (Fighter.is_body_projectile) hit whoever they fly into:
## everyone touching them is collected from one snapshot, then applied in
## (body id, target id) order, each target at most once per tick and once per
## launch. Not hit: the launcher, the launcher's team, intangible or KO'd
## fighters, and anyone this launch already hit.
func _resolve_body_hits(fighters: Array[Fighter]) -> void:
	var found: Array = []  # [body, target, speed]
	for body in fighters:
		if not body.is_body_projectile():
			continue
		var launcher := fighter_by_id(body.body_launcher_id)
		var shapes := body.hurtbox_shapes()
		for target in fighters:
			if target == body or target.fighter_id == body.body_launcher_id or target.is_intangible() \
					or target.is_ko() or target.fighter_id in body.body_hit_ids or body_hit_immune(target):
				continue
			if launcher != null and launcher.same_team(target):
				continue
			if _shapes_touch(shapes, target.hurtbox_shapes()):
				found.append([body, target, body.launch_vel.length()])
	var hit := {}
	for f in found:
		var target: Fighter = f[1]
		if hit.has(target.fighter_id):
			continue
		hit[target.fighter_id] = true
		_apply_body_hit(f[0], target, f[2])


## True while `f` is in its body-hit cooldown (it took body_hit_chain_max
## body hits): launched fighters pass through it.
func body_hit_immune(f: Fighter) -> bool:
	var rec: Dictionary = _body_hit_chain.get(f.fighter_id, {})
	return not rec.is_empty() and tick < int(rec.until)


## Counts a body hit on `f`; the body_hit_chain_max-th starts its cooldown.
func _count_body_hit(f: Fighter) -> void:
	var rec: Dictionary = _body_hit_chain.get(f.fighter_id, {"n": 0, "last": -1000000, "until": 0})
	if tick - int(rec.last) > rules.body_hit_cooldown:
		rec.n = 0
	rec.n = int(rec.n) + 1
	rec.last = tick
	if int(rec.n) >= rules.body_hit_chain_max:
		rec.n = 0
		rec.until = tick + rules.body_hit_cooldown
	_body_hit_chain[f.fighter_id] = rec


static func _shapes_touch(a: Array[CombatShape], b: Array[CombatShape]) -> bool:
	for s in a:
		for t in b:
			if s.overlaps(t):
				return true
	return false


## One body hit: damage and knockback from the body's launch `speed`
## (CombatRules body_hit_*), sent along the body's horizontal travel. A shield
## (or a front guard facing the body) blocks it like an attack. Hitlag on
## both; the body slows down and keeps flying. The victim can become a
## projectile too (same launcher, never hitting this body back).
func _apply_body_hit(body: Fighter, target: Fighter, speed: float) -> void:
	var r := rules
	var credit := fighter_by_id(body.body_launcher_id)
	if credit == null:
		credit = body
	var dmg := clampf(speed * r.body_hit_damage_per_speed, r.body_hit_damage_min, r.body_hit_damage_max)
	var h := HitboxData.new()
	h.damage = dmg
	h.angle = r.body_hit_angle
	h.base_knockback = speed * r.body_hit_base_per_speed
	h.knockback_growth = r.body_hit_growth
	var from_x := body.global_position.x / Fighter.UNIT
	var shielded := false
	for s in body.hurtbox_shapes():
		if target.blocks(s, from_x):
			shielded = true
			break
	var dir := int(signf(body.launch_vel.x))
	if dir == 0:
		dir = 1 if target.global_position.x >= body.global_position.x else -1
	var hitlag := Knockback.hitlag(r, dmg)
	var rec := {
		"tick": tick, "attacker": credit.fighter_id, "move": &"body_hit", "move_frame": 0,
		"priority": 0, "group": 0, "damage": dmg, "shielded": shielded, "hitlag": hitlag,
		"combo": not shielded and target.is_stunned(), "body": body.fighter_id, "env": true,
	}
	if shielded:
		target.damage_shield(dmg * r.shield_damage_mult)
		target.last_hit = rec
		target.take_shield_hit(dmg, body.global_position.x, hitlag)
	else:
		var p := floorf(target.percent) + dmg
		target.percent = minf(target.percent + dmg, r.max_percent)
		var kb := Knockback.knockback(r, p, dmg, target.stats.weight, h.knockback_growth, h.base_knockback, 0.0)
		var angle := Knockback.launch_angle(r, h.angle, kb, target.is_grounded())
		rec.kb = kb
		rec.hitstun = Knockback.hitstun(r, kb)
		rec.angle = angle
		rec.launch_angle = Knockback.world_angle(angle, dir)
		rec.di = 0.0
		target.last_hit = rec
		target.take_hit(kb, angle, dir, hitlag, dmg)
		if kb >= r.body_hit_min_kb:
			var skip: Array[int] = [body.fighter_id]
			target.start_body_launch(body.body_launcher_id, skip)
	body.on_body_hit(target.fighter_id, hitlag, shielded)
	_count_body_hit(target)
	target.hits_taken += 1
	hit_landed.emit(credit, target, h, shielded)
