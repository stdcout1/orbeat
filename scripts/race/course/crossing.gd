class_name Crossing
extends RefCounted

const CORE := Orb.RACE_RADIUS
const FRONT_EDGE := 1.45
const MOON_OFFSET := 3.5
const GLASS_SCALE := 1.5
const EYE_RADIUS := 1.30
const SLIT_HALF_HEIGHT := 1.18
const PRISM := [Vector2(0, 1.6), Vector2(-1.38564, -0.8), Vector2(1.38564, -0.8)]

var time_ms: int
var center: Vector2
var radius: float
var front := 0.0
var kind := "planet"
var family := ""
var start_ms := 0
var side := 1.0
var release_ms := 0


static func from_mark(mark: FlightPhrases.Mark) -> Crossing:
	var pass_by := Crossing.new()
	pass_by.kind = mark.kind
	pass_by.family = mark.family
	pass_by.time_ms = mark.time_ms
	pass_by.start_ms = mark.start_ms
	pass_by.side = mark.side
	pass_by.release_ms = mark.release_ms
	match mark.kind:
		"glass":
			pass_by.center.x = 0.46 * mark.side
		"stone":
			pass_by.center.x = 2.25 * mark.side
			pass_by.radius = 2.76
		"tide":
			pass_by.center.x = 2.36 * mark.side
			pass_by.radius = 1.54
		"moons", "exit":
			pass_by.radius = 2.18
			if mark.kind == "exit":
				pass_by.center.x = mark.side * 1.08
		"slit":
			pass_by.center.y = -0.93 * mark.side
		"eye":
			pass_by.center = Vector2(mark.side * 0.82, mark.height)
	return pass_by


func paired() -> bool:
	return kind == "moons" or kind == "exit"


func clearance(xy: Vector2) -> float:
	var offset := xy - center
	match kind:
		"eye":
			return EYE_RADIUS - offset.length() - CORE
		"slit":
			return SLIT_HALF_HEIGHT - absf(offset.y) - CORE
		"glass":
			return -_triangle_distance(offset / GLASS_SCALE) * GLASS_SCALE - CORE
		"moons", "exit":
			offset.x = absf(offset.x) - MOON_OFFSET
	var gap := offset.length() - radius - CORE
	return minf(gap, FRONT_EDGE - front * xy.x - CORE) if front != 0.0 else gap


func gravity(xy: Vector2) -> Vector2:
	if not radius:
		return Vector2.ZERO
	var delta := center - xy
	if paired():
		var arm := MOON_OFFSET * Vector2.RIGHT
		return (_pull(delta - arm) + _pull(delta + arm)).limit_length()
	return _pull(delta)


func _pull(offset: Vector2) -> Vector2:
	var reach := radius + CORE
	return offset.normalized() * (1.0 - smoothstep(reach, reach + 3.0, offset.length()))


func _triangle_distance(p: Vector2) -> float:
	var outside := false
	var nearest := INF
	for i in PRISM.size():
		var a: Vector2 = PRISM[i - 1]
		var b: Vector2 = PRISM[i]
		outside = outside or (b - a).cross(p - a) < 0
		nearest = minf(nearest, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	return nearest if outside else -nearest
