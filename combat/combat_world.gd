class_name CombatWorld
extends Node
## Runs every fighter in the room for one tick, then resolves grabs and hits.
##
## Order each physics tick: this node has process_physics_priority =
## PHYSICS_PRIORITY (-100), so it runs before anything else in the room.
##   1. Tick every fighter, sorted by fighter_id (fighters it drives skip their
##      own _physics_process).
##   2. Resolve holds: throws on their release frame, releases when a held
##      fighter's timer ran out. Then place held fighters in front of their grabber.
##   3. Read every fighter's active hitboxes, grab boxes, hurtboxes and shield
##      bubbles (plain 2D shapes, no physics callbacks), collect all hits and
##      catches from that one snapshot, and apply them sorted by
##      (attacker id, target id).
##   4. Blast zones: any fighter past a blast line (BlastZones; the top one
##      only in hitstun or tumble) is KO'd. It counts its respawn delay in its
##      own `ko` state and comes back at its spawn_point, invincible.
## Nothing depends on node order or frame rate. The room's own
## _physics_process runs after this, at priority 0.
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
## Emitted when a fighter crosses a blast line. `exit_point` is its position
## clamped onto the blast rectangle (where the KO effect goes); `side` is
## &"left", &"right", &"bottom" or &"top".
signal fighter_ko(fighter: Fighter, exit_point: Vector3, side: StringName)

const PHYSICS_PRIORITY := -100

## Game-wide combat constants; defaults to Melee's.
@export var rules: CombatRules
## The room's blast lines. Null = nobody can be KO'd. Rooms usually set this
## from their own exported BlastZones.
@export var blast_zones: BlastZones

## Ticks run since this world started.
var tick := 0


func _ready() -> void:
	process_physics_priority = PHYSICS_PRIORITY
	if rules == null:
		rules = CombatRules.new()


func _physics_process(_delta: float) -> void:
	step()


## One gameplay tick: fighters in id order, then holds, then hits. Public so tests can call it.
func step() -> void:
	tick += 1
	var fighters := fighters_sorted()
	for f in fighters:
		f.world_driven = true
		f.rules = rules
		if f.input != null:
			f.tick()
	_resolve_holds(fighters)
	_place_held(fighters)
	_resolve_hits(fighters)
	_place_held(fighters)
	_check_blast_zones(fighters)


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

func _check_blast_zones(fighters: Array[Fighter]) -> void:
	if blast_zones == null:
		return
	for f in fighters:
		if f.is_ko():
			continue
		var side := blast_zones.crossed(f.global_position, f.in_damage_state())
		if side == &"":
			continue
		var at := blast_zones.exit_point(f.global_position)
		f.start_ko()
		fighter_ko.emit(f, at, side)


# --- Holds --------------------------------------------------------------------------------

func _resolve_holds(fighters: Array[Fighter]) -> void:
	for f in fighters:
		var v := f.grabbed_target
		if v == null:
			continue
		if v.grabbed_by != f:
			f.grabbed_target = null
			continue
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
		v.global_position = f.global_position + Vector3(f.facing * f.stats.grab_hold_offset * Fighter.UNIT, 0.0, 0.0)
		v.facing = -f.facing


## Melee throws: knockback with weight rules.throw_weight (100) whatever the
## victim weighs, no hitlag on release, DI applies.
func _apply_throw(thrower: Fighter, victim: Fighter) -> void:
	var m := thrower.current_move
	var h := m.throw_hit
	thrower.throw_pending = false
	thrower.grabbed_target = null
	victim.grabbed_by = null
	var p := floorf(victim.percent) + h.damage
	victim.percent = minf(victim.percent + h.damage, rules.max_percent)
	var kb := Knockback.knockback(rules, p, h.damage, rules.throw_weight, h.knockback_growth, h.base_knockback,
			h.fixed_knockback)
	var angle := Knockback.launch_angle(rules, h.angle, kb, true)
	victim.last_hit = {
		"tick": tick, "attacker": thrower.fighter_id, "move": m.id, "move_frame": thrower.state_frame,
		"priority": 0, "group": 0, "damage": h.damage, "shielded": false, "hitlag": 0,
		"kb": kb, "hitstun": Knockback.hitstun(rules, kb), "angle": angle,
		"launch_angle": Knockback.world_angle(angle, thrower.facing), "di": 0.0, "combo": true,
	}
	victim.take_hit(kb, angle, thrower.facing, 0, h.damage)
	victim.hits_taken += 1
	hit_landed.emit(thrower, victim, h, false)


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
				h.knockback_growth, h.base_knockback, h.fixed_knockback)
		var angle := Knockback.launch_angle(rules, h.angle, kb, target.is_grounded())
		rec.kb = kb
		rec.hitstun = Knockback.hitstun(rules, kb)
		rec.angle = angle
		rec.launch_angle = Knockback.world_angle(angle, attacker.facing)  # replaced after DI
		rec.di = 0.0
		target.last_hit = rec
		target.take_hit(kb, angle, attacker.facing, rec.hitlag, dmg)
	attacker.start_hitlag(Knockback.hitlag(rules, dmg))
	target.hits_taken += 1
	hit_landed.emit(attacker, target, h, shielded)
