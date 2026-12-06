class_name ArenaDressing
extends Node3D
## Visual-only dressing for a run arena: gradient sky, a low sun, three
## skyline layers (real depth, so the camera gets parallax for free), what's
## under the floor (dock water and pilings, or a rooftop's building wall),
## floor trim, hazard-striped ledge caps, platform trim and supports, a
## graffiti tag or two, and the hatch grate. No collision, no gameplay.
## Behind the gameplay plane, props from the Blender kits (PropKit,
## tools/blender/make_props.py): a quay with warehouses, cranes, container
## stacks and lamps (docks); roof decks with water towers, AC units, sheds,
## antennas, skylights, neon signs and billboards (rooftops); the floating
## stage, the corporate tower, speakers and searchlights (boss).
##
## Built once from the layout and its ArenaSet. The "random" variety comes
## from an RNG seeded by the layout id, so the same layout always looks the
## same and nothing visual depends on the run or on frame timing.
##
## Art bible (docs/STYLE.md): muted, desaturated rooms; flat colours; faceted
## low poly; hazards in yellow/black stripes; our own made-up tags.

const DOCKS := 0
const ROOFTOPS := 1
const BOSS := 2
## Skyline layer depths (meters behind the gameplay plane) and how far each
## spreads sideways so the camera never sees past its ends.
const LAYER_Z := [-30.0, -48.0, -70.0]
const LAYER_HALF_WIDTH := [85.0, 115.0, 155.0]
const SKY_Z := -95.0
const HAZARD_YELLOW := Color(0.95, 0.76, 0.16)
const HAZARD_BLACK := Color(0.08, 0.08, 0.09)

var layout: ArenaLayout
var look: ArenaSet
var rng := RandomNumberGenerator.new()
var _mats := {}
## Searchlight beams (boss style), swept on the render clock.
var _beams: Array[Node3D] = []


func build(l: ArenaLayout, s: ArenaSet) -> void:
	layout = l
	look = s
	name = "Dressing"
	rng.seed = hash(String(l.id))
	_sky()
	for i in LAYER_Z.size():
		_skyline(i)
	_under_floor()
	if look.style == BOSS:
		_boss_stage()
	else:
		for r in l.floor_blocks:
			_floor_trim(r)
	match look.style:
		DOCKS: _docks_backdrop()
		ROOFTOPS: _roof_backdrop()
	_ledge_caps()
	for p in l.platforms:
		_platform_dress(p)
	if look.style != BOSS:
		_graffiti()


## Visual only: searchlight beams sway (render clock, no randomness).
func _process(_delta: float) -> void:
	if _beams.is_empty():
		return
	var t := Time.get_ticks_msec() * 0.001
	for i in _beams.size():
		_beams[i].rotation.z = sin(t * (0.35 + 0.08 * i) + i * 1.9) * 0.55


# --- Helpers --------------------------------------------------------------------

## Flat colour material, cached per colour. Unshaded for far silhouettes.
func _mat(c: Color, unshaded := false, emissive := false) -> StandardMaterial3D:
	var key := [c, unshaded, emissive]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.5
	_mats[key] = m
	return m


func _box(size: Vector3, at: Vector3, c: Color, unshaded := false, emissive := false) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = b
	mi.position = at
	mi.material_override = _mat(c, unshaded, emissive)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _cyl(r: float, h: float, at: Vector3, c: Color, sides := 6) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = sides
	m.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = at
	mi.material_override = _mat(c)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


# --- Sky and skyline ------------------------------------------------------------

func _sky() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 420.0
	var bottom := -60.0
	var horizon := 4.0
	var top := 160.0
	# Two bands: solid horizon colour below the horizon, gradient above.
	var rows := [[bottom, look.sky_horizon], [horizon, look.sky_horizon], [top, look.sky_top]]
	for i in rows.size() - 1:
		var y0: float = rows[i][0]
		var y1: float = rows[i + 1][0]
		var c0: Color = rows[i][1]
		var c1: Color = rows[i + 1][1]
		for v in [[-w, y0, c0], [w, y0, c0], [w, y1, c1], [-w, y0, c0], [w, y1, c1], [-w, y1, c1]]:
			st.set_color(v[2])
			st.add_vertex(Vector3(v[0], v[1], SKY_Z))
	var mi := MeshInstance3D.new()
	mi.name = "Sky"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	mi.material_override = m
	add_child(mi)
	if look.sun_disc.a > 0.0:
		var disc := CylinderMesh.new()
		disc.top_radius = 14.0
		disc.bottom_radius = 14.0
		disc.height = 0.1
		disc.radial_segments = 12
		var sun := MeshInstance3D.new()
		sun.name = "SunDisc"
		sun.mesh = disc
		sun.rotation_degrees = Vector3(90, 0, 0)
		sun.position = Vector3(-30.0, 10.0, SKY_Z + 1.0)
		sun.material_override = _mat(look.sun_disc, true)
		add_child(sun)


