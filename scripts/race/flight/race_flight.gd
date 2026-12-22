class_name RaceFlight
extends RefCounted
## A single run on the song clock. Steering covers the elapsed interval;
## a press is an edge at the supplied timestamp.

const BOUNDS := Vector2(4.5, 2.0)
const STEP_MS := 5
const STEER_SPEED := 5.0
const TUG_SPEED := 0.85
const RESPONSE_S := 0.065
const CRUISE := 25.0
const MIN_SPEED := 10.0
const MAX_SPEED := 60.0
const RECOVERY_S := 2.2
const MAIN_BOOST := 1.5
const WINDOW_MS := 110
const PERFECT_MS := 45
const LATE_GRACE_MS := 100
const SPEED_CHANGE := {"perfect": 5.0, "hit": 3.0, "miss": -2.5, "stray": -7.0, "crash": -25.0}

const SURGE_S := 0.42
const MEGA_MPS := 15.0
const SKIM_MPS := 9.0

var xy := Vector2.ZERO
var pull := Vector2.ZERO
var weight: Callable
var surge := 0.0
var pace := CRUISE
var speed_mps: float:
	get:
		return pace + surge
var distance_m := 0.0
var speed01: float:
	get:
		return clampf(inverse_lerp(MIN_SPEED, MAX_SPEED, speed_mps), 0.0, 1.0)
var hits := 0
var misses := 0
var streak := 0
var best_streak := 0
var collisions := 0
var skims := 0
var skim_boost := 0.0
var errors := 0
var finished := false

var _accents: Dictionary[int, bool]
var _charges: Array[Vector2] = []
var _duration_ms: int
var _sample_course: Callable
var _onset_stack := PackedInt64Array()
var _contacts: Dictionary[int, bool] = {}
var _skim_after := INF
var _velocity := Vector2.ZERO
var _motion_ms := -INF
var _score_ms := 0.0
var _stray_grace_until := -INF


func bloom(ms: float) -> float:
	var light := 0.0
	for pulse in _charges:
		var age := ms - pulse.x
		var rise := smoothstep(15.0, 235.0, age)
		light = maxf(light, pulse.y * rise * (1.0 - smoothstep(260.0, 795.0, age)))
	return light


func configure(
	times_ms: PackedInt64Array,
	duration_ms: int,
	sample_course: Callable,
	accents: Dictionary[int, bool] = {}
) -> void:
	_accents = accents
	_duration_ms = duration_ms
	_sample_course = sample_course
	_onset_stack.clear()
	for time in times_ms:
		if (
			time >= 0
			and time <= duration_ms
			and (_onset_stack.is_empty() or time != _onset_stack[-1])
		):
			_onset_stack.append(time)
	_onset_stack.reverse()
	_contacts.clear()
	_skim_after = INF
	skims = 0
	_velocity = Vector2.ZERO
	_motion_ms = -INF
	_score_ms = 0.0
	_stray_grace_until = -INF
	xy = Vector2.ZERO
	pull = Vector2.ZERO
	pace = CRUISE
	surge = 0.0
	_charges.clear()
	distance_m = 0.0
	hits = 0
	misses = 0
	streak = 0
	best_streak = 0
	collisions = 0
	errors = 0
	finished = false


func advance(ms: float, steer: Vector2, pressed: bool) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if finished:
		return events
	var end_ms := minf(ms, _duration_ms)
	_step_motion(end_ms, steer.limit_length() * STEER_SPEED, events)
	_score_until(end_ms, events)
	if pressed and ms <= _duration_ms:
		_press(ms, events)
	if end_ms == _duration_ms:
		while not _onset_stack.is_empty():
			_miss(end_ms, events)
		finished = true
	return events


func _step_motion(end_ms: float, drive: Vector2, events: Array[Dictionary]) -> void:
	if _motion_ms == -INF:
		_motion_ms = minf(0.0, floorf(end_ms / STEP_MS) * STEP_MS)
		_sample(events)
	while _motion_ms < end_ms:
		var next_ms := minf(_motion_ms + STEP_MS, _duration_ms)
		if next_ms > end_ms:
			break
		var dt := (next_ms - _motion_ms) * 0.001
		_velocity = _velocity.lerp(drive + pull * TUG_SPEED, 1.0 - exp(-dt / RESPONSE_S))
		xy = (xy + _velocity * dt).clamp(-BOUNDS, BOUNDS)
		_motion_ms = next_ms
		_sample(events)


