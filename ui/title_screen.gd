class_name TitleScreen
extends Node3D
## The first screen: a rooftop arena at sunset behind the logo, Jax idling,
## the camera drifting slowly. Start (character select), Options, Quit.
## Everything here is presentation; the camera drift uses real time.

@export_file("*.tscn") var select_scene := "res://scenes/character_select.tscn"
@export var arena_set: ArenaSet = preload("res://run/arenas/set_rooftops.tres")
@export var model: PackedScene = preload("res://assets/models/jax.glb")
## Where settings are saved (tests point this elsewhere).
@export var settings_path := GameSettings.DEFAULT_PATH

const ITEMS := ["Start", "Options", "Quit"]

var pick := 0
var camera: Camera3D
var options: OptionsMenu
var _labels: Array[Label] = []
var _grace := RunUI.MENU_GRACE
var _options_closed_at := -1


func _ready() -> void:
	_build_world()
	_build_ui()


func _build_world() -> void:
	var look := arena_set
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = look.sky_horizon
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = look.ambient_color
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-30), deg_to_rad(30), 0)), Vector3(0, 10, 0))
	sun.light_color = look.sun_color
	sun.light_energy = look.sun_energy
	add_child(sun)
	var arena := Arena.new()
	arena.build(look.layouts[0], look)
	add_child(arena)
	for n in arena.get_children():
		if n is SideBarrier:
			n.open = true  # no fight here: no barrier fields
	if model != null:
		var holder := FighterVisual.new()  # no model_scene: just for its toon pass
		holder.scale = Vector3.ONE * 1.25
		holder.position = Vector3(-3.5, 0, 1.0)
		holder.rotation_degrees.y = 25.0
		add_child(holder)
		var m := model.instantiate()
		holder.add_child(m)
		if DisplayServer.get_name() != "headless":
			holder.apply_toon(m)
		var player := m.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player != null and player.has_animation(&"idle"):
			player.get_animation(&"idle").loop_mode = Animation.LOOP_LINEAR
			player.play(&"idle")
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.position = Vector3(0, 3.2, 14)
	add_child(camera)
	camera.make_current()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	box.position += Vector2(-460, -170)
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override(&"separation", 10)
	root.add_child(box)
	var logo := RunUI.label("PROJECT M²", 72, Color(1.0, 0.86, 0.38))
	logo.add_theme_color_override(&"font_shadow_color", Color(0.12, 0.04, 0.1))
	logo.add_theme_constant_override(&"shadow_offset_x", 5)
	logo.add_theme_constant_override(&"shadow_offset_y", 5)
	logo.add_theme_constant_override(&"outline_size", 10)
	logo.add_theme_color_override(&"font_outline_color", Color(0.12, 0.04, 0.1))
	box.add_child(logo)
	var tag := RunUI.label("one against the whole city", 20, Color(1, 0.95, 0.9))
	tag.add_theme_constant_override(&"outline_size", 6)
	tag.add_theme_color_override(&"font_outline_color", Color(0.12, 0.04, 0.1))
	box.add_child(tag)
	box.add_child(Control.new())
	for item: String in ITEMS:
		var l := RunUI.label(item, 30)
		l.add_theme_constant_override(&"outline_size", 8)
		l.add_theme_color_override(&"font_outline_color", Color(0.1, 0.05, 0.1))
		box.add_child(l)
		_labels.append(l)
	options = OptionsMenu.new()
	options.settings_path = settings_path
	root.add_child(options)
	options.closed.connect(func() -> void:
		_options_closed_at = Engine.get_process_frames()
		_grace = RunUI.MENU_GRACE)
	_highlight()


func _highlight() -> void:
	for i in _labels.size():
		_labels[i].text = ("> %s" if i == pick else "   %s") % ITEMS[i]
		_labels[i].add_theme_color_override(&"font_color", Color(1, 0.85, 0.35) if i == pick else Color(0.95, 0.93, 0.92))


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	camera.position.x = sin(t * 0.07) * 5.0
	camera.look_at(Vector3(camera.position.x * 0.6, 2.2, 0))
	if options.visible or Engine.get_process_frames() == _options_closed_at:
		return
	if _grace > 0:
		_grace -= 1
		RunUI.menu_input()
		RunUI.menu_vertical()
		return
	var vert := RunUI.menu_vertical()
	var m: Variant = RunUI.menu_input()
	if vert != 0:
		pick = posmod(pick + vert, ITEMS.size())
		_highlight()
	elif m is StringName and m == &"ok":
		choose(pick)


## Does item `i` (public so tests can drive it). Returns the new scene for Start.
func choose(i: int) -> Node:
	match i:
		0:
			var sel := (load(select_scene) as PackedScene).instantiate()
			var tree := get_tree()
			tree.root.add_child(sel)
			tree.current_scene = sel
			queue_free()
			return sel
		1:
			options.open()
		2:
			get_tree().quit()
	return null
