class_name AttackDirector
extends Node
## Crowd coordination with attack tokens: only a few enemies attack at once,
## like CPUs in a 1v4. An enemy's AI asks for a token before it starts an
## attack and gives it back once the attack resolves (its active frames end,
## hit or whiff), when it is hit, or when it is KO'd. The rest space out,
## circle, shield and wait their turn.
##
## Tokens are handed out first come, first served: an enemy that asked
## earlier (and is still asking) goes first, so no single enemy hogs them.
## Elites cost more than one token (EnemyArchetype.token_cost).
##
## One per room, owned by the room (not an autoload). It runs just before the
## room's CombatWorld each physics tick, so asks within a tick are handled in
## fighter_id order and the result is deterministic.

## Tokens shared by all enemies in the room (weighted by token cost).
@export var max_tokens := 3

## Physics ticks run (advanced before the fighters tick).
var tick := 0

## [fighter, cost] for every enemy holding tokens, in the order they got them.
var _holders: Array = []
## [fighter, cost, last tick it asked] for enemies waiting for tokens, oldest first.
var _queue: Array = []


func _ready() -> void:
	process_physics_priority = CombatWorld.PHYSICS_PRIORITY - 1


func _physics_process(_delta: float) -> void:
	step()


## Once per tick, before the fighters: drops holders that were KO'd or freed
## and waiters that stopped asking. Public so tests can drive it.
func step() -> void:
	tick += 1
	_holders = _holders.filter(func(h: Array) -> bool: return _alive(h[0]))
	_queue = _queue.filter(func(q: Array) -> bool: return _alive(q[0]) and q[2] >= tick - 1)


## Asks for `cost` tokens for `f`. True if `f` holds them (now or already).
## A waiter keeps its place in the queue as long as it asks every tick.
func request(f: Fighter, cost: int) -> bool:
	if holds(f):
		return true
	var i := _queue_index(f)
	if i < 0:
		_queue.append([f, cost, tick])
		i = _queue.size() - 1
	else:
		_queue[i][2] = tick
	if i > 0 or used() + cost > max_tokens:
		return false  # someone asked earlier, or not enough free tokens
	_queue.remove_at(i)
	_holders.append([f, cost])
	return true


## Gives back `f`'s tokens (and leaves the queue). Safe to call any time.
func release(f: Fighter) -> void:
	_holders = _holders.filter(func(h: Array) -> bool: return h[0] != f)
	cancel(f)


## Leaves the queue without taking a token.
func cancel(f: Fighter) -> void:
	var i := _queue_index(f)
	if i >= 0:
		_queue.remove_at(i)


func holds(f: Fighter) -> bool:
	for h in _holders:
		if h[0] == f:
			return true
	return false


## Tokens in use (weighted by cost).
func used() -> int:
	var n := 0
	for h in _holders:
		n += h[1]
	return n


## Enemies holding tokens, in the order they got them.
func holders() -> Array[Fighter]:
	var out: Array[Fighter] = []
	for h in _holders:
		out.append(h[0])
	return out


## Enemies waiting for a token.
func waiting() -> int:
	return _queue.size()


## Forget everything (the room cleared its enemies).
func clear() -> void:
	_holders.clear()
	_queue.clear()


func _queue_index(f: Fighter) -> int:
	for i in _queue.size():
		if _queue[i][0] == f:
			return i
	return -1


func _alive(f: Variant) -> bool:
	return is_instance_valid(f) and not (f as Fighter).is_ko()
