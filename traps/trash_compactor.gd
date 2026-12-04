class_name TrashCompactor
extends Trap
## Trash compactor: a green dumpster with a hazard-stripe band and metal teeth
## in the lid and on the rim (docs/STYLE.md, Traps). Finisher: the victim is
## thrown in and held inside (absorb) while the lid slams shut; the KO comes
## as it closes (ko_delay frames).
##
## The lid is a separate piece hinged at the back; its angle follows the
## trap's state frame (open while armed, slamming over ko_delay frames, shut
## once used). The dust and debris burst on the slam is a placeholder of tan
## blocks. Visual only.

const DUMPSTER_GREEN := Color("3F6B3A")
const LID_GREEN := Color("355A31")
const TEETH := Color("94999B")
const DUST := Color("C2B292")
## Dumpster size (meters), visual only.
const WIDTH := 1.8
const HEIGHT := 1.1
const DEPTH := 1.0
## Lid angle while open (degrees, tipped back past vertical).
const OPEN_DEG := -110.0
const DUST_BITS := 8
## Frames the slam burst lasts (visual only).
const BURST_FRAMES := 20

var _lid: Node3D
var _dust: Array[MeshInstance3D] = []
var _lamp: MeshInstance3D


func _init() -> void:
	range_size = Vector2(2.6, 2.6)
	range_offset = Vector2(0.0, 1.3)
	hazard_size = Vector2(1.6, 1.4)
	hazard_offset = Vector2(0.0, 1.0)
	damage = 30.0
	absorb = true
	absorb_point = Vector2(0.0, 0.35)
	ko_delay = 14
	active_frames = 60


func _ready() -> void:
	super()
	_build()


func _build() -> void:
	var root := Node3D.new()
	root.name = "Visual"
	root.position = Vector3(0.0, 0.0, -0.55)
	add_child(root)
	block(root, Vector3(WIDTH, HEIGHT, DEPTH), Vector3(0.0, HEIGHT * 0.5, 0.0), DUMPSTER_GREEN)
	hazard_band(root, WIDTH, 0.18, Vector3(0.0, HEIGHT * 0.72, DEPTH * 0.5 + 0.01), 10)
	for i in 7:  # teeth on the front rim
		var tooth := block(root, Vector3(0.1, 0.1, 0.1), Vector3(-WIDTH * 0.42 + WIDTH * 0.84 * i / 6.0, HEIGHT + 0.03,
				DEPTH * 0.5 - 0.05), TEETH)
		tooth.rotation.z = deg_to_rad(45.0)
	for x in [-WIDTH * 0.35, WIDTH * 0.35]:  # wheels
		block(root, Vector3(0.18, 0.12, 0.18), Vector3(x, 0.06, DEPTH * 0.3), STRIPE_DARK)
	_lid = Node3D.new()
	_lid.name = "Lid"
	_lid.position = Vector3(0.0, HEIGHT, -DEPTH * 0.5)  # hinge at the back edge
	root.add_child(_lid)
	block(_lid, Vector3(WIDTH + 0.06, 0.08, DEPTH + 0.04), Vector3(0.0, 0.04, DEPTH * 0.5), LID_GREEN)
	for i in 7:  # teeth under the lid's front edge
		var tooth := block(_lid, Vector3(0.1, 0.1, 0.1), Vector3(-WIDTH * 0.42 + WIDTH * 0.84 * i / 6.0, -0.03,
				DEPTH - 0.06), TEETH)
		tooth.rotation.z = deg_to_rad(45.0)
	_lamp = block(root, Vector3(0.12, 0.12, 0.12), Vector3(WIDTH * 0.5 - 0.1, HEIGHT * 0.5, DEPTH * 0.5 + 0.04),
			LAMP_ARMED, 1.0)
	for i in DUST_BITS:
		var d := block(root, Vector3(0.22, 0.16, 0.2), Vector3.ZERO, DUST)
		d.rotation = Vector3(0.5 * i, 0.9 * i, 0.2 * i)
		d.visible = false
		_dust.append(d)


func _process(_delta: float) -> void:
	update_lamp(_lamp)
	_lid.rotation.x = deg_to_rad(lid_angle())
	var burst := state == ACTIVE and state_frame >= ko_delay and state_frame < ko_delay + BURST_FRAMES
	var k := clampf(float(state_frame - ko_delay) / BURST_FRAMES, 0.0, 1.0)
	for i in _dust.size():
		var d := _dust[i]
		d.visible = burst
		if not burst:
			continue
		var a := TAU * (float(i) + 0.5) / DUST_BITS
		d.position = Vector3(cos(a) * (0.9 + 1.3 * k), HEIGHT + 0.1 + absf(sin(a)) * 0.8 * k, 0.3)
		d.scale = Vector3.ONE * (1.0 + k) * (1.0 - k * 0.7)


## Lid angle in degrees from the trap's state (0 = shut). Open while armed,
## slams with an ease-in over ko_delay frames once fired, shut afterwards.
func lid_angle() -> float:
	if state == ARMED:
		return OPEN_DEG
	if state == ACTIVE and state_frame < ko_delay:
		var t := float(state_frame) / float(maxi(ko_delay, 1))
		return OPEN_DEG * (1.0 - t * t)
	return 0.0
