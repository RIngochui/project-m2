class_name DummyInput
extends InputSource
## Training-dummy behaviours for the test room (F5 cycles them). The dummy is
## driven through an InputSource like every fighter, so it plays by exactly
## the same rules (tech window, lockout, mash formula). It reads its own
## fighter's state to decide, the way enemy AI will.

enum Mode { STAND, SHIELD, TECH, MASH }
const NAMES := ["stand", "hold shield", "tech in place", "mash out of grabs"]
## Press shield when the tumbling dummy is this many frames from the ground
## (inside the 20-frame tech window).
const TECH_LEAD_FRAMES := 6
## How far down to look for ground, meters.
const TECH_PROBE := 8.0

var mode := Mode.STAND
var fighter: Fighter
var _teched_this_fall := false
var _mash_flip := false


func _init(f: Fighter) -> void:
	super()
	fighter = f


func next_mode() -> void:
	mode = ((mode + 1) % Mode.size()) as Mode


func mode_name() -> String:
	return NAMES[mode]


func _read_buttons() -> int:
	match mode:
		Mode.SHIELD:
			return Btn.DODGE
		Mode.TECH:
			return Btn.DODGE if _tech_now() else 0
		Mode.MASH:
			if fighter.state == &"grabbed":
				_mash_flip = not _mash_flip  # press every other frame
				return Btn.JUMP if _mash_flip else 0
	return 0


## One shield press per fall, a few frames before the tumbling dummy lands.
## Ground is found with a ray down (solid ground only, not platforms).
func _tech_now() -> bool:
	if fighter.state != &"tumble":
		_teched_this_fall = false
		return false
	var fall := -(fighter.vel.y + fighter.launch_vel.y) * Fighter.UNIT  # meters per frame
	if _teched_this_fall or fall <= 0.0:
		return false
	var from := fighter.global_position
	var to := from + Vector3(0.0, -TECH_PROBE, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, fighter.collision_mask, [fighter.get_rid()])
	var hit := fighter.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var frames := (from.y - (hit.position as Vector3).y) / fall
	if frames <= TECH_LEAD_FRAMES:
		_teched_this_fall = true
		return true
	return false
