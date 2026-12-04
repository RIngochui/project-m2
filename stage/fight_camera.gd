class_name FightCamera
extends Camera3D
## The fight camera: follows the target fighter and pulls back to fit the
## other fighters near it, never showing anything past the room's camera
## bounds. The room's blast lines are those bounds plus a margin (see
## BlastZones.from_bounds), so what you see is what you can be KO'd off.
##
## Visual only: it moves in _process, reads fighter positions and never
## writes gameplay state. KOs are decided in physics by the BlastZones.
##
## The camera looks straight down -z at the gameplay plane (z = 0); its x, y
## is the center of the view and its z is the distance (the zoom). fov is
## vertical (keep_aspect = KEEP_HEIGHT). The framing math is pure (framing(),
## view_rect()) so it can be tested without a scene.

## The fighter followed (the player). While it is KO'd the camera looks at
## its spawn point.
var target: Fighter
## The room's camera bounds (meters, gameplay plane). The view never goes
## past them. Zero size = no bounds. The room sets this.
var bounds := Rect2()
## Screen shake (visual only). Juice adds to it; the camera steps and applies it.
var shake := ScreenShake.new()
## Smoothed position before shake and the final bounds clamp.
var _rest := Vector3.ZERO

## Other fighters whose feet are within this distance of the target (meters)
## are framed too. Further ones are ignored.
@export var frame_radius := 14.0
## Space kept around the framed fighters, meters (x = sides, y = top and bottom).
@export var padding := Vector2(2.5, 2.0)
## Height of a fighter's box above its feet, meters (what is framed).
@export var body_height := 1.6
## View center sits this far above the framed box's center, meters (looks a
## little up, like the old fixed camera).
@export var look_up := 1.0
## Closest and farthest zoom (camera distance from the gameplay plane, meters).
## The bounds can force it closer than max_distance.
@export var min_distance := 14.0
@export var max_distance := 24.0
## How fast the camera catches up, per second (exponential; higher = snappier).
@export var follow_speed := 6.0
## How fast the zoom catches up, per second.
@export var zoom_speed := 3.0
## Aspect ratio used when there is no viewport yet.
const DEFAULT_ASPECT := 16.0 / 9.0


func _ready() -> void:
	if target != null:
		snap()


## Jumps straight to the framing (no smoothing), e.g. on room start.
func snap() -> void:
	_rest = framing(_focus(), _others(), _aspect())
	global_position = _rest
	_clamp_to_bounds()


func _physics_process(_delta: float) -> void:
	if not get_tree().paused:
		shake.step()  # shake counts frames, frozen while paused


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var goal := framing(_focus(), _others(), _aspect())
	var k := 1.0 - exp(-follow_speed * delta)
	var kz := 1.0 - exp(-zoom_speed * delta)
	_rest = Vector3(lerpf(_rest.x, goal.x, k), lerpf(_rest.y, goal.y, k), lerpf(_rest.z, goal.z, kz))
	var s := shake.offset()
	global_position = _rest + Vector3(s.x, s.y, 0.0)
	_clamp_to_bounds()


## Where the camera should sit (x, y = view center, z = distance) to frame
## `focus` and the `others` within frame_radius of it (meters, feet
## positions), for a view of `aspect` (width / height). Pure: uses only the
## exports, fov and bounds.
func framing(focus: Vector2, others: Array[Vector2], aspect: float) -> Vector3:
	var box := Rect2(focus, Vector2(0.0, body_height))
	for p in others:
		if p.distance_to(focus) <= frame_radius:
			box = box.merge(Rect2(p, Vector2(0.0, body_height)))
	box = box.grow_individual(padding.x, padding.y, padding.x, padding.y)
	var center := box.get_center() + Vector2(0.0, look_up)
	var tan_half := tan(deg_to_rad(fov * 0.5))
	var half_h := maxf(box.size.y * 0.5 + absf(look_up), box.size.x * 0.5 / aspect)
	var dist := clampf(half_h / tan_half, min_distance, max_distance)
	dist = minf(dist, max_distance_in_bounds(aspect))
	var half := Vector2(dist * tan_half * aspect, dist * tan_half)
	# Zoomed out as far as allowed and still too wide: keep the target in view.
	var room_x := maxf(half.x - padding.x, 0.0)
	var room_y := maxf(half.y - padding.y, 0.0)
	center.x = _clamp_between(center.x, focus.x - room_x, focus.x + room_x)
	center.y = _clamp_between(center.y, focus.y + body_height - room_y, focus.y + room_y)
	center = clamp_center(center, dist, aspect)
	return Vector3(center.x, center.y, dist)


