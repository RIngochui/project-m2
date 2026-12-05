class_name WavePlan
extends RefCounted
## Builds a wave set (one arena fight) from the run rules, the number of
## waves the run has cleared, and a seeded RNG. Same inputs = same waves.
## Difficulty follows waves cleared, never the arena's place on the map, so
## backtracking can't farm easy fights: bigger budgets, new types unlocking
## (WaveEntry.min_waves), and archetype copies with more aggression, faster
## reactions and better DI and teching. Waves inside a set count too: the
## second wave of a set is built as if the first were already cleared.


## A wave set: an array of waves, each an Array[EnemyArchetype].
static func build(rules: RunRules, waves_cleared: int, rng: RandomNumberGenerator) -> Array:
	var count := rules.waves_late if waves_cleared >= rules.late_from_waves else rules.waves_early
	var waves: Array = []
	for w in count:
		var level := waves_cleared + w
		var budget := rules.budget_base + rules.budget_per_wave * level
		if w == count - 1:
			budget += rules.last_wave_bonus
		waves.append(_wave(rules, level, budget, rng))
	return waves


## Fills one wave: picks affordable entries by weight until the budget or the
## size cap runs out. Always at least one enemy (the cheapest that's unlocked).
static func _wave(rules: RunRules, level: int, budget: float, rng: RandomNumberGenerator) -> Array[EnemyArchetype]:
	var out: Array[EnemyArchetype] = []
	var scaled := {}
	while out.size() < rules.max_wave_size:
		var options: Array[WaveEntry] = []
		for e in rules.spawn_table:
			if e.archetype != null and level >= e.min_waves and e.cost <= budget + 0.001:
				options.append(e)
		if options.is_empty():
			break
		var pick := _weighted(options, rng)
		budget -= pick.cost
		out.append(_scaled(pick.archetype, rules, level, scaled))
	if out.is_empty():
		var cheapest: WaveEntry = null
		for e in rules.spawn_table:
			if e.archetype != null and level >= e.min_waves and (cheapest == null or e.cost < cheapest.cost):
				cheapest = e
		if cheapest != null:
			out.append(_scaled(cheapest.archetype, rules, level, scaled))
	return out


static func _weighted(options: Array[WaveEntry], rng: RandomNumberGenerator) -> WaveEntry:
	var total := 0.0
	for e in options:
		total += e.weight
	var roll := rng.randf() * total
	for e in options:
		roll -= e.weight
		if roll <= 0.0:
			return e
	return options.back()


## A copy of `a` tuned for `level` waves cleared (one copy per archetype per wave).
## Enemy knockback multiplier at `level` (waves cleared before the wave).
static func knockback_mult(rules: RunRules, level: int) -> float:
	return minf(rules.knockback_max_mult, rules.knockback_base_mult + rules.knockback_per_wave * level)


static func _scaled(a: EnemyArchetype, rules: RunRules, level: int, cache: Dictionary) -> EnemyArchetype:
	if cache.has(a):
		return cache[a]
	var s: EnemyArchetype = a.duplicate()
	# A copy has no file path; keep the source's name (e.g. "baton_grunt").
	s.resource_name = a.resource_name if a.resource_name != "" else a.resource_path.get_file().get_basename()
	s.aggression = minf(1.0, a.aggression + rules.aggression_per_wave * level)
	var faster := level / maxi(rules.waves_per_reaction_frame, 1)
	s.reaction_frames = maxi(mini(rules.reaction_min, a.reaction_frames), a.reaction_frames - faster)
	s.di_chance = minf(1.0, a.di_chance + rules.defence_per_wave * level)
	s.tech_chance = minf(1.0, a.tech_chance + rules.defence_per_wave * level)
	if a.stats != null:
		s.stats = a.stats.duplicate()
		s.stats.knockback_dealt_mult = a.stats.knockback_dealt_mult * knockback_mult(rules, level)
	cache[a] = s
	return s
