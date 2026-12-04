class_name ElectricFence
extends Trap
## Electrified fence: chain-link on a concrete road barrier with hazard
## stripes (docs/STYLE.md, Traps). Finisher: the victim is thrown into the
## mesh, frozen in a long shock (victim_hitlag), then launched up and away from
## the fence (a projectile through other enemies) and KO'd.
##
## The fence is static; the cyan and yellow electricity is a placeholder
## effect of emissive zigzag bars, shown while the shock lasts. Visual only.

const CONCRETE := Color("9A968C")
const STEEL := Color("5E6468")
const VOLT_CYAN := Color("3FE6F0")
const VOLT_YELLOW := Color("FEF97B")
## Fence width and mesh height (meters), visual only.
const WIDTH := 2.2
const MESH_BOTTOM := 0.8
const MESH_TOP := 2.0
const BOLTS := 7

var _bolts: Array[MeshInstance3D] = []
var _lamp: MeshInstance3D
var _flash: OmniLight3D


func _init() -> void:
	range_size = Vector2(3.0, 2.6)
	range_offset = Vector2(0.0, 1.3)
	hazard_size = Vector2(2.2, 2.0)
	hazard_offset = Vector2(0.0, 1.0)
	damage = 25.0
	victim_hitlag = 45
	launch_knockback = 280.0
	launch_angle = 50
	ko_delay = 110
	active_frames = 120


func _ready() -> void:
	super()
	_build()


func _build() -> void:
	var root := Node3D.new()
	root.name = "Visual"
	root.position = Vector3(0.0, 0.0, -0.45)
	add_child(root)
	block(root, Vector3(WIDTH, MESH_BOTTOM, 0.5), Vector3(0.0, MESH_BOTTOM * 0.5, 0.0), CONCRETE)
	hazard_band(root, WIDTH, 0.22, Vector3(0.0, MESH_BOTTOM * 0.62, 0.26), 10)
	var h := MESH_TOP - MESH_BOTTOM
	for x in [-WIDTH * 0.5 + 0.04, WIDTH * 0.5 - 0.04]:
		block(root, Vector3(0.07, h + 0.1, 0.07), Vector3(x, MESH_BOTTOM + h * 0.5, 0.0), STEEL)
	block(root, Vector3(WIDTH, 0.05, 0.05), Vector3(0.0, MESH_TOP, 0.0), STEEL)
	# Chain-link as a coarse grid of thin bars.
	for i in 9:
		var x := -WIDTH * 0.5 + WIDTH * (i + 0.5) / 9.0
		block(root, Vector3(0.015, h, 0.015), Vector3(x, MESH_BOTTOM + h * 0.5, 0.0), STEEL)
	for j in 5:
		var y := MESH_BOTTOM + h * (j + 0.5) / 5.0
		block(root, Vector3(WIDTH, 0.015, 0.015), Vector3(0.0, y, 0.0), STEEL)
	_lamp = block(root, Vector3(0.12, 0.12, 0.12), Vector3(WIDTH * 0.5 - 0.04, MESH_TOP + 0.12, 0.0), LAMP_ARMED, 1.0)
	for i in BOLTS:
		var b := block(root, Vector3(0.36, 0.05, 0.05), Vector3.ZERO, VOLT_CYAN if i % 2 == 0 else VOLT_YELLOW, 6.0)
		b.position.z = 0.06
		b.visible = false
		_bolts.append(b)
	_flash = OmniLight3D.new()
	_flash.light_color = VOLT_CYAN
	_flash.omni_range = 4.0
	_flash.light_energy = 0.0
	_flash.position = Vector3(0.0, 1.4, 0.4)
	root.add_child(_flash)


func _process(_delta: float) -> void:
	update_lamp(_lamp)
	var shocking := state == ACTIVE and state_frame <= victim_hitlag + 6
	_flash.light_energy = (3.0 if state_frame % 4 < 2 else 1.2) if shocking else 0.0
	var h := MESH_TOP - MESH_BOTTOM
	for i in _bolts.size():
		var b := _bolts[i]
		b.visible = shocking
		if not shocking:
			continue
		# A zigzag that jumps to a new shape every 3 frames (visual only:
		# a hash of the frame, no RNG).
		var k := floori(state_frame / 3.0) * 31 + i * 17
		var x := -WIDTH * 0.45 + WIDTH * 0.9 * float(i) / float(BOLTS - 1)
		var y := MESH_BOTTOM + h * (0.2 + 0.6 * float(k % 7) / 6.0)
		b.position.x = x
		b.position.y = y
		b.rotation.z = deg_to_rad(55.0 if (k + i) % 2 == 0 else -55.0)
