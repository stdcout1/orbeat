extends TestCase

var flight: RaceFlight
var meter: RaceMeter


func before_each() -> void:
	flight = RaceFlight.new()
	meter = RaceMeter.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(meter)


func after_each() -> void:
	meter.free()


func _air(_ms: float, _xy: Vector2) -> Dictionary:
	return {"pull": Vector2.ZERO, "contact_id": -1}


func _drive(ms: float, press := false) -> void:
	for event in flight.advance(ms, Vector2.ZERO, press):
		meter.judge(event)
	meter.present(ms, flight)


func test_meter_follows_coasting_and_impact_without_changing_the_clock() -> void:
	flight.configure([100, 600, 1100], 5000, _air)
	_drive(-1500)
	assert_eq(meter.speed_kmh, 90)
	assert_eq(meter.judgement, "")
	_drive(100, true)
	assert_eq(meter.speed_kmh, 108)
	assert_eq(meter.judgement, "PERFECT")
	assert_eq(meter.tint, FlightConsole.SIGNAL)
	_drive(525, true)
	assert_eq(meter.judgement, "HIT")
	assert_eq(meter.timing, "EARLY")
	_drive(1180, true)
	assert_eq(meter.timing, "LATE")
	_drive(1610)
	assert_eq(meter.judgement, "")
	assert_eq(meter.timing, "")
	assert_true(meter.speed_kmh < 124)
	assert_eq(flight.hits, 3)
	assert_eq(flight.streak, 3)


func test_late_frame_ages_a_miss_from_its_actual_deadline() -> void:
	flight.configure([500, 1500], 5000, _air)
	_drive(0, true)
	assert_eq(meter.judgement, "OFF BEAT")
	_drive(850)
	assert_eq(meter.judgement, "MISS")
	assert_almost_eq(meter.age_ms, 240.0)
	assert_eq(meter.tint, FlightConsole.ALERT)
	_drive(2300)
	assert_eq(flight.misses, 2)
	assert_eq(meter.judgement, "")


func test_maximum_speed_and_crash_show_the_actual_clamped_values() -> void:
	var course := func(ms: float, _xy: Vector2) -> Dictionary:
		return {"pull": Vector2.ZERO, "contact_id": 1 if ms >= 1600 else -1}
	var onsets := PackedInt64Array(range(0, 1500, 100))
	flight.configure(onsets, 5000, course)
	for onset in onsets:
		_drive(onset, true)
	assert_eq(meter.speed_kmh, 216)
	_drive(1600)
	assert_eq(meter.judgement, "COLLISION")
	assert_eq(meter.speed_kmh, roundi(flight.speed_mps * 3.6))
	assert_true(meter.speed_kmh < 126)
	assert_eq(flight.streak, 0)


func test_countdown_and_early_hit_hold_while_song_time_is_paused() -> void:
	flight.configure([0], 5000, _air)
	_drive(-2600)
	assert_eq(meter.countdown, 3)
	_drive(-420)
	assert_eq(meter.countdown, 1)
	_drive(-80, true)
	assert_eq(meter.countdown, 0)
	assert_eq(meter.judgement, "HIT")
	assert_eq(meter.timing, "EARLY")
	_drive(349)
	meter.present(349, flight)
	assert_eq(meter.judgement, "HIT")
	assert_almost_eq(meter.age_ms, 429.0)
	_drive(350)
	assert_eq(meter.judgement, "")
	assert_eq(flight.hits, 1)