## One skyline layer: a row of buildings (and the set's props) in one flat
## colour, with a solid fill underneath so nothing shows below them.
func _skyline(layer: int) -> void:
	var z: float = LAYER_Z[layer]
	var half: float = LAYER_HALF_WIDTH[layer]
	var c: Color = look.skyline_colors[mini(layer, look.skyline_colors.size() - 1)]
	var base := -6.0 - layer * 4.0
	if look.style == BOSS:
		base = -26.0 - layer * 6.0  # the city far below the floating stage
	_box(Vector3(half * 2.0, 80.0, 1.0), Vector3(0, base - 40.0, z), c, true)
	var x := -half
	while x < half:
		var w := rng.randf_range(4.0, 9.0) * (1.0 + layer * 0.4)
		var h := rng.randf_range(6.0, 18.0) * (1.0 + layer * 0.5)
		if look.style == DOCKS:
			h *= 0.6  # warehouses sit low; cranes stand tall
		elif look.style == BOSS:
			h *= 1.7  # towers
		_box(Vector3(w, h, 2.0), Vector3(x + w * 0.5, base + h * 0.5, z), c, true)
		if layer == 0:
			_windows(x, w, base, h, z + 1.05)
		_skyline_prop(layer, x + w * 0.5, base + h, w, z, c)
		x += w + rng.randf_range(0.0, 2.0)


func _windows(x: float, w: float, base: float, h: float, z: float) -> void:
	var cols := int(w / 1.6)
	var rows := int(h / 2.2)
	for cx in cols:
		for cy in rows:
			if rng.randf() < (0.4 if look.style == BOSS else 0.18):
				var at := Vector3(x + 0.8 + cx * 1.6, base + 1.4 + cy * 2.2, z)
				_box(Vector3(0.7, 0.9, 0.05), at, look.window_color, true)


func _skyline_prop(layer: int, x: float, top: float, w: float, z: float, c: Color) -> void:
	var roll := rng.randf()
	if look.style == DOCKS:
		if roll < 0.12 and layer < 2:
			# Gantry crane: two legs, a boom and a cab.
			var h := rng.randf_range(16.0, 24.0)
			_box(Vector3(0.6, h, 0.6), Vector3(x - 2.5, top + h * 0.5, z), c, true)
			_box(Vector3(0.6, h, 0.6), Vector3(x + 2.5, top + h * 0.5, z), c, true)
			_box(Vector3(18.0, 1.0, 0.6), Vector3(x + 4.0, top + h, z), c, true)
			_box(Vector3(2.0, 1.6, 0.6), Vector3(x + 1.0, top + h - 1.3, z), c, true)
		elif roll < 0.4:
			# Stacked shipping containers.
			for k in rng.randi_range(1, 3):
				_box(Vector3(5.0, 2.4, 2.0), Vector3(x + rng.randf_range(-1.0, 1.0), top + 1.2 + k * 2.4, z), c, true)
	else:
		if roll < 0.18:
			# Water tower on legs.
			_box(Vector3(0.3, 3.0, 0.3), Vector3(x - 0.9, top + 1.5, z), c, true)
			_box(Vector3(0.3, 3.0, 0.3), Vector3(x + 0.9, top + 1.5, z), c, true)
			_box(Vector3(2.8, 3.2, 2.0), Vector3(x, top + 4.6, z), c, true)
			_box(Vector3(3.2, 0.6, 2.0), Vector3(x, top + 6.5, z), c, true)
		elif roll < 0.4:
			# Antenna mast.
			var h := rng.randf_range(4.0, 9.0)
			_box(Vector3(0.25, h, 0.25), Vector3(x + rng.randf_range(-w * 0.3, w * 0.3), top + h * 0.5, z), c, true)
		elif roll < 0.55:
			# Billboard on two legs.
			_box(Vector3(w * 0.8, 3.0, 0.4), Vector3(x, top + 3.5, z), c, true)
			for sx in [-0.3, 0.3]:
				_box(Vector3(0.3, 2.2, 0.3), Vector3(x + sx * w, top + 1.1, z), c, true)


# --- Under the floor ------------------------------------------------------------

