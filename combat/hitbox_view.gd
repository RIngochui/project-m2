class_name HitboxView
extends Node3D
## Debug drawing of hitboxes (translucent red), grab boxes (purple) and
## hurtboxes (yellow; blue while intangible) for every fighter in the room,
## plus each armed trap's finisher range (green) and hazard box (orange).
##
## Visual only: it reads the same shapes hit detection uses
## (Fighter.active_hitboxes / hitbox_shape / hurtbox_shapes) in _process and
## never writes gameplay state. Toggle by setting `visible` (F4 in the test room).

const HITBOX_COLOR := Color(1.0, 0.15, 0.1, 0.45)
const GRABBOX_COLOR := Color(0.7, 0.2, 1.0, 0.45)
const HURTBOX_COLOR := Color(1.0, 0.85, 0.2, 0.28)
const INTANGIBLE_COLOR := Color(0.3, 0.55, 1.0, 0.28)
const TRAP_RANGE_COLOR := Color(0.3, 1.0, 0.4, 0.14)
const TRAP_HAZARD_COLOR := Color(1.0, 0.55, 0.1, 0.25)

var _spheres: Array[MeshInstance3D] = []
var _capsules: Array[MeshInstance3D] = []
var _sphere_mesh := SphereMesh.new()
var _capsule_meshes := {}  # "radius:height" (meters) -> CapsuleMesh
var _hit_mat := _make_material(HITBOX_COLOR)
var _grab_mat := _make_material(GRABBOX_COLOR)
var _hurt_mat := _make_material(HURTBOX_COLOR)
var _intangible_mat := _make_material(INTANGIBLE_COLOR)
var _range_mat := _make_material(TRAP_RANGE_COLOR)
var _hazard_mat := _make_material(TRAP_HAZARD_COLOR)
var _boxes: Array[MeshInstance3D] = []
var _box_mesh := BoxMesh.new()
var _hit_count := 0
var _hurt_count := 0
var _box_count := 0


func _ready() -> void:
	_sphere_mesh.radius = 1.0
	_sphere_mesh.height = 2.0
	_sphere_mesh.radial_segments = 20
	_sphere_mesh.rings = 10
	_hit_mat.render_priority = 1  # hitboxes draw over hurtboxes
	_grab_mat.render_priority = 1


func _process(_delta: float) -> void:
	if visible:
		refresh()


## Redraws from the current fighter state. Public so tests can check it.
func refresh() -> void:
	_hit_count = 0
	_hurt_count = 0
	_box_count = 0
	for t in _traps():
		if t.is_armed():
			_draw_rect(t.range_rect(), _range_mat)
			_draw_rect(t.hazard_rect(), _hazard_mat)
	for i in range(_box_count, _boxes.size()):
		_boxes[i].visible = false
	for f in _fighters():
		var hurt_mat := _intangible_mat if f.is_intangible() else _hurt_mat
		for s in f.hurtbox_shapes():
			_draw_capsule(s, hurt_mat)
		for h in f.active_hitboxes():
			_draw_hitbox(f.hitbox_shape(h), _grab_mat if h.is_grab else _hit_mat)
	for i in range(_hit_count, _spheres.size()):
		_spheres[i].visible = false
	for i in range(_hurt_count, _capsules.size()):
		_capsules[i].visible = false


func drawn_hitboxes() -> int:
	return _hit_count


func drawn_hurtboxes() -> int:
	return _hurt_count


func _fighters() -> Array[Fighter]:
	var out: Array[Fighter] = []
	var scope := get_parent() if get_parent() != null else self
	for n in get_tree().get_nodes_in_group(&"fighters"):
		var f := n as Fighter
		if f != null and scope.is_ancestor_of(f):
			out.append(f)
	return out


func _traps() -> Array[Trap]:
	var out: Array[Trap] = []
	var scope := get_parent() if get_parent() != null else self
	for n in get_tree().get_nodes_in_group(&"traps"):
		var t := n as Trap
		if t != null and scope.is_ancestor_of(t):
			out.append(t)
	return out


## A flat box over a rectangle in world meters.
func _draw_rect(r: Rect2, mat: StandardMaterial3D) -> void:
	if _box_count >= _boxes.size():
		_boxes.append(_new_instance(_box_mesh, mat))
	var mi := _boxes[_box_count]
	_box_count += 1
	mi.visible = true
	mi.material_override = mat
	mi.global_position = Vector3(r.get_center().x, r.get_center().y, 0.0)
	mi.scale = Vector3(r.size.x, r.size.y, 0.05)


func _draw_hitbox(s: CombatShape, mat: StandardMaterial3D) -> void:
	if _hit_count >= _spheres.size():
		_spheres.append(_new_instance(_sphere_mesh, _hit_mat))
	var mi := _spheres[_hit_count]
	_hit_count += 1
	mi.visible = true
	mi.material_override = mat
	mi.global_position = Vector3(s.a.x, s.a.y, 0.0) * Fighter.UNIT
	mi.scale = Vector3.ONE * s.radius * Fighter.UNIT


func _draw_capsule(s: CombatShape, mat: StandardMaterial3D) -> void:
	if _hurt_count >= _capsules.size():
		_capsules.append(_new_instance(null, mat))
	var mi := _capsules[_hurt_count]
	_hurt_count += 1
	var r := s.radius * Fighter.UNIT
	var seg := (s.b - s.a) * Fighter.UNIT
	mi.visible = true
	mi.mesh = _capsule_mesh(r, seg.length() + 2.0 * r)
	mi.material_override = mat
	var mid := (s.a + s.b) * 0.5 * Fighter.UNIT
	mi.global_position = Vector3(mid.x, mid.y, 0.0)
	mi.rotation = Vector3(0.0, 0.0, -atan2(seg.x, seg.y) if seg.length() > 0.0 else 0.0)


func _capsule_mesh(r: float, height: float) -> CapsuleMesh:
	var key := "%.3f:%.3f" % [r, height]
	if not _capsule_meshes.has(key):
		var c := CapsuleMesh.new()
		c.radius = r
		c.height = height
		c.radial_segments = 16
		c.rings = 4
		_capsule_meshes[key] = c
	return _capsule_meshes[key]


func _new_instance(mesh: Mesh, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func _make_material(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	return mat
