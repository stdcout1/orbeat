class_name FlightView
extends RefCounted

const ALIGN_MS := 850.0
const RELEASE_MS := 900.0
const MIN_SIGHTLINE := 4.0

var momentum := not "--level" in OS.get_cmdline_user_args()
var soft_lens := not "--quiet" in OS.get_cmdline_user_args()

var _eye: Camera3D
var _course: RaceCourse
var _crossing_xy := Vector2.ZERO
var _home: Transform3D
var _angle: float
var _last := -INF
var _follow := Vector2.ZERO
var _drift := Vector2.ZERO
var _rush := 0.0
var _mix := 0.0


func _init(camera: Camera3D, course: RaceCourse) -> void:
	_course = course
	_eye = camera
	_home = camera.transform
	_angle = camera.fov


func follow(ms: float, flight: RaceFlight, station: Transform3D) -> void:
	var dt := (ms - _last) * 0.001
	var slip := (flight.xy - _follow).limit_length()
	_follow = _follow.lerp(flight.xy, 1.0 - exp(-dt / 0.21))
	_drift = _drift.lerp(slip, 1.0 - exp(-dt / 0.16))
	_mix = lerpf(_mix, float(momentum), 1.0 - exp(-dt / 0.27))
	_rush = lerpf(_rush, flight.speed01, 1.0 - exp(-dt / 0.42))
	var chase := _chase(station, flight.xy, ms)
	_last = ms
	var bank := _drift.x * (0.034 + _mix * 0.127)
	_eye.transform = station * chase.rotated_local(Vector3.FORWARD, bank)
	_eye.fov = _angle + 1.5 + 6.5 * _rush * _rush
	if soft_lens:
		_eye.fov += 1.35 * flight.bloom(ms)


func _chase(station: Transform3D, xy: Vector2, ms: float) -> Transform3D:
	var ahead := station.basis.inverse() * Vector3.FORWARD
	var carry := _drift * _mix
	var seat := Vector3(
		0.61 * _follow.x - 5.4 * ahead.x - 0.43 * carry.x,
		0.46 + 0.45 * _follow.y - 3.8 * ahead.y - 0.27 * carry.y,
		-0.45 * _rush
	)
	var aim := Vector3(
		0.49 * _follow.x + 0.64 * ahead.x + 0.13 * carry.x,
		0.50 + 0.29 * _follow.y + ahead.y + 0.065 * carry.y - 0.34 * absf(carry.x),
		0
	)
	var chase := _home.translated(seat)
	var well := _course.approaching(ms - RELEASE_MS)
	if well and well.radius > 0.0 and ms > well.time_ms - ALIGN_MS:
		var elapsed := ms - well.time_ms
		var weight := smoothstep(-ALIGN_MS, -160.0, elapsed)
		weight *= 1.0 - smoothstep(340.0, RELEASE_MS, elapsed)
		var pivot := _sightline(xy, elapsed, ms - _last, chase.origin.z)
		var shift := (pivot - chase.origin) * weight
		chase.origin += shift
		aim += 0.32 * shift
	else:
		_crossing_xy = xy
	return chase.looking_at(aim, Vector3.UP)


func _sightline(xy: Vector2, elapsed: float, frame_ms: float, depth: float) -> Vector3:
	if elapsed <= 0.0:
		_crossing_xy = xy
	elif elapsed < frame_ms:
		_crossing_xy = xy.lerp(_crossing_xy, elapsed / frame_ms)
	var travelled := elapsed * FlightPath.DEPTH_PER_MS
	var reach := maxf(0.0, depth / maxf(MIN_SIGHTLINE, travelled) - 1.0)
	var seat := _crossing_xy + (_crossing_xy - xy) * reach
	return Vector3(seat.x, seat.y, depth)


func reset() -> void:
	_eye.transform = _home
	_eye.fov = _angle