func _under_floor() -> void:
	if look.style == BOSS:
		return  # floating: nothing under the stage but the city far below
	if look.style == DOCKS:
		# Dark water below and wooden pilings under every floor block.
		_box(Vector3(400.0, 0.4, 60.0), Vector3(0, -9.5, -10.0), look.under_color, true)
		for r in layout.floor_blocks:
			if not is_zero_approx(r.end.y):
				continue
			var x := r.position.x + 0.8
			while x < r.end.x - 0.5:
				_cyl(0.28, 6.0, Vector3(x, r.position.y - 3.0, 0.3), look.trim_color.darkened(0.45))
				x += 3.0
	else:
		# The building under the roof: wall down out of view, with a ledge
		# cornice and a few dark windows.
		for r in layout.floor_blocks:
			if not is_zero_approx(r.end.y) or r.position.y > -1.0:
				continue
			var h := 40.0
			_box(Vector3(r.size.x, h, 1.8), Vector3(r.get_center().x, r.position.y - h * 0.5, -0.2), look.under_color)
			var wx := r.position.x + 1.2
			while wx < r.end.x - 1.0:
				for wy in 3:
					_box(Vector3(0.9, 1.2, 0.05), Vector3(wx, r.position.y - 2.0 - wy * 3.0, 0.72),
							look.under_color.darkened(0.5))
				wx += 2.4


# --- Floor, ledges, platforms -----------------------------------------------------

## Lift for dressing that sits on a surface, so its faces never share a
## plane with the floor (that z-fights: the floor flickers).
const LIFT := 0.006


## A lighter strip along the top front edge of each floor block. A thin
## strip at the front, its top just above the floor's, never coplanar.
func _floor_trim(r: Rect2) -> void:
	_box(Vector3(r.size.x + 0.02, 0.22, 0.3), Vector3(r.get_center().x, r.end.y - 0.11 + LIFT, 0.89), look.trim_color)
	if look.style == ROOFTOPS and is_zero_approx(r.end.y):
		_box(Vector3(r.size.x, 0.35, 0.25), Vector3(r.get_center().x, r.end.y + 0.17, -0.95), look.trim_color)


## Yellow/black striped caps on every ledge corner so grabbable edges read.
func _ledge_caps() -> void:
	for c in _ledge_points():
		var root := Node3D.new()
		root.name = "LedgeCap"
		root.position = Vector3(c.x - c.z * 0.25, c.y - 0.2 + LIFT * 2.0, 0.0)
		add_child(root, true)
		for k in 4:
			var stripe := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(0.52, 0.1, 2.12)
			stripe.mesh = b
			stripe.position = Vector3(0, 0.15 - k * 0.1, 0)
			stripe.material_override = _mat(HAZARD_YELLOW if k % 2 == 0 else HAZARD_BLACK)
			root.add_child(stripe)


func _ledge_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var p := get_parent() as Arena
	if p != null:
		for n in p.get_children():
			if n is Ledge:
				out.append(Vector3(n.position.x, n.position.y, (n as Ledge).facing_out))
	return out


## Platform trim and a catwalk under it (grate with a back railing, from
## the set's prop kit, stretched to the platform's width).
func _platform_dress(p: Vector3) -> void:
	_box(Vector3(p.z, 0.08, 1.7), Vector3(p.x, p.y - 0.02, 0.0), look.trim_color.lightened(0.15))
	var walk := _prop(&"docks" if look.style == DOCKS else &"rooftop", &"Catwalk", Vector3(p.x, p.y - 0.065, 0.0))
	if walk != null:
		walk.scale = Vector3(p.z / 4.0, 1.0, 1.0)


## One or two made-up tags on floor faces: a few slanted strokes in paint
## colours (our own marks, no real lettering).
func _graffiti() -> void:
	var faces: Array[Rect2] = []
	for r in layout.floor_blocks:
		if r.size.x >= 6.0 and r.size.y >= 2.0:
			faces.append(r)
	var count := mini(faces.size(), 2)
	for i in count:
		var r: Rect2 = faces[rng.randi_range(0, faces.size() - 1)]
		var cx := rng.randf_range(r.position.x + 2.0, r.end.x - 2.0)
		var cy := r.end.y - rng.randf_range(1.0, 1.8)
		var col: Color = look.paint_colors[rng.randi_range(0, look.paint_colors.size() - 1)]
		var tag := Node3D.new()
		tag.name = "Tag"
		tag.position = Vector3(cx, cy, 1.05)
		add_child(tag, true)
		var x := -1.2
		for s in rng.randi_range(3, 5):
			var stroke := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(0.14, rng.randf_range(0.5, 0.9), 0.02)
			stroke.mesh = b
			stroke.position = Vector3(x, rng.randf_range(-0.15, 0.15), 0)
			stroke.rotation_degrees.z = rng.randf_range(-35.0, 35.0)
			stroke.material_override = _mat(col, true)
			tag.add_child(stroke)
			x += rng.randf_range(0.35, 0.6)
		var under := MeshInstance3D.new()
		var ub := BoxMesh.new()
		ub.size = Vector3(x + 1.4, 0.08, 0.02)
		under.mesh = ub
		under.position = Vector3(x * 0.5 - 0.6, -0.55, 0)
		under.rotation_degrees.z = rng.randf_range(-6.0, 6.0)
		under.material_override = _mat(col.darkened(0.2), true)
		tag.add_child(under)


