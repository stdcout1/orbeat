extends MeshInstance3D

const MAX_SPEED := 75.0
const LEAD_MS := float(RaceLink.REPORT_INTERVAL_MS)
const FADE_MS := 3.0 * LEAD_MS
const VANISH_MS := 650.0
const CORRECTION_MS := 72.0

var pilot: String
var tint: Color
var dnf := false
var ranked := false
var gap_mm := 0
var freshness := 0.0
var distance_m := 0.0
var xy := Vector2.ZERO
var _report_ms := -1.0
var _report_m := 0.0
var _report_xy := Vector2.ZERO
var _speed := RaceFlight.CRUISE
var _velocity := Vector2.ZERO
var _last_ms := 0.0
var _drawn_m := 0.0
var _plasma := ShaderMaterial.new()


func _init(username: String, color: Color) -> void:
	pilot = username
	tint = color
	var veil := PlaneMesh.new()
	veil.subdivide_width = 47
	veil.subdivide_depth = 47
	mesh = veil
	custom_aabb = AABB(Vector3(-1, -1, -0.5), Vector3(2, 2, 6))
	_plasma.shader = preload("res://scripts/race/pack/wake.gdshader")
	_plasma.set_shader_parameter(&"tint", color)
	material_override = _plasma
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	hide()


func receive(row: Dictionary) -> void:
	dnf = dnf or row.dnf
	var ms := float(row.song_ms)
	if ms <= _report_ms or dnf:
		return
	var meters := float(row.mm) * 0.001
	var point := Vector2(row.x, row.y) * 0.001
	if ms > 0.0:
		var dt := (ms - maxf(0.0, _report_ms)) * 0.001
		_speed = clampf((meters - _report_m) / dt, 0.0, MAX_SPEED)
		if _report_ms >= 0.0:
			_velocity = ((point - _report_xy) / dt).limit_length(6.0)
	_report_m = meters
	_report_xy = point
	_report_ms = ms


func sample(ms: float, flight: RaceFlight) -> void:
	if _report_ms < 0.0 or dnf:
		freshness = 0.0
		return
	var reset := freshness == 0.0
	var age := ms - _report_ms
	freshness = 1.0 - smoothstep(FADE_MS, VANISH_MS, age)
	if freshness == 0.0:
		return
	var limit := ms * MAX_SPEED * 0.001
	distance_m = clampf(_report_m + _speed * age * 0.001, 0.0, limit)
	var point := _report_xy + _velocity * minf(age, LEAD_MS) * 0.001
	if reset:
		_drawn_m = distance_m
		xy = point
	else:
		var dt := ms - _last_ms
		var blend := 1.0 - exp(-dt / CORRECTION_MS)
		_drawn_m = lerpf(_drawn_m + _speed * dt * 0.001, distance_m, blend)
		xy = xy.lerp(point, blend)
	_drawn_m = clampf(_drawn_m, 0.0, limit)
	xy = xy.clamp(-RaceFlight.BOUNDS, RaceFlight.BOUNDS)
	position = Vector3(xy.x, xy.y, flight.distance_m - _drawn_m)
	_last_ms = ms


func illuminate(ms: float, eye: Vector3, local_xy: Vector2) -> bool:
	var gap := position.z
	var fade := (1.0 - smoothstep(4.0, 8.0, gap)) * (1.0 - smoothstep(36.0, 60.0, -gap))
	if fade <= 0.0 or eye.z <= gap:
		return false
	var projected := eye.lerp(position, eye.z / (eye.z - gap))
	var separation := Vector2(projected.x, projected.y).distance_to(local_xy)
	var clear_of_core := smoothstep(0.32, 1.02, separation)
	var strength := lerpf(0.13, 1.0, clear_of_core)
	_plasma.set_shader_parameter(&"light", strength * freshness * fade)
	_plasma.set_shader_parameter(&"seconds", ms * 0.001)
	_plasma.set_shader_parameter(&"pass", 1.0 - smoothstep(0.0, 6.0, absf(gap)))
	return true