## Farthest distance whose view still fits inside the bounds (INF without bounds).
func max_distance_in_bounds(aspect: float) -> float:
	if not bounds.has_area():
		return INF
	var tan_half := tan(deg_to_rad(fov * 0.5))
	return minf(bounds.size.y * 0.5, bounds.size.x * 0.5 / aspect) / tan_half


## The view center `c` (x, y) at `dist` pulled inside the bounds. A view
## wider (or taller) than the bounds centers on them on that axis.
func clamp_center(c: Vector2, dist: float, aspect: float) -> Vector2:
	if not bounds.has_area():
		return c
	var half := view_half(dist, fov, aspect)
	return Vector2(_clamp_axis(c.x, half.x, bounds.position.x, bounds.end.x),
			_clamp_axis(c.y, half.y, bounds.position.y, bounds.end.y))


## Half the view's width and height (meters) on the gameplay plane at `dist`.
static func view_half(dist: float, fov_deg: float, aspect: float) -> Vector2:
	var h := dist * tan(deg_to_rad(fov_deg * 0.5))
	return Vector2(h * aspect, h)


## What `cam` shows of the gameplay plane (z = 0), meters. Works for any
## Camera3D looking down -z (KoEffect uses it to stay on screen).
static func view_rect(cam: Camera3D) -> Rect2:
	var vp := cam.get_viewport()
	var size := vp.get_visible_rect().size if vp != null else Vector2.ZERO
	var aspect := size.x / size.y if size.y > 0.0 else DEFAULT_ASPECT
	var half := view_half(absf(cam.global_position.z), cam.fov, aspect)
	var c := Vector2(cam.global_position.x, cam.global_position.y)
	return Rect2(c - half, half * 2.0)


## clampf that takes the middle when lo > hi.
static func _clamp_between(v: float, lo: float, hi: float) -> float:
	if lo > hi:
		return (lo + hi) * 0.5
	return clampf(v, lo, hi)


static func _clamp_axis(v: float, half: float, lo: float, hi: float) -> float:
	if half * 2.0 >= hi - lo:
		return (lo + hi) * 0.5
	return clampf(v, lo + half, hi - half)


func _clamp_to_bounds() -> void:
	var aspect := _aspect()
	global_position.z = minf(global_position.z, max_distance_in_bounds(aspect))
	var c := clamp_center(Vector2(global_position.x, global_position.y), global_position.z, aspect)
	global_position.x = c.x
	global_position.y = c.y


func _aspect() -> float:
	var vp := get_viewport()
	if vp == null:
		return DEFAULT_ASPECT
	var size := vp.get_visible_rect().size
	return size.x / size.y if size.y > 0.0 else DEFAULT_ASPECT


func _focus() -> Vector2:
	if target == null or not is_instance_valid(target):
		return Vector2(global_position.x, global_position.y)
	var p := target.spawn_point if target.is_ko() else target.global_position
	return Vector2(p.x, p.y)


## Feet positions of the other fighters in the camera's room that aren't KO'd.
func _others() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var scope := get_parent()
	if scope == null or not is_inside_tree():
		return out
	for n in get_tree().get_nodes_in_group(&"fighters"):
		var f := n as Fighter
		if f == null or f == target or f.is_ko() or not scope.is_ancestor_of(f):
			continue
		out.append(Vector2(f.global_position.x, f.global_position.y))
	return out
