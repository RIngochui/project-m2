class_name Arena
extends Node3D
## Builds one run arena from an ArenaLayout: floor blocks (solid, collision
## layer 1), ledges on every exposed floor corner inside the barriers,
## platforms, traps, the two side barriers and the floor hatch. Also answers
## where the player is relative to the exits.
##
## Build it before adding it to the tree (or call build() then add it): its
## platforms, ledges, traps and barriers join their groups on _ready.

## How far past a barrier line the player must walk to take a side exit (m).
const SIDE_EXIT_PAST := 0.8
## How far below the floor surface a fall through the open hatch counts (m).
const HATCH_EXIT_BELOW := 1.2
## Ledges closer than this to a barrier line are skipped (m).
const LEDGE_BARRIER_GAP := 0.5

## Build the visual dressing (sky, skyline, trim, ledge caps). Off = gray boxes.
var dressed := true
var dressing: ArenaDressing
var layout: ArenaLayout
var arena_set: ArenaSet
var left_barrier: SideBarrier
var right_barrier: SideBarrier
## The hatch lid (solid) and the platform that replaces it when open.
var _hatch_lid: StaticBody3D
var _hatch_platform: Platform
var _hatch_open := false


func build(l: ArenaLayout, s: ArenaSet, first_trap_id := 1) -> void:
	layout = l
	arena_set = s
	name = "Arena_%s" % l.id
	var mat := StandardMaterial3D.new()
	mat.albedo_color = s.floor_color if s != null else Color(0.32, 0.34, 0.4)
	for r in l.floor_blocks:
		add_child(_block(r, mat))
	for c in _ledge_corners():
		var ledge := Ledge.new()
		ledge.position = Vector3(c.x, c.y, 0.0)
		ledge.facing_out = int(c.z)
		add_child(ledge)
	for p in l.platforms:
		var plat := Platform.new()
		plat.position = Vector3(p.x, p.y, 0.0)
		plat.width = p.z
		add_child(plat)
	var tid := first_trap_id
	for t in l.traps:
		add_child(_trap(t, tid))
		tid += 1
	if l.barriers:
		left_barrier = _barrier(-1)
		right_barrier = _barrier(1)
	if l.hatch.size != Vector2.ZERO:
		var lid_mat := StandardMaterial3D.new()
		lid_mat.albedo_color = mat.albedo_color.lightened(0.25)
		_hatch_lid = _block(l.hatch, lid_mat)
		_hatch_lid.name = "HatchLid"
		add_child(_hatch_lid)
		_hatch_platform = Platform.new()
		_hatch_platform.name = "HatchPlatform"
		_hatch_platform.position = Vector3(l.hatch.get_center().x, l.hatch.end.y, 0.0)
		_hatch_platform.width = l.hatch.size.x
	if dressed and s != null:
		dressing = ArenaDressing.new()
		add_child(dressing)
		dressing.build(l, s)


## Closes or opens the side barriers. `left` / `right` = that side's exit open.
func set_exits(left: bool, right: bool, down: bool) -> void:
	if left_barrier != null:
		left_barrier.open = left
		right_barrier.open = right
	set_hatch_open(down)


## True if the side exit on `side` (-1 left, 1 right) is open.
func side_open(side: int) -> bool:
	var b := left_barrier if side < 0 else right_barrier
	return b != null and b.open


func set_hatch_open(o: bool) -> void:
	if _hatch_lid == null or o == _hatch_open:
		return
	_hatch_open = o
	if o:
		remove_child(_hatch_lid)
		add_child(_hatch_platform)
	else:
		remove_child(_hatch_platform)
		add_child(_hatch_lid)


func is_hatch_open() -> bool:
	return _hatch_open


func has_hatch() -> bool:
	return _hatch_lid != null


