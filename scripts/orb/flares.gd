class_name OrbFlares
extends MeshInstance3D
## Star flares: camera-facing ribbons along curling arcs out of the core. Each flare has its
## own reach, curl, root width and fan-out, and grows and retracts with its orb's breath,
## slightly out of step with its siblings.

const SEGMENTS := 36


class Arc:
	var dir: Vector3
	var side: Vector3
	var reach: float
	var curl: float
	var root: float
	var fan: float
	var speed: float
	var phase: float
	var lag: float
	var loop: bool


var arcs: Array[Arc] = []
var tidal := false
var pull := Vector3.ZERO
var sink := Vector3.ZERO
var _mesh := ImmediateMesh.new()


func _init(material: ShaderMaterial, seed: int, count: int) -> void:
	name = &"Flares"
	mesh = _mesh
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4.0
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for i in count:
		var arc := Arc.new()
		arc.dir = Vector3(
			rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.7), rng.randf_range(-0.6, 0.6)
		)
		arc.dir = arc.dir.normalized()
		var across := Vector3(
			rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)
		)
		arc.side = arc.dir.cross(across).normalized()
		var short := rng.randf() < 0.35
		arc.reach = rng.randf_range(0.7, 1.2) if short else rng.randf_range(1.2, 2.3)
		arc.curl = rng.randf_range(0.2, 1.3) * (1.0 if rng.randf() > 0.5 else -1.0)
		arc.root = rng.randf_range(0.02, 0.045)
		arc.fan = rng.randf_range(0.12, 0.42) if short else rng.randf_range(0.06, 0.24)
		arc.speed = rng.randf_range(0.5, 1.5)
		arc.phase = rng.randf() * TAU
		arc.lag = rng.randf_range(-0.25, 0.25)
		arc.loop = rng.randf() < 0.3
		arcs.append(arc)


## Rebuilds every ribbon to face `eye` (in this node's space) at the given breath.
func rebuild(eye: Vector3, breath_cycles: float, flow_time: float, expand: float) -> void:
	_mesh.clear_surfaces()
	if arcs.is_empty():
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for arc in arcs:
		var swell := 0.5 - 0.5 * cos(TAU * (breath_cycles + arc.lag))
		var grow := expand * lerpf(0.55, 1.15, swell)
		var points := _tidal_spine(arc, grow, flow_time) if tidal else _spine(arc, grow, flow_time)
		var sides := PackedVector3Array()
		sides.resize(SEGMENTS + 1)
		for j in SEGMENTS + 1:
			var tangent := points[mini(j + 1, SEGMENTS)] - points[maxi(j - 1, 0)]
			sides[j] = tangent.cross(eye - points[j]).normalized()
		for j in SEGMENTS:
			var u0 := float(j) / SEGMENTS
			var u1 := float(j + 1) / SEGMENTS
			var w0 := sides[j] * _width(arc, u0, grow)
			var w1 := sides[j + 1] * _width(arc, u1, grow)
			_quad(
				arc, points[j] - w0, points[j] + w0, points[j + 1] + w1, points[j + 1] - w1, u0, u1
			)
	_mesh.surface_end()


func _tidal_spine(arc: Arc, grow: float, time: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(SEGMENTS + 1)
	var phase := time * arc.speed + arc.phase
	var turn := Basis(Vector3.BACK, time * 0.58 + 0.5 * sin(phase))
	var reach := arc.reach * grow * 0.45
	var draw := smoothstep(0.0, 0.32, pull.length())
	var drift := Vector3.BACK.cross(pull.normalized())
	var curl := 0.48 + 0.26 * sin(phase)
	for j in SEGMENTS + 1:
		var u := float(j) / SEGMENTS
		var sweep := u * (1.8 + arc.curl + 0.42 * sin(phase - 3.0 * u))
		var radial := turn * (arc.dir * cos(sweep) + arc.side * sin(sweep))
		var p := radial * (0.24 + reach * u)
		if sink == Vector3.ZERO or arc.loop:
			points[j] = p + pull * u * u * reach
			continue
		var stream := sink * smoothstep(0.12, 0.96, u)
		stream += drift * sin(PI * u) * (curl + 0.18 * sin(phase - 6.0 * u))
		points[j] = p.lerp(stream, draw * smoothstep(0.0, 0.82, u))
	return points


func _spine(arc: Arc, grow: float, flow_time: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(SEGMENTS + 1)
	var lift := arc.dir.cross(arc.side)
	var reach := arc.reach * grow
	for j in SEGMENTS + 1:
		var u := float(j) / SEGMENTS
		var sway := sin(flow_time * arc.speed * 1.7 + arc.phase + u * 5.0) * 0.2 * u
		var p: Vector3
		if arc.loop:
			var angle := u * PI
			p = arc.dir * (0.12 + sin(angle) * reach * 0.55)
			p += arc.side * (1.0 - cos(angle)) * 0.25 * reach
		else:
			p = arc.dir * (0.12 + u * reach) + arc.side * (arc.curl * u * u * 0.8 * grow + sway)
		points[j] = p + lift * sway * 0.6
	return points


## Thin at the root, fanning wide over the outer third, then feathering off.
func _width(arc: Arc, u: float, grow: float) -> float:
	var fan := sin(PI * pow(u, 0.8)) * smoothstep(0.0, 0.35, u) * (0.3 + 0.7 * u)
	return arc.root + arc.fan * fan * grow


func _quad(arc: Arc, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0: float, u1: float) -> void:
	var corners := [
		[a, Vector2(u0, 0)], [b, Vector2(u0, 1)], [c, Vector2(u1, 1)], [d, Vector2(u1, 0)]
	]
	for k in [0, 1, 2, 0, 2, 3]:
		_mesh.surface_set_uv(corners[k][1])
		_mesh.surface_set_uv2(Vector2(arc.phase, arc.fan))
		_mesh.surface_add_vertex(corners[k][0])
