class_name FighterVisual
extends Node3D
## Plays the imported model's animations for a fighter. Visual only: it reads
## the fighter's state and never writes to it, so it can't change gameplay or
## tests.
##
## Each physics tick it asks FighterAnimMap which action and frame the fighter
## is in and seeks the AnimationPlayer straight to that frame (time =
## (frame - 1) / 60). It never lets the player run on its own, so the pose is
## always exactly the fighter's frame: frame advance steps it, a pause freezes
## it, and hitlag (the fighter's state_frame stops) holds the pose.
##
## Put it under the Fighter. Set `model_scene` to the exported .glb. With no
## model (and no player attached) it does nothing, so the placeholder capsule
## stays. The model must face +X; this node mirrors itself by `facing`.

## The fighter's model (the imported .glb, as a scene). Instanced as a child.
@export var model_scene: PackedScene
## The fighter this plays for. Default: the parent.
@export var fighter_path: NodePath = ^".."
## Placeholder nodes (the capsule body and nose) hidden once a model is
## playing. Don't list the Visual node itself: the fighter toggles that one.
@export var placeholder_paths: Array[NodePath] = []
## Mirror this node by the fighter's facing (the model faces +X). Turn off only
## if a parent already mirrors.
@export var mirror_by_facing := true
## Tilt the model toward the aim while a move travels (up special dash,
## MoveData.travel_start..travel_end), so the dash pose points where the
## fighter flies. Visual only.
@export var travel_tilt := true
## Degrees above horizontal-forward that the travel animation's body already
## points (the up special dash pose leans 70 forward, so 20). The tilt is the
## aim angle minus this.
@export var travel_pose_angle := 20.0
## Height in meters (from the feet) the tilt turns around: about the hips.
## This node's position and rotation are driven here; offset the model inside it.
@export var travel_pivot_height := 0.9
## Art bible look: toon shading (hard light bands), a rim light and a
## near-black outline on every mesh of the model. Visual only.
@export var toon := true
## Outline width in normalized screen units (0 = no outline).
@export var outline_width := 0.005
@export var outline_color := Color(0.04, 0.04, 0.06)
## Rim light strength (0..1) so characters pop off the background.
@export var rim := 0.35

const OUTLINE_SHADER := preload("res://fighter/outline.gdshader")

## Emitted after the pose is applied. A hook for hand-pose mesh swaps and jet
## flame effects (STYLE.md): swap by `action` and `frame`.
signal pose_applied(action: StringName, frame: int)
## Emitted once per animation the model lacks (the first time it's wanted).
signal animation_missing(action: StringName)

var fighter: Fighter
var player: AnimationPlayer
## What is showing now, for debug overlays and tests.
var action: StringName = &""
var action_frame := 0
## Wanted actions the model doesn't have, each reported once.
var missing: Dictionary = {}

var _last_jumps := -1
var _dj_anchor := -1


func _ready() -> void:
	# After the fighters and CombatWorld have ticked this physics frame.
	process_physics_priority = 1000
	var f := get_node_or_null(fighter_path) as Fighter
	if model_scene != null:
		var model := model_scene.instantiate()
		add_child(model)
		# Headless (tests) has no real renderer for the outline shader.
		if toon and DisplayServer.get_name() != "headless":
			apply_toon(model)
		if DisplayServer.get_name() != "headless" and f != null:
			JetFlames.attach_to(model, f)  # specials light the jetpack (only models with one)
		attach(f, _find_player(model))
	else:
		# Nothing to play: stay out of the way.
		fighter = f
		set_physics_process(false)


## Swaps every mesh surface's material under `root` for a toon copy (same
## colour and texture) with a rim light and the outline as its next pass.
func apply_toon(root: Node) -> void:
	var outline: ShaderMaterial = null
	if outline_width > 0.0:
		outline = ShaderMaterial.new()
		outline.shader = OUTLINE_SHADER
		outline.set_shader_parameter(&"width", outline_width)
		outline.set_shader_parameter(&"outline_color", outline_color)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i)
			var m: StandardMaterial3D = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
			m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
			m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			m.rim_enabled = rim > 0.0
			m.rim = rim
			m.rim_tint = 0.4
			m.next_pass = outline
			mi.set_surface_override_material(i, m)