# --- Kit props behind the gameplay plane -------------------------------------------

## A kit piece at `at` (its base), scaled `s`, mirrored if `flip`.
func _prop(kit: StringName, piece: StringName, at: Vector3, s := 1.0, flip := false) -> Node3D:
	var p := PropKit.piece(kit, piece)
	if p == null:
		return null
	p.position = at
	p.scale = Vector3(-s if flip else s, s, s)
	add_child(p)
	return p


## The docks: a quay deck a little below and behind the fight floor (so pits
## still read as drops into the water), warehouses and cranes at the back,
## container stacks in the middle, lamps, bollards and crates at the edge.
func _docks_backdrop() -> void:
	var deck := -1.2
	_box(Vector3(140.0, 6.0, 22.0), Vector3(0.0, deck - 3.0, -14.0), look.floor_color.darkened(0.3))
	_box(Vector3(140.0, 0.3, 0.3), Vector3(0.0, deck - 0.12, -3.05), look.trim_color.darkened(0.25))
	var x := -52.0
	while x < 52.0:
		if rng.randf() < 0.6:
			_prop(&"docks", &"Warehouse", Vector3(x + 7.0, deck, -19.5))
		x += rng.randf_range(16.0, 22.0)
	for i in 2:
		_prop(&"docks", &"Crane", Vector3(rng.randf_range(-34.0, 34.0), deck, -24.0), 1.0, rng.randf() < 0.5)
	var boxes: Array[StringName] = [&"ContainerBlue", &"ContainerRust", &"ContainerGreen"]
	x = -44.0
	while x < 44.0:
		if rng.randf() < 0.75:
			var z := rng.randf_range(-10.5, -8.0)
			for k in rng.randi_range(1, 3):
				var piece: StringName = boxes[rng.randi_range(0, boxes.size() - 1)]
				if k == 0 and rng.randf() < 0.2:
					piece = &"ContainerOpen"
				_prop(&"docks", piece, Vector3(x + rng.randf_range(-0.4, 0.4), deck + k * 2.62, z))
		x += rng.randf_range(6.6, 9.5)
	x = -40.0 + rng.randf_range(0.0, 4.0)
	while x < 40.0:
		_prop(&"docks", &"LampPost", Vector3(x, deck, -3.9), 1.0, rng.randf() < 0.5)
		x += rng.randf_range(9.0, 13.0)
	x = -38.0
	while x < 38.0:
		var roll := rng.randf()
		if roll < 0.3:
			_prop(&"docks", &"Bollard", Vector3(x, deck, -3.6))
		elif roll < 0.6:
			for k in rng.randi_range(1, 3):
				var piece: StringName = &"Crate" if rng.randf() < 0.6 else &"CrateSteel"
				_prop(&"docks", piece, Vector3(x + k * 1.05, deck, rng.randf_range(-5.2, -4.4)))
		elif roll < 0.7:
			_prop(&"docks", &"Rocks", Vector3(x, deck, -5.0))
		x += rng.randf_range(3.0, 6.0)


## The rooftops: each roof-level floor block continues back as a roof deck
## (a little lower, so pits between buildings still read), plus a lower
## neighbouring roof past each end, all dressed with rooftop clutter.
func _roof_backdrop() -> void:
	var lo := INF
	var hi := -INF
	for r in layout.floor_blocks:
		if not is_zero_approx(r.end.y) or r.position.y > -1.0:
			continue
		lo = minf(lo, r.position.x)
		hi = maxf(hi, r.end.x)
		_roof_deck(r.position.x, r.end.x, -0.3, false)
	if lo < hi:
		_roof_deck(hi + 3.0, hi + 24.0, -3.0, true)
		_roof_deck(lo - 24.0, lo - 3.0, -3.6, true)


