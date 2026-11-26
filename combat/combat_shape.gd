class_name CombatShape
extends RefCounted
## A capsule in the gameplay plane (a circle when a == b), in Melee units in
## world space. Hitboxes and hurtboxes both resolve to these, and the hitbox
## view draws exactly these, so what you see is what is tested.
##
## Plain 2D math only, so hit detection is deterministic and independent of
## the physics engine.

var a := Vector2.ZERO
var b := Vector2.ZERO
var radius := 0.0


static func circle(center: Vector2, r: float) -> CombatShape:
	return capsule(center, center, r)


static func capsule(p: Vector2, q: Vector2, r: float) -> CombatShape:
	var s := CombatShape.new()
	s.a = p
	s.b = q
	s.radius = r
	return s


## Touching counts as overlapping.
func overlaps(other: CombatShape) -> bool:
	return segment_distance(a, b, other.a, other.b) <= radius + other.radius


static func segment_distance(p1: Vector2, q1: Vector2, p2: Vector2, q2: Vector2) -> float:
	if _segments_cross(p1, q1, p2, q2):
		return 0.0
	return minf(minf(point_segment_distance(p1, p2, q2), point_segment_distance(q1, p2, q2)),
			minf(point_segment_distance(p2, p1, q1), point_segment_distance(q2, p1, q1)))


static func point_segment_distance(p: Vector2, s0: Vector2, s1: Vector2) -> float:
	var d := s1 - s0
	var len_sq := d.length_squared()
	if len_sq == 0.0:
		return p.distance_to(s0)
	var t := clampf((p - s0).dot(d) / len_sq, 0.0, 1.0)
	return p.distance_to(s0 + d * t)


## Proper crossing only; touching and collinear cases are covered by the
## point distances in segment_distance().
static func _segments_cross(p1: Vector2, q1: Vector2, p2: Vector2, q2: Vector2) -> bool:
	var d1 := (q2 - p2).cross(p1 - p2)
	var d2 := (q2 - p2).cross(q1 - p2)
	var d3 := (q1 - p1).cross(p2 - p1)
	var d4 := (q1 - p1).cross(q2 - p1)
	return ((d1 > 0.0 and d2 < 0.0) or (d1 < 0.0 and d2 > 0.0)) \
		and ((d3 > 0.0 and d4 < 0.0) or (d3 < 0.0 and d4 > 0.0))
