class_name EnemySpawner
extends RefCounted
## Builds an enemy: the same Fighter scene as the player, with the
## archetype's stats, moveset and team, driven by an EnemyInput. Rooms call
## spawn(); nothing here runs per tick.

const FIGHTER_SCENE := preload("res://fighter/fighter.tscn")


## Adds an enemy of `archetype` under `parent` (the room) at `at`, facing
## `facing`, with fighter_id `id`, fighting `target`. `rng` is the room's
## seeded RandomNumberGenerator; `director` hands out attack tokens.
## The room's CombatWorld ticks it (world_driven), like every fighter.
static func spawn(parent: Node, archetype: EnemyArchetype, at: Vector3, facing: int, id: int,
		target: Fighter, director: AttackDirector, rng: RandomNumberGenerator) -> Fighter:
	var f: Fighter = FIGHTER_SCENE.instantiate()
	f.name = "%s%d" % [archetype.display_name.replace(" ", ""), id]
	f.use_player_input = false
	f.stats = archetype.stats
	f.moveset = archetype.moveset
	f.team = archetype.team
	f.fighter_id = id
	f.facing = facing
	f.body_color = archetype.body_color
	f.position = at
	f.world_driven = true  # only the CombatWorld ticks it, in fighter_id order
	_size_body(f, archetype.height)
	var ai := EnemyInput.new(f, archetype, rng, director)
	ai.target = target
	f.input = ai
	f.add_to_group(&"enemies")
	parent.add_child(f)
	f.spawn_point = at
	EnemyLook.dress(f, archetype)
	return f


## The collision capsule matches the enemy's height (feet at the origin).
## New shapes: the scene's shape is shared with every other fighter.
static func _size_body(f: Fighter, height: float) -> void:
	var col := f.get_node_or_null(^"Collision") as CollisionShape3D
	if col == null:
		return
	var shape := CapsuleShape3D.new()
	shape.radius = EnemyLook.radius_for(height)
	shape.height = height
	col.shape = shape
	col.position = Vector3(0.0, height * 0.5, 0.0)
