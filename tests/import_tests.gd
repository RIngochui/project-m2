extends SceneTree
## End-to-end test of the Blender -> Godot pipeline on a real exported model.
##
## tests/fixtures/test_rig.glb is a tiny 6-bone box figure with two actions
## (`idle`, `jab_1`), built in Blender by tools/blender/make_test_rig.py and
## exported by tools/blender/export_glb.py (tools/blender/build_test_rig.sh
## rebuilds both). Blender also wrote test_rig.expected.json: where the hand
## bone is on every frame of every action, in Godot axes. This test imports the
## .glb the normal way, plays it through FighterVisual on a real Fighter, and
## checks the hand lands on the same spot on every frame, so the export axes,
## frame timing, import settings and the state -> animation map all agree.
##
## Run from the project folder:
##   godot --headless --fixed-fps 60 --script res://tests/import_tests.gd
## Exit code is the number of failed cases.

const MODEL := "res://tests/fixtures/test_rig.glb"
const EXPECTED := "res://tests/fixtures/test_rig.expected.json"
const BONES := ["root", "hips", "chest", "head", "arm_R", "hand_R"]
const TOLERANCE := 0.002  # meters

var fighter: Fighter
var visual: FighterVisual
var skeleton: Skeleton3D
var expected: Dictionary = {}
var failures := 0
var results: Array[String] = []


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	var scene := load(MODEL) as PackedScene
	_check("Fixture .glb imports as a scene", scene != null, MODEL)
	expected = JSON.parse_string(FileAccess.get_file_as_string(EXPECTED)) if FileAccess.file_exists(EXPECTED) else {}
	_check("Expected poses from Blender are present", expected.has("jab_1") and expected.has("idle"), EXPECTED)
	if scene == null or expected.is_empty():
		_finish()
		return
	fighter = (load("res://fighter/fighter.tscn") as PackedScene).instantiate()
	fighter.use_player_input = false
	fighter.world_driven = true  # states are set by hand; nothing ticks it
	root.add_child(fighter)
	visual = FighterVisual.new()
	visual.model_scene = scene
	visual.placeholder_paths = [^"Visual/Body"]
	fighter.add_child(visual)
	await process_frame
	skeleton = _find_skeleton(visual)

	_case_structure()
	_case_lengths_and_keys()
	_case_jab_every_frame()
	_case_idle_every_frame_and_loop()
	_case_mirror()
	_case_state_mapping()
	_finish()


func _finish() -> void:
	print("\n".join(results))
	print("\n%d failed" % failures)
	quit(failures)


# --- Harness -------------------------------------------------------------------

