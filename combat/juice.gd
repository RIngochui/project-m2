class_name Juice
extends Node
## A room's hit feedback: screen shake, the KO flash and burst, hit sparks,
## and the slow motion when the last enemy of a wave is KO'd.
##
## Everything is triggered by gameplay signals, all emitted in physics:
## CombatWorld.hit_landed and fighter_ko, Fighter.wall_splatted and
## Trap.fired. The effects only read gameplay state, never write it. Shake,
## the flash and sparks are visual. Slow motion goes through the CombatWorld's
## SlowMotion gate, which only spreads the same gameplay ticks over more real
## frames (see SlowMotion); while it runs, this node slides each fighter's
## visual nodes between the last two ticks so motion stays smooth.
##
## Put one under the room next to the CombatWorld, then call setup() and
## watch_fighter() / watch_trap() for fighters and traps that come and go.
## Tunables: JuiceSettings.

## Children of a fighter that are pictures (moved during slow motion). The
## Fighter itself (gameplay) is never moved.
const VISUAL_NODES: Array[StringName] = [&"Visual", &"ModelVisual", &"Shield"]
## A fighter that moved more than this in one tick (meters) teleported
## (respawn, a trap pull): no interpolation for that tick.
const TELEPORT := 3.0

@export var settings: JuiceSettings

var world: CombatWorld
var camera: Camera3D
## Where effects are added (the room). Default: the parent.
var effect_parent: Node
## Counters for tests and the overlay.
var sparks_spawned := 0
var flashes := 0
var shakes := 0

var _flash_layer := CanvasLayer.new()
var _flash := ColorRect.new()
var _flash_left := 0
## fighter instance id -> position at the start of the last tick.
## Sound effects (null if JuiceSettings.sound is off).
var sfx: Sfx
var _prev := {}
## visual node instance id -> its resting local position.
var _rest := {}
var _smoothing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE  # shake and flash hold still in pause
	if settings == null:
		settings = JuiceSettings.new()
	_flash_layer.layer = 0  # above the 3D view, under the debug overlay (layer 1)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(settings.ko_flash_color, 0.0)
	_flash.visible = false
	_flash_layer.add_child(_flash)
	add_child(_flash_layer)
	if settings.sound:
		sfx = Sfx.new()
		sfx.name = "Sfx"
		add_child(sfx)


## Connects to the room's CombatWorld and camera (camera may be null).
func setup(combat_world: CombatWorld, cam: Camera3D, parent_for_effects: Node = null) -> void:
	world = combat_world
	camera = cam
	effect_parent = parent_for_effects if parent_for_effects != null else get_parent()
	world.hit_landed.connect(_on_hit_landed)
	world.fighter_ko.connect(_on_fighter_ko)
	world.tick_started.connect(_on_tick_started)
	world.ledge_finished.connect(_on_ledge_finished)
	var cue := FinisherCue.new()
	cue.name = "FinisherCue"
	cue.world = world
	effect_parent.add_child.call_deferred(cue)


func watch_fighter(f: Fighter) -> void:
	if not f.wall_splatted.is_connected(_on_wall_splatted):
		f.wall_splatted.connect(_on_wall_splatted.bind(f))
	if not f.barrier_shocked.is_connected(_on_barrier_shocked):
		f.barrier_shocked.connect(_on_barrier_shocked.bind(f))
	if not f.state_changed.is_connected(_on_state_changed):
		f.state_changed.connect(_on_state_changed.bind(f))
		f.landed.connect(_on_landed.bind(f))
		f.air_jumped.connect(_on_air_jumped.bind(f))
		f.grab_started.connect(_on_grab_started.bind(f))
		f.move_started.connect(_on_move_started.bind(f))


func watch_trap(t: Trap) -> void:
	if not t.fired.is_connected(_on_trap_fired):
		t.fired.connect(_on_trap_fired.bind(t))


## The last enemy of a wave was KO'd: slow motion (if the world allows it).
## Called by the room from its fighter_ko handler, so in physics.
func wave_cleared() -> void:
	_sound(&"wave_clear")
	if world != null and settings.slow_motion_on_wave_clear:
		world.slow_motion.start(settings.slow_motion_frames, settings.slow_motion_factor)


