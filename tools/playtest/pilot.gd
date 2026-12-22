extends RefCounted

const IDLE := 1 << 30
const FIRST_LOOK_MS := 1550
const CORRECTION_MS := 650
const REPEAT_MS := 350
const REPEAT_FRACTION := 0.63
const AIM_GRID := Vector2.ONE * 0.25

var steer := Vector2.ZERO
var target_ms := -IDLE
var decisions: Array[Dictionary] = []

var _seed: int
var _profile: String
var _reaction: int
var _dual: bool
var _noise := RandomNumberGenerator.new()
var _tap_at := IDLE
var _turn_at := IDLE
var _last_press := -IDLE
var _last_turn_ms := -IDLE
var _last_look := -IDLE
var _last_correction := -IDLE
var _hold_ms := Vector2.ZERO
var _release := Vector2.ZERO


func _init(profile: String, trial: int) -> void:
	_seed = trial
	_profile = profile
	_dual = profile in ["two", "expert"]
	_reaction = 250
	if profile == "slow":
		_reaction = 320
	elif profile in ["fast", "expert"]:
		_reaction = 180


func respond(ms: int) -> bool:
	if ms >= _turn_at:
		_turn_at = IDLE
		steer = _hold_ms.sign()
		_release = Vector2(ms, ms) + _hold_ms.abs()
	if ms >= _release.x:
		steer.x = 0
	if ms >= _release.y:
		steer.y = 0
	if ms < _tap_at:
		return false
	_tap_at = IDLE
	_last_press = ms
	return true


func observe(ms: int, xy: Vector2, warning: Crossing, arc_ms: int) -> void:
	if _turn_at == IDLE and (_dual or _tap_at == IDLE) and _profile != "taps":
		if warning and _needs_look(ms, warning.time_ms):
			_plan_turn(ms, warning, xy)
	if _tap_at == IDLE and (_dual or _turn_at == IDLE) and _profile != "steer":
		if arc_ms >= ms and arc_ms > target_ms:
			_plan_tap(ms, arc_ms)


func valid_focus() -> bool:
	var until := {"steer": -IDLE, "tap": -IDLE}
	for request in decisions:
		if request.saw < until[request.task] or request.due <= request.saw:
			return false
		if not _dual and request.saw < maxi(until.steer, until.tap):
			return false
		until[request.task] = request.due
	return (
		(_profile == "taps" or until.steer > -IDLE) and (_profile == "steer" or until.tap > -IDLE)
	)


func _needs_look(ms: int, at: int) -> bool:
	if at - ms <= CORRECTION_MS:
		if _last_correction == at:
			return false
		_last_correction = at
	elif at - ms > FIRST_LOOK_MS or _last_look == at:
		return false
	_last_look = at
	return true


func _plan_tap(ms: int, at: int) -> void:
	target_ms = at
	_noise.seed = hash([_seed, at, "tap"])
	var continuing := ms - _last_press < REPEAT_MS and (_dual or _last_press >= _last_turn_ms)
	var reaction := roundi(_reaction * REPEAT_FRACTION) if continuing else _reaction
	var jitter := _noise.randi_range(-60, 60)
	var ready := ms + reaction + _noise.randi_range(-25, 25)
	_tap_at = maxi(ready, at + jitter)
	decisions.append({"task": "tap", "saw": ms, "due": _tap_at, "target": at})


func _plan_turn(ms: int, well: Crossing, xy: Vector2) -> void:
	_last_turn_ms = ms
	_noise.seed = hash([_seed, well.time_ms, well.time_ms == _last_correction])
	_turn_at = ms + _reaction + _noise.randi_range(-25, 25)
	var aim := _landmark(well, xy)
	var delta := aim - xy.snapped(AIM_GRID)
	var error := Vector2(_noise.randf_range(-0.20, 0.20), _noise.randf_range(-0.20, 0.20))
	var move := (delta + error).snapped(AIM_GRID)
	var diagonal := minf(absf(move.x), absf(move.y))
	_hold_ms = (move + move.sign() * diagonal * (sqrt(2.0) - 1.0)) * 1000.0 / RaceFlight.STEER_SPEED
	decisions.append({"task": "steer", "saw": ms, "due": _turn_at, "target": well.time_ms})


func _landmark(well: Crossing, xy: Vector2) -> Vector2:
	var center := well.center.snapped(AIM_GRID)
	if well is Updraft.LightGate or well.radius == 0.0:
		return center
	if well.paired():
		return Vector2(xy.x, RaceFlight.BOUNDS.y)
	if absf(center.x) > 3.0:
		return Vector2.ZERO
	var side := -1 if center.x > 0 else 1
	var offset := 2.5 if absf(center.x) < 1.5 else 1.75
	return Vector2(side * offset, 0.0)
