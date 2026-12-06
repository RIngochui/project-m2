class_name BombProp
extends Node3D
## The bomb in a defusal arena: a crate of charges with a blinking light and
## a countdown readout. Visual only; RunRoom owns the timer and sets
## `frames_left` / `state` / `fuse` / `blast_radius` each tick. Blinks faster
## as time runs out; glows white through the fuse; then a blast sphere grows
## to `blast_radius` (Magic Burst look) and fades.

const BODY := Color(0.22, 0.24, 0.2)
const STRIPE := Color(0.95, 0.76, 0.16)
const RED := Color(1.0, 0.18, 0.12)
const GREEN := Color(0.3, 1.0, 0.45)

## Frames left on the timer (set by the room).
var frames_left := 0
## &"armed", &"defused", &"fuse", &"blast" or &"exploded".
var state: StringName = &"armed"
## 0..1 through the fuse.
var fuse := 0.0
## Blast front radius in meters (world), set by the room.
var blast_radius := 0.0
var _crate: Array[MeshInstance3D] = []
var _glow: StandardMaterial3D
var _sphere: MeshInstance3D
var _sphere_mat: StandardMaterial3D
var _fade := 1.0
var _light: MeshInstance3D
var _light_mat: StandardMaterial3D
var _readout: Label3D


func _ready() -> void:
	_box(Vector3(1.6, 0.9, 0.9), Vector3(0, 0.45, 0), BODY)
	_box(Vector3(1.62, 0.12, 0.92), Vector3(0, 0.75, 0), STRIPE)
	for x in [-0.5, 0.0, 0.5]:
		var c := MeshInstance3D.new()
		var m := CylinderMesh.new()
		m.top_radius = 0.17
		m.bottom_radius = 0.17
		m.height = 0.7
		m.radial_segments = 8
		c.mesh = m
		c.position = Vector3(x, 1.25, 0)
		c.material_override = _mat(Color(0.55, 0.2, 0.15))
		add_child(c)
	_box(Vector3(0.9, 0.4, 0.1), Vector3(0, 0.45, 0.47), Color(0.05, 0.06, 0.05))
	_light = _box(Vector3(0.22, 0.22, 0.22), Vector3(0.62, 1.0, 0.3), RED)
	_light_mat = _light.material_override
	for c in get_children():
		if c is MeshInstance3D:
			_crate.append(c)
	_glow = _mat(Color(1, 1, 1))
	_glow.emission_enabled = true
	_glow.emission = Color(1.0, 0.95, 0.8)
	_sphere = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	_sphere.mesh = sm
	_sphere_mat = StandardMaterial3D.new()
	_sphere_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sphere_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_sphere_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_sphere_mat.albedo_color = Color(1.0, 0.75, 0.35, 0.55)
	_sphere.material_override = _sphere_mat
	_sphere.position = Vector3(0, 1.0 / 1.3, 0)
	_sphere.visible = false
	add_child(_sphere)
	_readout = Label3D.new()
	_readout.font_size = 64
	_readout.pixel_size = 0.004
	_readout.outline_size = 0
	_readout.modulate = RED
	_readout.position = Vector3(0, 0.45, 0.53)
	add_child(_readout)


func _box(size: Vector3, at: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = at
	mi.material_override = _mat(c)
	add_child(mi)
	return mi


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


## Visual update (blink and readout); time-based blink is display only.
func _process(_delta: float) -> void:
	if _readout == null:
		return
	match state:
		&"defused":
			_readout.text = "SAFE"
			_readout.modulate = GREEN
			_set_light(GREEN, true)
		&"fuse":
			_readout.text = "!!!"
			_set_light(Color(1, 1, 1), fmod(Time.get_ticks_msec() * 0.001 * 14.0, 1.0) < 0.5)
			_glow.emission_energy_multiplier = 0.5 + fuse * 6.0
			for c in _crate:
				c.material_overlay = _glow
		&"blast", &"exploded":
			_readout.text = ""
			for c in _crate:
				c.visible = false
			_sphere.visible = blast_radius > 0.0 and _fade > 0.0
			_sphere.scale = Vector3.ONE * maxf(blast_radius, 0.01) / maxf(scale.x, 0.01)
			if state == &"exploded":
				_fade = maxf(_fade - _delta * 2.5, 0.0)
			_sphere_mat.albedo_color = Color(1.0, lerpf(0.95, 0.55, _fade), lerpf(0.85, 0.25, _fade), 0.55 * _fade)
		_:
			var s := ceili(frames_left / 60.0)
			_readout.text = "%d:%02d" % [s / 60, s % 60]
			var rate := 2.0 if s > 10 else 6.0
			_set_light(RED, fmod(Time.get_ticks_msec() * 0.001 * rate, 1.0) < 0.5)


func _set_light(c: Color, on: bool) -> void:
	_light_mat.albedo_color = c if on else c.darkened(0.7)
	_light_mat.emission_enabled = on
	_light_mat.emission = c
	_light_mat.emission_energy_multiplier = 2.0