## Which open exit `pos` (a fighter's feet) has taken: &"left", &"right",
## &"top", &"bottom", or &"" for none. `top_open` says whether the top exit is
## open (the side and hatch exits know from their barrier and hatch).
func exit_taken(world_pos: Vector3, top_open: bool) -> StringName:
	var pos := world_pos - global_position
	if side_open(1) and pos.x > layout.half_width + SIDE_EXIT_PAST:
		return &"right"
	if side_open(-1) and pos.x < -layout.half_width - SIDE_EXIT_PAST:
		return &"left"
	if top_open and layout.top_exit.size != Vector2.ZERO and layout.top_exit.has_point(Vector2(pos.x, pos.y)):
		return &"top"
	if _hatch_open and pos.y < layout.hatch.end.y - HATCH_EXIT_BELOW \
			and pos.x >= layout.hatch.position.x - 0.3 and pos.x <= layout.hatch.end.x + 0.3:
		return &"bottom"
	return &""


## Where the player appears entering from `side` (&"left" = came in through
## the left edge, &"bottom" = up through the hatch, ...). Feet position, in
## the arena's parent space (the arena is placed at `position`).
func entry_point(side: StringName) -> Vector3:
	var p: Vector2 = layout.entry_left
	match side:
		&"right": p = layout.entry_right
		&"bottom": p = layout.entry_bottom
		&"top": p = layout.entry_top
	return position + Vector3(p.x, p.y, 0.0)


## Enemy spawn `i` (cycles), feet position.
func enemy_spawn(i: int) -> Vector3:
	if layout.enemy_spawns.is_empty():
		return position + Vector3(0.0, 1.0, 0.0)
	var p: Vector2 = layout.enemy_spawns[i % layout.enemy_spawns.size()]
	return position + Vector3(p.x, p.y, 0.0)


func traps() -> Array[Trap]:
	var out: Array[Trap] = []
	for c in get_children():
		if c is Trap:
			out.append(c)
	return out


func _notification(what: int) -> void:
	# The hatch lid and platform swap in and out; free the one not attached.
	if what == NOTIFICATION_PREDELETE:
		for n: Node in [_hatch_lid, _hatch_platform]:
			if n != null and n.get_parent() == null:
				n.free()


func _block(r: Rect2, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(r.get_center().x, r.get_center().y, 0.0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(r.size.x, r.size.y, 2.0)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	return body


## Top corners of floor blocks that are open to the air on their outer side
## (no block continues the surface there) and inside the barriers. Each is
## (x, y, facing_out).
func _ledge_corners() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var blocks: Array[Rect2] = layout.floor_blocks.duplicate()
	if layout.hatch.size != Vector2.ZERO:
		blocks.append(layout.hatch)  # the lid continues the floor: no ledges at the hatch
	for r in layout.floor_blocks:
		for side in [-1, 1]:
			var x: float = r.position.x if side < 0 else r.end.x
			var y: float = r.end.y
			if layout.barriers and absf(x) > layout.half_width - LEDGE_BARRIER_GAP:
				continue
			var probe := Vector2(x + side * 0.05, y - 0.05)
			var covered := false
			for o in blocks:
				if o != r and o.has_point(probe):
					covered = true
					break
			if not covered:
				out.append(Vector3(x, y, side))
	return out


func _trap(t: ArenaTrap, id: int) -> Trap:
	var trap: Trap
	match t.kind:
		ArenaTrap.Kind.FAN: trap = VentFan.new()
		ArenaTrap.Kind.COMPACTOR: trap = TrashCompactor.new()
		_: trap = ElectricFence.new()
	trap.position = Vector3(t.at.x, t.at.y, 0.0)
	trap.facing = t.facing
	trap.trap_id = id
	return trap


func _barrier(side: int) -> SideBarrier:
	var b := SideBarrier.new()
	b.name = "BarrierLeft" if side < 0 else "BarrierRight"
	b.side = side
	b.position = Vector3(layout.half_width * side, 0.0, 0.0)
	add_child(b)
	return b
