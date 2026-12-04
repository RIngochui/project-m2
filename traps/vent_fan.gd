class_name VentFan
extends Trap
## Vent fan: a square orange-and-white housing with a six-blade fan
## (docs/STYLE.md, Traps). Finisher: the victim is thrown into the blades and
## blown away along `facing`, almost flat, out of the room (a projectile that
## plows through every enemy in the way), then KO'd.
##
## The blades are a separate piece that spins (slowly while armed, fast while
## active); the gusts are placeholder faceted grey shapes. The housing is
## turned 45 degrees toward the camera so it reads as pointing along
## `facing`. Visual only.

const HOUSING_ORANGE := Color("E08A2E")
const HOUSING_WHITE := Color("DBDAD6")
const BLADE_GREY := Color("A7A49A")
const GUST_GREY := Color("4B5A66")
const STEEL_HUB := Color("94999B")
## Housing size (meters), visual only.
const SIZE := 1.6
const GUSTS := 6
## Blade spin, turns per second (visual only).
const IDLE_SPIN := 0.4
const ACTIVE_SPIN := 4.0

var _blades: Node3D
var _gusts: Array[MeshInstance3D] = []
var _lamp: MeshInstance3D


func _init() -> void:
	range_size = Vector2(2.0, 2.4)
	range_offset = Vector2(1.0, 1.2)
	hazard_size = Vector2(1.2, 1.8)
	hazard_offset = Vector2(0.4, 0.9)
	damage = 12.0
	victim_hitlag = 8
	launch_knockback = 380.0
	launch_angle = 6
	launch_along_facing = true
	ko_delay = 70
	active_frames = 90


func _ready() -> void:
	super()
	_build()


func _build() -> void:
	var root := Node3D.new()
	root.name = "Visual"
	root.position = Vector3(0.0, 0.0, -0.4)
	add_child(root)
	var housing := Node3D.new()
	housing.name = "Housing"
	housing.position = Vector3(0.0, SIZE * 0.5 + 0.05, 0.0)
	housing.rotation.y = deg_to_rad(45.0 * facing)  # front (+z) turned toward +x * facing
	root.add_child(housing)
	var t := 0.18
	block(housing, Vector3(SIZE, t, 0.5), Vector3(0.0, SIZE * 0.5 - t * 0.5, 0.0), HOUSING_ORANGE)
	block(housing, Vector3(SIZE, t, 0.5), Vector3(0.0, -SIZE * 0.5 + t * 0.5, 0.0), HOUSING_ORANGE)
	block(housing, Vector3(t, SIZE, 0.5), Vector3(-SIZE * 0.5 + t * 0.5, 0.0, 0.0), HOUSING_WHITE)
	block(housing, Vector3(t, SIZE, 0.5), Vector3(SIZE * 0.5 - t * 0.5, 0.0, 0.0), HOUSING_WHITE)
	block(housing, Vector3(SIZE - t, SIZE - t, 0.05), Vector3(0.0, 0.0, -0.2), STRIPE_DARK)
	hazard_band(housing, SIZE, 0.08, Vector3(0.0, SIZE * 0.5 - t * 0.5, 0.26), 8)
	_blades = Node3D.new()
	_blades.name = "Blades"
	_blades.position = Vector3(0.0, 0.0, 0.05)
	housing.add_child(_blades)
	block(_blades, Vector3(0.18, 0.18, 0.12), Vector3.ZERO, STEEL_HUB)
	for i in 6:
		var arm := Node3D.new()
		arm.rotation.z = TAU * i / 6.0
		_blades.add_child(arm)
		var blade := block(arm, Vector3(0.62, 0.17, 0.03), Vector3(0.36, 0.0, 0.0), BLADE_GREY)
		blade.rotation.x = deg_to_rad(20.0)
	_lamp = block(housing, Vector3(0.12, 0.12, 0.12), Vector3(SIZE * 0.5 - 0.09, SIZE * 0.5 + 0.08, 0.0),
			LAMP_ARMED, 1.0)
	for i in GUSTS:
		var g := block(root, Vector3(0.5, 0.22, 0.22), Vector3.ZERO, GUST_GREY)
		g.rotation = Vector3(0.4 * i, 0.7 * i, 0.3 * i)
		g.visible = false
		_gusts.append(g)


func _process(delta: float) -> void:
	update_lamp(_lamp)
	var spin := ACTIVE_SPIN if state == ACTIVE else (IDLE_SPIN if state == ARMED else 0.0)
	_blades.rotation.z = fmod(_blades.rotation.z + TAU * spin * delta * -facing, TAU)
	var blowing := state == ACTIVE
	for i in _gusts.size():
		var g := _gusts[i]
		g.visible = blowing
		if not blowing:
			continue
		# Gusts stream out along `facing`, looping every 24 frames, staggered.
		var k := float((state_frame + i * 4) % 24) / 24.0
		g.position = Vector3(facing * (0.6 + k * 4.5), 0.3 + 1.3 * float(i % 3) / 2.0, 0.1)
		g.scale = Vector3.ONE * (1.0 - k * 0.6)