func _check(name: String, ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
	results.append("%s  %s  (%s)" % ["PASS" if ok else "FAIL", name, detail])


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s != null:
			return s
	return null


func _pose(state: StringName, frame: int, move_id := &"") -> void:
	if move_id != &"":
		fighter.current_move = MoveData.new()
		fighter.current_move.id = move_id
	fighter.state = state
	fighter.state_frame = frame
	fighter.hitlag_frames = 0
	visual.update_pose()


## hand_R's position relative to the fighter (feet at the origin), meters.
func _hand() -> Vector3:
	skeleton.force_update_all_bone_transforms()
	var idx := skeleton.find_bone("hand_R")
	var world := skeleton.global_transform * skeleton.get_bone_global_pose(idx).origin
	return fighter.global_transform.affine_inverse() * world


func _want(action: String, frame: int) -> Vector3:
	var p: Array = expected[action]["hand_R"][str(frame)]
	return Vector3(p[0], p[1], p[2]) * fighter.body_scale()  # the model is drawn at body_scale


## Worst distance between the shown hand and Blender's, over `frames`.
## Returns [max_error, worst_frame].
func _compare(state: StringName, action: String, frames: Array, move_id := &"") -> Array:
	var worst := 0.0
	var at := -1
	for f: int in frames:
		_pose(state, f, move_id)
		var err := _hand().distance_to(_want(action, f))
		if err > worst:
			worst = err
			at = f
	return [worst, at]


# --- Cases ----------------------------------------------------------------------

func _case_structure() -> void:
	var p := visual.player
	_check("Model has an AnimationPlayer the visual found", p != null, "player=%s" % p)
	var names: Array = []
	if skeleton != null:
		for i in skeleton.get_bone_count():
			names.append(skeleton.get_bone_name(i))
	var all_bones := BONES.all(func(b: String) -> bool: return b in names)
	_check("Skeleton keeps the Blender bone names", skeleton != null and all_bones, "bones=%s" % [names])
	_check("Actions import under their Blender names",
		p != null and p.has_animation(&"idle") and p.has_animation(&"jab_1"),
		"animations=%s" % [p.get_animation_list() if p else []])
	var body := fighter.get_node_or_null("Visual/Body") as Node3D
	_check("Placeholder capsule hides once the model plays", body != null and not body.visible,
		"Visual/Body visible=%s" % (body.visible if body else "missing"))


func _case_lengths_and_keys() -> void:
	var p := visual.player
	var jab := p.get_animation(&"jab_1")
	var idle := p.get_animation(&"idle")
	_check("jab_1 is 21 frames long (frame 1 at time 0)", is_equal_approx(jab.length * 60.0, 20.0),
		"length %.4f s = %.2f frame steps" % [jab.length, jab.length * 60.0])
	_check("idle is a 60-frame loop (61 keyed frames)", is_equal_approx(idle.length * 60.0, 60.0),
		"length %.4f s" % idle.length)
	# Godot's import default is 30 fps, which resamples away every other frame
	# (measured: the hand drifts 6 mm on jab_1). Models must import at 60.
	var cfg := ConfigFile.new()
	var fps: Variant = cfg.get_value("params", "animation/fps", 30) if cfg.load(MODEL + ".import") == OK else null
	_check("Import is set to 60 fps (Godot's default 30 drops frames)", fps == 60,
		"%s.import animation/fps=%s" % [MODEL.get_file(), fps])


func _case_jab_every_frame() -> void:
	var r := _compare(&"attack", "jab_1", range(1, 22), &"jab_1")
	_check("jab_1: hand matches Blender on every frame 1-21", r[0] < TOLERANCE,
		"worst %.4f m on frame %d" % [r[0], r[1]])
	_pose(&"attack", 3, &"jab_1")
	var h := _hand()
	_check("jab_1 frame 3 (first hit frame): fist forward along +X", h.x > 0.35 * fighter.body_scale() and absf(h.y - 1.35 * fighter.body_scale()) < 0.02,
		"hand %s" % h)
	_pose(&"attack", 40, &"jab_1")
	var held := _hand().distance_to(_want("jab_1", 21))
	_check("Past frame 21 the last pose holds", held < TOLERANCE, "off by %.4f m" % held)


func _case_idle_every_frame_and_loop() -> void:
	var r := _compare(&"idle", "idle", range(1, 62))
	_check("idle: hand matches Blender on every frame 1-61", r[0] < TOLERANCE,
		"worst %.4f m on frame %d" % [r[0], r[1]])
	var worst := 0.0
	for f in [62, 70, 91, 121]:
		_pose(&"idle", f)
		worst = maxf(worst, _hand().distance_to(_want("idle", (f - 1) % 60 + 1)))
	_check("idle loops every 60 frames", worst < TOLERANCE, "worst %.4f m" % worst)


func _case_mirror() -> void:
	fighter.facing = -1
	_pose(&"attack", 3, &"jab_1")
	var h := _hand()
	fighter.facing = 1
	var want := _want("jab_1", 3)
	_check("Facing left mirrors the model (fist toward -X)",
		absf(h.x + want.x) < TOLERANCE and absf(h.y - want.y) < TOLERANCE, "hand %s, want x=%.3f" % [h, -want.x])


func _case_state_mapping() -> void:
	_pose(&"idle", 10)
	var a1 := visual.action
	_pose(&"attack", 4, &"jab_1")
	var a2 := visual.action
	_pose(&"walk", 5)
	var a3 := visual.action
	_check("States map to the imported actions (idle, jab_1; walk falls back to idle)",
		a1 == &"idle" and a2 == &"jab_1" and a3 == &"idle" and &"walk" in visual.missing_actions(),
		"idle->%s, jab_1->%s, walk->%s, missing=%s" % [a1, a2, a3, visual.missing_actions()])