## Rooftop clutter: [piece, width (m), depth z, lift (m), weight].
const ROOF_PROPS := [
	[&"AC", 1.6, -2.6, 0.0, 3], [&"Vent", 1.0, -2.2, 0.0, 2], [&"Rubble", 1.8, -2.1, 0.0, 1],
	[&"Skylight", 1.8, -3.6, 0.0, 2], [&"WaterTower", 2.6, -6.2, 0.0, 2], [&"Antenna", 1.5, -5.0, 0.0, 2],
	[&"Shed", 2.3, -6.8, 0.0, 2], [&"NeonBolt", 1.2, -4.2, 1.3, 1], [&"NeonEye", 1.2, -4.2, 1.3, 1],
	[&"Billboard", 5.4, -8.6, 0.0, 1],
]


func _roof_deck(x0: float, x1: float, top: float, neighbour: bool) -> void:
	var w := x1 - x0
	var cx := (x0 + x1) * 0.5
	_box(Vector3(w, 40.0, 9.6), Vector3(cx, top - 20.02, -5.85), look.under_color.lightened(0.12))
	_box(Vector3(w, 0.04, 9.6), Vector3(cx, top, -5.85), look.floor_color.darkened(0.15))
	_box(Vector3(w, 0.5, 0.3), Vector3(cx, top + 0.25, -10.5), look.trim_color)
	var total := 0
	for p in ROOF_PROPS:
		total += int(p[4])
	var x := x0 + rng.randf_range(0.5, 1.5)
	while x < x1 - 1.0:
		var roll := rng.randi_range(0, total - 1)
		var pick: Array = ROOF_PROPS[0]
		for p in ROOF_PROPS:
			roll -= int(p[4])
			if roll < 0:
				pick = p
				break
		var width: float = pick[1]
		if x + width > x1 - 0.3:
			break
		if rng.randf() < (0.35 if neighbour else 0.25):
			x += rng.randf_range(1.0, 2.5)  # a gap
			continue
		_prop(&"rooftop", pick[0], Vector3(x + width * 0.5, top + float(pick[3]), float(pick[2]) + rng.randf_range(-0.4, 0.4)),
				1.0, rng.randf() < 0.5 and pick[0] != &"Billboard")
		x += width + rng.randf_range(0.3, 1.6)


## The boss stage: the floating platform model replaces the grey floor box,
## the corporate tower stands behind it, speakers and searchlights on the
## back corners, billboards on neighbouring towers.
func _boss_stage() -> void:
	var arena := get_parent() as Arena
	for r in layout.floor_blocks:
		if not is_zero_approx(r.end.y):
			continue
		var plat := _prop(&"boss", &"BossPlatform", Vector3(r.get_center().x, 0.0, 0.0))
		if plat == null:
			continue
		plat.scale = Vector3(r.size.x / 18.0, 1.0, 1.0)
		if arena != null:
			_hide_floor_mesh(arena, r)
	_prop(&"boss", &"Tower", Vector3(0.0, -4.0, -17.0))
	for sx in [-1.0, 1.0]:
		var half := layout.half_width
		_prop(&"boss", &"Speakers", Vector3(sx * (half - 2.4), 0.0, -0.8), 0.8)
		var light := _prop(&"boss", &"Searchlight", Vector3(sx * (half - 0.9), 0.0, -0.75), 0.9)
		if light != null:
			_beam(Vector3(sx * (half - 0.9), 0.9, -0.95))
	for at in [Vector3(-15.0, -2.0, -13.0), Vector3(16.0, 1.0, -16.0)]:
		_box(Vector3(5.0, 40.0, 4.0), Vector3(at.x, at.y - 20.0, at.z + 1.0), look.skyline_colors[0])
		_prop(&"boss", &"Billboard", at)
	_beam(Vector3(-24.0, -20.0, -40.0))
	_beam(Vector3(26.0, -22.0, -46.0))


## Hides the grey box mesh of the floor block at `r` (its collision stays).
func _hide_floor_mesh(arena: Arena, r: Rect2) -> void:
	for n in arena.get_children():
		if n is StaticBody3D and (n as Node3D).position.is_equal_approx(Vector3(r.get_center().x, r.get_center().y, 0.0)):
			for c in n.get_children():
				if c is MeshInstance3D:
					(c as MeshInstance3D).visible = false


## A pale searchlight beam from `at`, pointing up; swept in _process.
func _beam(at: Vector3) -> void:
	var pivot := Node3D.new()
	pivot.name = "Beam"
	pivot.position = at
	add_child(pivot, true)
	var cone := CylinderMesh.new()
	cone.top_radius = 2.2
	cone.bottom_radius = 0.2
	cone.height = 40.0
	cone.radial_segments = 8
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.mesh = cone
	mi.position = Vector3(0.0, 20.0, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(0.75, 0.85, 1.0, 0.07)
	mi.material_override = m
	pivot.add_child(mi)
	_beams.append(pivot)