## Adds a shake (meters, frames) to the camera, if it shakes.
func shake(meters: float, frames: int, dir := Vector2.ZERO) -> void:
	var fc := camera as FightCamera
	if fc == null:
		return
	fc.shake.frequency = settings.shake_frequency
	fc.shake.add(meters, frames, dir)
	shakes += 1


## Shake strength for a hit with knockback `kb` (0 below shake_min_knockback).
static func hit_shake(kb: float, s: JuiceSettings) -> float:
	if kb < s.shake_min_knockback:
		return 0.0
	return minf(kb * s.shake_per_knockback, s.shake_hit_max)


func flash_alpha() -> float:
	return _flash.color.a if _flash.visible else 0.0


# --- Signal handlers (physics) -------------------------------------------------------------

func _on_hit_landed(attacker: Fighter, target: Fighter, h: HitboxData, shielded: bool) -> void:
	var rec := target.last_hit
	var dmg: float = rec.get("damage", h.damage if h != null else 0.0)
	var angle: float = rec.get("launch_angle", 0.0 if attacker.facing > 0 else 180.0)
	var slow := world.slow_motion if world != null else null
	HitSpark.spawn(effect_parent, _spark_point(attacker, target, h, rec), dmg, angle, settings, shielded, slow)
	sparks_spawned += 1
	_sound(hit_sound(dmg, shielded, settings))
	if shielded or not rec.has("kb"):
		return
	var meters := hit_shake(float(rec.kb), settings)
	if meters > 0.0:
		var dir := Vector2.from_angle(deg_to_rad(angle))
		shake(meters, int(rec.get("hitlag", 0)) + settings.shake_hit_extra_frames, dir)


func _on_fighter_ko(_f: Fighter, at: Vector3, side: StringName) -> void:
	KoEffect.spawn(effect_parent, at, side, camera, world.slow_motion if world != null else null)
	shake(settings.shake_ko, settings.shake_ko_frames)
	_sound(&"ko")
	_flash_left = settings.ko_flash_frames
	_show_flash()
	flashes += 1


## A splat that KOs gets the KO shake and flash a few frames later, from fighter_ko.
func _on_wall_splatted(_ko: bool, f: Fighter) -> void:
	_splat_effect(f)
	_sound(&"splat")


func _splat_effect(f: Fighter) -> void:
	HitSpark.spawn(effect_parent, _body_center(f), settings.splat_spark_damage, 0.0, settings, false,
			world.slow_motion if world != null else null)
	sparks_spawned += 1
	shake(settings.shake_splat, settings.shake_splat_frames, Vector2.RIGHT)


## Barrier zap: the splat spark and shake (a KO through it gets the KO effect).
func _on_barrier_shocked(_side: int, ko: bool, f: Fighter) -> void:
	if not ko:
		_splat_effect(f)
	_sound(&"zap")


func _on_ledge_finished(_victim: Fighter, _by: Fighter) -> void:
	shake(settings.shake_trap, settings.shake_trap_frames)
	_sound(&"trap")


func _on_trap_fired(_victim: Fighter, _by: Fighter, _t: Trap) -> void:
	shake(settings.shake_trap, settings.shake_trap_frames)
	_sound(&"trap")


## A bomb going off at `at`: a huge spark, the biggest shake, a long flash.
## A hit spark at `at` (not on a fighter: the power core) with its sound.
func spark(at: Vector3, damage: float, angle_deg: float) -> void:
	HitSpark.spawn(effect_parent, at, damage, angle_deg, settings, false, null)
	sparks_spawned += 1
	_sound(hit_sound(damage, false, settings))


func explosion(at: Vector3) -> void:
	HitSpark.spawn(effect_parent, at, 40.0, 90.0, settings, false, null)
	shake(settings.shake_ko * 1.6, settings.shake_ko_frames * 2)
	_flash_left = settings.ko_flash_frames * 2
	_show_flash()
	flashes += 1
	_sound(&"boom")


# --- Sound ----------------------------------------------------------------------------------

## The hit sound for `damage` (shielded hits get the shield sound).
static func hit_sound(damage: float, shielded: bool, s: JuiceSettings) -> StringName:
	if shielded:
		return &"hit_shield"
	if damage >= s.sound_heavy_from:
		return &"hit_heavy"
	if damage >= s.sound_medium_from:
		return &"hit_medium"
	return &"hit_light"


