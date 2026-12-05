class_name OverheadPercents
extends Node3D
## Each enemy's damage percent floating above its head, coloured white to
## orange to red as it climbs. Display only: reads fighters, writes nothing.
## On by default; GameSettings.enemy_percent (Options) turns it off.

## Meters above the head.
const ABOVE := 0.35
## Percent where the colour reaches full red.
const RED_AT := 150.0

## The room's CombatWorld (its fighters are read each frame).
var world: CombatWorld
## The player's fighter: never labelled.
var player: Fighter
var enabled := true
## fighter instance id -> its Label3D.
var labels := {}


func _process(_delta: float) -> void:
	var seen := {}
	if enabled and world != null and world.is_inside_tree():
		for f in world.fighters_sorted():
			if f == player or not is_instance_valid(f):
				continue
			var id := f.get_instance_id()
			seen[id] = true
			var l: Label3D = labels.get(id)
			if l == null:
				l = _make_label()
				labels[id] = l
			l.visible = f.state != &"ko" and f.visible
			l.global_position = f.global_position + Vector3(0, f.body_height() + ABOVE, 0)
			l.text = "%d%%" % int(f.percent)
			l.modulate = percent_color(f.percent)
	for id in labels.keys():
		if not seen.has(id):
			(labels[id] as Label3D).queue_free()
			labels.erase(id)


func _make_label() -> Label3D:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0011
	l.font_size = 30
	l.outline_size = 10
	l.outline_modulate = Color(0.05, 0.04, 0.06)
	l.render_priority = 10
	l.outline_render_priority = 9
	add_child(l)
	return l


## White at 0%, orange around half of RED_AT, red at RED_AT and up.
static func percent_color(p: float) -> Color:
	var t := clampf(p / RED_AT, 0.0, 1.0)
	if t < 0.5:
		return Color(1, 1, 1).lerp(Color(1.0, 0.62, 0.2), t * 2.0)
	return Color(1.0, 0.62, 0.2).lerp(Color(0.95, 0.15, 0.12), (t - 0.5) * 2.0)
