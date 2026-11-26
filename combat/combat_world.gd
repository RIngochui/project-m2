class_name CombatWorld
extends Node
## Runs every fighter in the room for one tick, then resolves hits.
##
## Order each physics tick: this node has process_physics_priority =
## PHYSICS_PRIORITY (-100), so it runs before anything else in the room. It
## ticks every fighter itself, sorted by fighter_id (fighters it drives skip
## their own _physics_process), then reads every fighter's active hitboxes and
## hurtboxes (plain 2D shapes, no physics callbacks), collects all hits from
## that one snapshot, and applies them sorted by (attacker id, target id).
## Nothing depends on node order or frame rate. The room's own
## _physics_process (blast zones) runs after this, at priority 0.
##
## A hit (Melee rules, formulas in Knockback): the target gains the damage,
## knockback uses its percent after the hit, both fighters freeze in hitlag,
## then the target launches into hitstun (DI read on its last hitlag frame).
## A shield hit damages the shield and causes hitlag, nothing else yet.
##
## Fighters are found through the "fighters" group, limited to this node's
## parent subtree (the room). Fighters with fighter_id < 0 get the next free
## id the first time they're seen; place fixed ids in scenes when it matters.
##
## Put one CombatWorld in every room. Not an autoload.

## Emitted for every hit, in resolution order. `shielded` = it hit a shield.
signal hit_landed(attacker: Fighter, target: Fighter, hitbox: HitboxData, shielded: bool)

const PHYSICS_PRIORITY := -100

## Game-wide combat constants; defaults to Melee's.
@export var rules: CombatRules

## Ticks run since this world started.
var tick := 0


func _ready() -> void:
	process_physics_priority = PHYSICS_PRIORITY
	if rules == null:
		rules = CombatRules.new()


func _physics_process(_delta: float) -> void:
	step()


## One gameplay tick: fighters in id order, then hits. Public so tests can call it.
func step() -> void:
	tick += 1
	var fighters := fighters_sorted()
	for f in fighters:
		f.world_driven = true
		f.rules = rules
		if f.input != null:
			f.tick()
	_resolve_hits(fighters)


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


func _resolve_hits(fighters: Array[Fighter]) -> void:
	var found: Array = []  # [attacker, target, hitbox, move id, move frame]
	for attacker in fighters:
		var boxes := attacker.active_hitboxes()
		if boxes.is_empty():
			continue
		for target in fighters:
			if target == attacker or target.is_intangible():
				continue
			var h := _first_hit(attacker, target, boxes)
			if h != null:
				found.append([attacker, target, h, attacker.current_move.id, attacker.state_frame])
	# Snapshot first, then apply, so a trade (both hit each other) works.
	for hit in found:
		_apply(hit[0], hit[1], hit[2], hit[3], hit[4])


## The hitbox that hits `target` this frame: the lowest-priority one touching
## a hurtbox whose group hasn't hit this target yet in this move. `boxes` is
## already sorted by priority. One hit per attacker per target per frame.
func _first_hit(attacker: Fighter, target: Fighter, boxes: Array[HitboxData]) -> HitboxData:
	var hurt := target.hurtbox_shapes()
	for h in boxes:
		if attacker.has_hit(target.fighter_id, h.group):
			continue
		var shape := attacker.hitbox_shape(h)
		for s in hurt:
			if shape.overlaps(s):
				return h
	return null


func _apply(attacker: Fighter, target: Fighter, h: HitboxData, move_id: StringName, move_frame: int) -> void:
	var shielded := target.is_shielding()
	attacker.mark_hit(target.fighter_id, h.group)
	var rec := {
		"tick": tick,
		"attacker": attacker.fighter_id,
		"move": move_id,
		"move_frame": move_frame,
		"priority": h.priority,
		"group": h.group,
		"damage": h.damage,
		"shielded": shielded,
		"hitlag": Knockback.hitlag(rules, h.damage, h.hitlag_mult),
	}
	if shielded:
		target.damage_shield((h.damage + h.shield_damage) * rules.shield_damage_mult)
		target.last_hit = rec
		target.start_hitlag(rec.hitlag)
	else:
		# Melee: percent in the formula = floored percent before the hit + damage.
		var p := floorf(target.percent) + h.damage
		target.percent = minf(target.percent + h.damage, rules.max_percent)
		var kb := Knockback.knockback(rules, p, h.damage, target.stats.weight,
				h.knockback_growth, h.base_knockback, h.fixed_knockback)
		var angle := Knockback.launch_angle(rules, h.angle, kb, target.is_grounded())
		rec.kb = kb
		rec.hitstun = Knockback.hitstun(rules, kb)
		rec.angle = angle
		rec.launch_angle = Knockback.world_angle(angle, attacker.facing)  # replaced after DI
		rec.di = 0.0
		target.last_hit = rec
		target.take_hit(kb, angle, attacker.facing, rec.hitlag)
	attacker.start_hitlag(Knockback.hitlag(rules, h.damage))
	target.hits_taken += 1
	hit_landed.emit(attacker, target, h, shielded)