func _sound(sound: StringName, volume_db := 0.0) -> void:
	if sfx != null:
		sfx.play(sound, volume_db)


## Movement sounds are quieter for fighters the player doesn't control.
func _body_sound(f: Fighter, sound: StringName, volume_db := 0.0) -> void:
	_sound(sound, volume_db + (0.0 if f.input is PlayerInput else settings.sound_others_db))


func _on_state_changed(from: StringName, to: StringName, f: Fighter) -> void:
	if from == &"jumpsquat" and to == &"airborne":
		_body_sound(f, &"jump")
	elif to == &"ledge_hang":
		_body_sound(f, &"ledge")
	elif to == &"shield_break":
		_sound(&"shield_break")


func _on_landed(_kind: StringName, f: Fighter) -> void:
	_body_sound(f, &"land")


func _on_air_jumped(f: Fighter) -> void:
	_body_sound(f, &"double_jump")


func _on_grab_started(_target: Fighter, _f: Fighter) -> void:
	_sound(&"grab")


func _on_move_started(_move: MoveData, f: Fighter) -> void:
	_body_sound(f, &"whoosh", settings.sound_whoosh_db)


## Start of a gameplay tick: remember where every fighter was, for smoothing.
func _on_tick_started(_tick: int) -> void:
	_prev.clear()
	for f in _fighters():
		_prev[f.get_instance_id()] = f.global_position


# --- Frame updates (visual) -----------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if _flash_left > 0:
		_flash_left -= 1
		_show_flash()


func _process(_delta: float) -> void:
	if world == null:
		return
	if world.slow_motion.is_active():
		_smooth_visuals(world.slow_motion.alpha(Engine.get_physics_interpolation_fraction()))
	elif _smoothing:
		_smooth_visuals(1.0)  # back to rest
		_smoothing = false
		_rest.clear()


func _show_flash() -> void:
	var frames := maxi(settings.ko_flash_frames, 1)
	var a := settings.ko_flash_alpha * float(_flash_left) / float(frames)
	_flash.color = Color(settings.ko_flash_color, a)
	_flash.visible = a > 0.0


## Puts each fighter's visual nodes at the point `alpha` of the way from where
## it was at the start of the last tick to where it is now (1 = now).
func _smooth_visuals(alpha: float) -> void:
	_smoothing = alpha < 1.0
	for f in _fighters():
		var now := f.global_position
		var was: Vector3 = _prev.get(f.get_instance_id(), now)
		var off := Vector3.ZERO
		if alpha < 1.0 and was.distance_to(now) < TELEPORT:
			off = was.lerp(now, alpha) - now
		for n in VISUAL_NODES:
			var v := f.get_node_or_null(NodePath(n)) as Node3D
			if v == null:
				continue
			var id := v.get_instance_id()
			if not _rest.has(id):
				_rest[id] = v.position
			v.position = _rest[id] + off


func _fighters() -> Array[Fighter]:
	var out: Array[Fighter] = []
	var scope := get_parent()
	if scope == null or not is_inside_tree():
		return out
	for n in get_tree().get_nodes_in_group(&"fighters"):
		var f := n as Fighter
		if f != null and scope.is_ancestor_of(f):
			out.append(f)
	return out


## Where a hit's spark goes: between the hitbox and the target's body for an
## attack, the target's body for throws, body hits and traps.
func _spark_point(attacker: Fighter, target: Fighter, h: HitboxData, rec: Dictionary) -> Vector3:
	var body := _body_center(target)
	var is_throw := attacker.current_move != null and attacker.current_move.throw_hit == h
	if h == null or rec.get("env", false) or is_throw or attacker == target:
		return body
	var c := attacker.hitbox_shape(h).a * Fighter.UNIT
	return Vector3(c.x, c.y, 0.0).lerp(body, 0.5)


## Middle of the fighter's hurtboxes (meters, z = 0).
static func _body_center(f: Fighter) -> Vector3:
	var shapes := f.hurtbox_shapes()
	if shapes.is_empty():
		return f.global_position + Vector3(0.0, 0.8, 0.0)
	var sum := Vector2.ZERO
	for s in shapes:
		sum += (s.a + s.b) * 0.5
	var c := sum / float(shapes.size()) * Fighter.UNIT
	return Vector3(c.x, c.y, 0.0)
