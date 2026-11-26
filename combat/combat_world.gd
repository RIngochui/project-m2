class_name CombatWorld
extends Node
## Resolves hits once per physics tick, after every fighter has ticked.
##
## Order: fighters run in _physics_process at the default priority (0);
## this node uses process_physics_priority = PHYSICS_PRIORITY (100), so it
## always runs after them in the same tick. It then reads every fighter's
## active hitboxes and hurtboxes (plain 2D shapes, no physics callbacks),
## collects all hits from that one snapshot, and applies them sorted by
## (attacker id, target id). Results don't depend on node order or frame rate.
##
## Fighters are found through the "fighters" group, limited to this node's
## parent subtree (the room). Fighters with fighter_id < 0 get the next free
## id the first time they're seen; place fixed ids in scenes when it matters.
##
## Put one CombatWorld in every room. Not an autoload.

## Emitted for every hit, in resolution order. `shielded` = it hit a shield.
signal hit_landed(attacker: Fighter, target: Fighter, hitbox: HitboxData, shielded: bool)

const PHYSICS_PRIORITY := 100

## Game-wide combat constants; defaults to Melee's.
@export var rules: CombatRules

## Ticks resolved since this world started.
var tick := 0


func _ready() -> void:
	process_physics_priority = PHYSICS_PRIORITY
	if rules == null:
		rules = CombatRules.new()


func _physics_process(_delta: float) -> void:
	step()


## One tick of hit resolution. Public so tests can call it directly.
func step() -> void:
	tick += 1
	var fighters := fighters_sorted()
	var found: Array = []  # [attacker, target, hitbox]
	for attacker: Fighter in fighters:
		var boxes := attacker.active_hitboxes()
		if boxes.is_empty():
			continue
		for target: Fighter in fighters:
			if target == attacker or target.is_intangible():
				continue
			var h := _first_hit(attacker, target, boxes)
			if h != null:
				found.append([attacker, target, h])
	for hit in found:
		_apply(hit[0], hit[1], hit[2])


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


func _apply(attacker: Fighter, target: Fighter, h: HitboxData) -> void:
	var shielded := target.is_shielding()
	attacker.mark_hit(target.fighter_id, h.group)
	if shielded:
		target.damage_shield((h.damage + h.shield_damage) * rules.shield_damage_mult)
	target.last_hit = {
		"tick": tick,
		"attacker": attacker.fighter_id,
		"move": attacker.current_move.id,
		"move_frame": attacker.state_frame,
		"priority": h.priority,
		"group": h.group,
		"damage": h.damage,
		"shielded": shielded,
	}
	target.hits_taken += 1
	hit_landed.emit(attacker, target, h, shielded)