## Connects to a fighter and an AnimationPlayer (the model's, or a test's).
## A null player leaves the visual idle.
func attach(f: Fighter, p: AnimationPlayer) -> void:
	fighter = f
	player = p
	set_physics_process(player != null and fighter != null)
	if player == null:
		return
	player.stop()
	for path in placeholder_paths:
		var n := get_node_or_null(path) as Node3D
		if n == null and fighter != null:
			n = fighter.get_node_or_null(path) as Node3D
		if n != null:
			n.visible = false


func _physics_process(_delta: float) -> void:
	update_pose()


## Poses the model for the fighter's current state and frame. Public so tests
## and tools can call it directly.
func update_pose() -> void:
	if fighter == null or player == null:
		return
	var s := fighter.body_scale()
	scale = Vector3(float(fighter.facing) * s if mirror_by_facing else s, s, s)
	_apply_travel_tilt()
	visible = fighter.state != &"ko"
	if fighter.hitlag_frames > 0:
		return  # frozen: hold the pose
	_track_double_jump()
	var r := FighterAnimMap.resolve(fighter, player.has_animation, {"double_jump_frame": _double_jump_frame()})
	_report_missing(r.wanted, r.action)
	if r.action == &"":
		return
	var anim := player.get_animation(r.action)
	var t := FighterAnimMap.time_for(anim.length, r.frame, FighterAnimMap.is_loop(r.action))
	if player.current_animation != r.action:
		player.play(r.action, 0.0, 0.0)  # speed 0: only seeks move it
	player.seek(t, true)
	action = r.action
	action_frame = r.frame
	pose_applied.emit(action, action_frame)


## Rotates this node about the pivot so the travel pose lines up with the
## fighter's travel direction; upright (no rotation, no offset) otherwise.
func _apply_travel_tilt() -> void:
	var angle := 0.0
	var m := fighter.current_move
	if travel_tilt and m != null and m.travel_start > 0 and fighter.state in FighterAnimMap.MOVE_STATES 			and fighter.state_frame >= m.travel_start and fighter.state_frame <= m.travel_end:
		var dir: Vector2 = fighter.get(&"_travel_dir")
		# Aim relative to facing: +X forward, +Y up. Mirroring flips the sign.
		var aim := atan2(dir.y, absf(dir.x))
		angle = (aim - deg_to_rad(travel_pose_angle)) * float(fighter.facing)
	rotation.z = angle
	var pivot := Vector3(0.0, travel_pivot_height * fighter.body_scale(), 0.0)
	position = pivot - Basis(Vector3.BACK, angle) * pivot


## Wanted animations the model lacks, for the console or an import checker.
func missing_actions() -> Array:
	return missing.keys()


## Notices a double jump (jumps_left dropped while airborne) so the map can
## play double_jump from its first frame.
func _track_double_jump() -> void:
	var jumps := fighter.jumps_left
	if fighter.state != &"airborne":
		_dj_anchor = -1
	elif _last_jumps >= 0 and jumps < _last_jumps:
		_dj_anchor = fighter.state_frame
	_last_jumps = jumps


## Frame of the double jump animation (1-based), 0 if none is playing.
func _double_jump_frame() -> int:
	if _dj_anchor < 0:
		return 0
	var f := fighter.state_frame - _dj_anchor + 1
	return f if f <= FighterAnimMap.JUMP_FRAMES else 0


func _report_missing(wanted: StringName, shown: StringName) -> void:
	if wanted == shown or missing.has(wanted):
		return
	missing[wanted] = shown
	push_warning("FighterVisual: model has no '%s' animation, showing '%s' instead" % [wanted, shown if shown != &"" else "nothing"])
	animation_missing.emit(wanted)


func _find_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var p := _find_player(c)
		if p != null:
			return p
	return null