func _sample(events: Array[Dictionary]) -> void:
	var sample: Dictionary = _sample_course.call(_motion_ms, xy)
	pull = sample.pull
	var id: int = sample.contact_id
	if _motion_ms < 0:
		return
	if id >= 0 and not _contacts.has(id):
		_contacts[id] = true
		_skim_after = INF
		_score_until(_motion_ms, events)
		collisions += 1
		_judge("crash", -1, _motion_ms, events)
	if skim_boost <= 0.0:
		return
	if sample.has("skim_id") and not _contacts.has(sample.skim_id):
		_skim_after = sample.skim_id + RaceCourse.CROSSING_MS
	if _motion_ms > _skim_after:
		_skim_after = INF
		_score_until(_motion_ms, events)
		skims += 1
		surge = minf(MEGA_MPS, surge + skim_boost)
		events.append({"kind": "skim", "time_ms": -1, "at_ms": _motion_ms})


func _score_until(ms: float, events: Array[Dictionary]) -> void:
	while not _onset_stack.is_empty() and _onset_stack[-1] + WINDOW_MS < ms:
		var deadline := _onset_stack[-1] + WINDOW_MS
		_coast_to(deadline)
		_miss(deadline, events)
	_coast_to(ms)


func _coast_to(ms: float) -> void:
	if ms <= _score_ms:
		return
	var dt := (ms - _score_ms) * 0.001
	var excess := pace - CRUISE
	var decay := exp(-dt / RECOVERY_S)
	distance_m += CRUISE * dt + excess * RECOVERY_S * (1.0 - decay)
	pace = CRUISE + excess * decay
	var tail := exp(-dt / SURGE_S)
	distance_m += surge * SURGE_S * (1.0 - tail)
	surge *= tail
	_score_ms = ms


func _miss(ms: float, events: Array[Dictionary]) -> void:
	misses += 1
	_judge("miss", _onset_stack[-1], ms, events)
	_onset_stack.remove_at(_onset_stack.size() - 1)


func _press(ms: float, events: Array[Dictionary]) -> void:
	var nearest := -1
	var gap := INF
	for i in range(_onset_stack.size() - 1, -1, -1):
		var offset := absf(_onset_stack[i] - ms)
		if offset > WINDOW_MS or offset >= gap:
			break
		nearest = i
		gap = offset
	if nearest >= 0:
		hits += 1
		var kind := "perfect" if gap <= PERFECT_MS else "hit"
		_judge(kind, _onset_stack[nearest], ms, events)
		_onset_stack.remove_at(nearest)
	elif ms >= 0.0:
		errors += 1
		_judge("stray", -1, ms, events)


func _judge(kind: String, time_ms: int, at_ms: float, events: Array[Dictionary]) -> void:
	events.append({"kind": kind, "time_ms": time_ms, "at_ms": at_ms})
	var late_attempt := kind == "stray" and at_ms <= _stray_grace_until
	_stray_grace_until = at_ms + LATE_GRACE_MS if kind == "miss" else -INF
	if late_attempt:
		return
	var change: float = SPEED_CHANGE[kind]
	if change > 0.0 and _accents.has(time_ms):
		change *= MAIN_BOOST
	pace = clampf(pace + change, MIN_SPEED, MAX_SPEED)
	var mass := 1
	if change <= 0.0:
		surge = 0.0
		_charges.clear()
	elif weight.is_valid():
		mass = weight.call(time_ms)
		if mass >= 2:
			var impact := (1.0 if mass >= 3 else 0.36) * (1.0 if kind == "perfect" else 0.6)
			surge = maxf(surge, MEGA_MPS * impact)
			while not _charges.is_empty() and at_ms - _charges[0].x >= 795.0:
				_charges.pop_front()
			_charges.append(Vector2(at_ms, impact))
	streak = streak + 1 if change > 0.0 else 0
	best_streak = maxi(best_streak, streak)
