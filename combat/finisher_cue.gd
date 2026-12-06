class_name FinisherCue
extends Node3D
## Visual only: a pulsing down arrow over every held enemy that a down throw
## would finish right now (CombatWorld.finishers: next to an armed trap or at
## a kill ledge, at its finish percent). Reads gameplay state, never writes
## it. Pulses on the render clock (no randomness).

const COLOR_TRAP := Color("FEF97B")
const COLOR_LEDGE := Color("FF5A3C")
## Meters above the held fighter's feet.
const HEIGHT := 2.6

var world: CombatWorld
## grabber fighter_id -> its Label3D.
var _labels := {}


func _process(_delta: float) -> void:
	if world == null:
		return
	var seen := {}
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
	for id in world.finishers:
		var g := world.fighter_by_id(id)
		if g == null or g.grabbed_target == null:
			continue
		var v := g.grabbed_target
		var label: Label3D = _labels.get(id)
		if label == null:
			label = _make_label()
			_labels[id] = label
		seen[id] = true
		var c := COLOR_TRAP if world.finishers[id] == &"trap" else COLOR_LEDGE
		label.modulate = c.lerp(Color.WHITE, pulse * 0.6)
		label.global_position = v.global_position + Vector3(0.0, HEIGHT * v.body_scale() + pulse * 0.15, 0.0)
		label.visible = true
	for id in _labels:
		if not seen.has(id):
			(_labels[id] as Label3D).visible = false


func _make_label() -> Label3D:
	var l := Label3D.new()
	l.text = "▼"
	l.font_size = 96
	l.pixel_size = 0.006
	l.outline_size = 18
	l.outline_modulate = Color("1A1A1A")
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	add_child(l)
	return l
