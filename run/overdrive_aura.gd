class_name OverdriveAura
extends Node3D
## Visual only: a pulsing golden faceted shell around a fighter in Overdrive
## (fighter.power_frames > 0), blinking in the last two seconds. Frees itself
## when Overdrive ends. Render clock, no randomness.

const GOLD := Color("FFE36B")

var fighter: Fighter
var _shell: MeshInstance3D


## Adds an aura to `f` unless it already has one.
static func attach(f: Fighter) -> void:
	if f.get_node_or_null(^"OverdriveAura") != null:
		return
	var a := OverdriveAura.new()
	a.name = "OverdriveAura"
	a.fighter = f
	f.add_child(a)


func _ready() -> void:
	_shell = MeshInstance3D.new()
	_shell.mesh = PowerCore._ico(1)
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(GOLD, 0.25)
	_shell.material_override = m
	add_child(_shell)


func _process(_delta: float) -> void:
	if fighter == null or fighter.power_frames <= 0:
		queue_free()
		return
	var t := Time.get_ticks_msec() * 0.001
	var h := fighter.body_height()
	_shell.position = Vector3(0.0, h * 0.5, 0.0)
	_shell.scale = Vector3(h * 0.42, h * 0.62, h * 0.42) * (1.0 + 0.05 * sin(t * 10.0))
	_shell.rotation.y = t * 1.5
	var blink := fighter.power_frames < 120 and fmod(t * 8.0, 1.0) < 0.4
	var m := _shell.material_override as StandardMaterial3D
	m.albedo_color = Color(GOLD, 0.0 if blink else 0.3 + 0.1 * sin(t * 14.0))
	_shell.visible = fighter.state != &"ko"
