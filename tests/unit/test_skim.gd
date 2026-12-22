extends TestCase

var course := RaceCourse.new()
var crossing := Crossing.new()
var flight := RaceFlight.new()


func before_each() -> void:
	course.path = FlightPath.new(SongFingerprint.new())
	crossing.time_ms = 505
	crossing.kind = "eye"
	course._times = [crossing.time_ms]
	course._wells = [crossing]
	move_rim(0.12)
	flight.skim_boost = RaceFlight.SKIM_MPS
	flight.configure([], 3000, course.sample)


func after_each() -> void:
	course.free()


func move_rim(gap: float) -> void:
	crossing.center.x = Crossing.EYE_RADIUS - Crossing.CORE - gap


func test_tide_dust_is_clear_until_the_core_reaches_the_solid_rim() -> void:
	var mark := FlightPhrases.Mark.new()
	mark.time_ms = crossing.time_ms
	mark.kind = "tide"
	for side in [-1.0, 1.0]:
		mark.side = side
		course._wells[0] = Crossing.from_mark(mark)
		var wide := course.sample(505, Vector2(side * 0.23, 0))
		assert_eq(wide.contact_id, -1)
		assert_false(wide.has("skim_id"))
		var close := course.sample(505, Vector2(side * 0.34, 0))
		assert_eq(close.contact_id, -1)
		assert_eq(close.skim_id, 505)
		var edge := course.sample(505, Vector2(side * 0.44, 0))
		assert_eq(edge.contact_id, 505)
		assert_false(edge.has("skim_id"))


func test_award_only_after_last_possible_contact_and_only_once() -> void:
	assert_eq(flight.advance(599, Vector2.ZERO, false), [])
	assert_almost_eq(flight.distance_m, 14.975)
	assert_eq(
		flight.advance(600, Vector2.ZERO, false), [{"kind": "skim", "time_ms": -1, "at_ms": 600.0}]
	)
	assert_eq(flight.skims, 1)
	assert_eq(flight.hits, 0)
	assert_eq(flight.streak, 0)
	assert_eq(flight.speed_mps, RaceFlight.CRUISE + RaceFlight.SKIM_MPS)
	assert_eq(flight.advance(2900, Vector2.ZERO, false), [])
	assert_true(flight.distance_m > 76.0)
	flight.configure([], 3000, course.sample)
	assert_eq(flight.skims, 0)
	flight.advance(520, Vector2.ZERO, false)
	flight.configure([], 3000, course.sample)
	move_rim(0.3)
	assert_eq(flight.advance(3000, Vector2.ZERO, false), [])


func test_clipping_the_rim_at_either_edge_cancels_a_near_miss() -> void:
	for t in [500, 510]:
		flight.configure([], 3000, course.sample)
		move_rim(0.1)
		flight.advance(t - 5, Vector2.ZERO, false)
		move_rim(-0.04)
		assert_eq(flight.advance(t, Vector2.ZERO, false)[0].kind, "crash")
		move_rim(0.1)
		assert_eq(flight.advance(1500, Vector2.ZERO, false), [])
		assert_eq(flight.skims, 0)
		assert_eq(flight.collisions, 1)


func test_skim_at_a_chord_and_frame_stall_respect_existing_rules() -> void:
	flight.weight = func(_time): return 3
	flight.configure([100, 500, 650], 3000, course.sample)
	var events := flight.advance(600, Vector2.ZERO, true)
	assert_eq(events.size(), 3)
	assert_eq(events[0].kind, "miss")
	assert_eq(events[1].kind, "skim")
	assert_eq(events[2].kind, "hit")
	assert_eq(flight.streak, 1)
	assert_eq(flight.hits, 1)
	assert_eq(flight.skims, 1)
	assert_eq(flight.advance(1000, Vector2.ZERO, false)[0].kind, "miss")
	assert_eq(flight.surge, 0.0)
	var meters := flight.distance_m
	flight.configure([100, 500, 650], 3000, course.sample)
	for ms in range(0, 1001):
		flight.advance(ms, Vector2.ZERO, ms == 600)
	assert_almost_eq(flight.distance_m, meters)
	flight.configure([540], 3000, course.sample)
	flight.advance(540, Vector2.ZERO, true)
	flight.advance(600, Vector2.ZERO, false)
	assert_eq(flight.surge, RaceFlight.MEGA_MPS)
	assert_true(flight.speed_mps <= RaceWire.MAX_SPEED_MPS)


func test_late_tap_after_a_miss_does_not_take_back_a_new_skim() -> void:
	flight.configure([460], 3000, course.sample)
	flight.advance(600, Vector2.ZERO, false)
	var boosted := flight.speed_mps
	assert_eq(flight.skims, 1)
	assert_eq(flight.advance(600, Vector2.ZERO, true)[0].kind, "stray")
	assert_eq(flight.speed_mps, boosted)


func test_no_reward_in_a_standard_network_flight_or_on_a_wide_pass() -> void:
	var standard := RaceFlight.new()
	standard.configure([], 3000, course.sample)
	assert_eq(standard.advance(1500, Vector2.ZERO, false), [])
	move_rim(RaceCourse.SKIM_CLEARANCE + 0.001)
	assert_eq(flight.advance(1500, Vector2.ZERO, false), [])
	assert_eq(flight.distance_m, standard.distance_m)


func test_collision_feedback_survives_the_next_tap_but_not_the_finish() -> void:
	var meter := RaceMeter.new()
	meter.judge({"kind": "crash", "at_ms": 500.0})
	meter.judge({"kind": "perfect", "at_ms": 540.0})
	meter.present(550, flight)
	assert_eq(meter.judgement, "PERFECT")
	assert_true(meter.response.x < 0.2)
	meter.present(1100, flight)
	assert_eq(meter.response, Vector3.ONE)
	meter.judge({"kind": "skim", "at_ms": 1200.0})
	meter.present(1300, flight)
	assert_true(meter.response.z < 0.2)
	meter.judge({"kind": "miss", "at_ms": 1300.0})
	meter.present(1320, flight)
	assert_eq(meter.response.z, 1.0)
	assert_true(meter.response.y < 0.1)
	meter.free()
